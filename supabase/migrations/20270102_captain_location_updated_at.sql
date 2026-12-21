-- Captain location freshness: add last-updated timestamp and keep it in sync.
-- Distribution (nearbyRequests) excludes captains whose last location update
-- is older than 60 seconds or who have no coordinates at all.

alter table public.captain_profiles
  add column if not exists location_updated_at timestamptz;

-- Keep is_online in sync with the availability switch.
create or replace function public.set_captain_active(p_active boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_vehicle uuid;
begin
  if p_active and not public.my_captain_verified() then
    raise exception 'DOCS_NOT_APPROVED';
  end if;

  if p_active then
    select id into v_vehicle
      from public.vehicles
     where captain_id = auth.uid() and verified
     order by is_active desc, created_at asc
     limit 1;
    if v_vehicle is null then
      raise exception 'VEHICLE_NOT_APPROVED';
    end if;
    update public.vehicles
       set is_active = false
     where captain_id = auth.uid()
       and is_active
       and not verified;
    if not exists (
      select 1 from public.vehicles
       where captain_id = auth.uid() and is_active and verified
    ) then
      update public.vehicles set is_active = (id = v_vehicle)
       where captain_id = auth.uid();
    end if;
  end if;

  insert into public.captain_profiles (user_id)
  values (auth.uid())
  on conflict (user_id) do nothing;
  update public.captain_profiles
     set active = p_active,
         is_online = p_active
   where user_id = auth.uid();
end;
$$;

-- captain_set_location now also stamps location_updated_at.
create or replace function public.captain_set_location(
  p_lat double precision,
  p_lng double precision,
  p_online boolean default true
) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;
  if p_lat is null or p_lng is null or p_lat < -90 or p_lat > 90 or p_lng < -180 or p_lng > 180 then
    raise exception 'invalid_location';
  end if;

  update public.captain_profiles
     set current_lat = p_lat,
         current_lng = p_lng,
         is_online = coalesce(p_online, true),
         location_updated_at = now()
   where user_id = auth.uid();

  if not found then
    raise exception 'captain_profile_missing';
  end if;
end $$;

grant execute on function public.captain_set_location(double precision, double precision, boolean) to authenticated;
grant execute on function public.set_captain_active(boolean) to authenticated;