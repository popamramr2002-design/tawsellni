-- Multi-vehicle fleet + active vehicle + captain school-service flag.
--
-- The app used to treat `vehicles.captain_id` as unique. It is not: a captain
-- may register a motorcycle and a car, verify each one, then choose the vehicle
-- that is active while online. One partial unique index keeps exactly one
-- active vehicle per captain.

drop index if exists public.idx_vehicles_captain_unique;

alter table public.vehicles
  add column if not exists is_active boolean not null default false,
  add column if not exists reject_reason text;

create unique index if not exists vehicles_one_active_per_captain
  on public.vehicles (captain_id)
  where is_active;

-- Pick one active vehicle for every captain that already has vehicles:
-- a verified one first, then the oldest.
with ranked as (
  select id,
         row_number() over (
           partition by captain_id
           order by verified desc, created_at asc, id asc
         ) as rn
  from public.vehicles
)
update public.vehicles v
   set is_active = true
  from ranked r
 where v.id = r.id
   and r.rn = 1
   and not exists (
     select 1 from public.vehicles x
      where x.captain_id = v.captain_id and x.is_active
   );

alter table public.captain_profiles
  add column if not exists school_service_enabled boolean not null default false;

-- Captains already running school seats keep the service visible.
update public.captain_profiles p
   set school_service_enabled = true
 where exists (
   select 1 from public.school_subscriptions s
    where s.captain_id = p.user_id
      and s.status in ('pending', 'active', 'paused')
 );

create or replace function public.set_active_vehicle(p_vehicle uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_owner uuid;
begin
  if auth.uid() is null then
    raise exception 'unauthorized' using errcode = '42501';
  end if;
  select captain_id into v_owner from public.vehicles where id = p_vehicle;
  if not found or v_owner <> auth.uid() then
    raise exception 'not_owner' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.vehicles where id = p_vehicle and verified
  ) then
    raise exception 'VEHICLE_NOT_APPROVED';
  end if;
  update public.vehicles
     set is_active = false
   where captain_id = auth.uid()
     and id <> p_vehicle;
  update public.vehicles
     set is_active = true
   where id = p_vehicle;
end;
$$;

grant execute on function public.set_active_vehicle(uuid) to authenticated;

create or replace function public.set_school_service(p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'unauthorized' using errcode = '42501';
  end if;
  insert into public.captain_profiles (user_id)
  values (auth.uid())
  on conflict (user_id) do nothing;
  update public.captain_profiles
     set school_service_enabled = coalesce(p_enabled, false)
   where user_id = auth.uid();
end;
$$;

grant execute on function public.set_school_service(boolean) to authenticated;

-- Going online needs one verified vehicle, and that vehicle becomes active.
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
  update public.captain_profiles set active = p_active where user_id = auth.uid();
end;
$$;
