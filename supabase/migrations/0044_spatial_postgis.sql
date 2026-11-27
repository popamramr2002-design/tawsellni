-- Phase 12 Part F — F4 / DEBT-034: spatial indexing with PostGIS.
--
-- h3 is not available on this Supabase project and would need an app-side
-- library plus a column to store the cell; PostGIS is available, ships with the
-- project, and answers the only question we ask — "which online captains are
-- within N metres of this point, nearest first" — in one index scan.
--
-- Measured before writing this file (2026-11-26, project myptlgscewojxsisulwt):
--   pg_available_extensions: postgis = true, pg_cron = true
--   captain_profiles.current_lat / current_lng / is_online: **absent**
-- so the three inputs the rule needs are added here rather than assumed.
--
-- `current_location` is a STORED generated column: the geography point can
-- never drift from lat/lng, and there is no trigger to forget on a bulk update.
-- The GiST index only covers rows that have a point, which is exactly the set
-- `nearby_captains` reads.

create extension if not exists postgis;

-- The extension may live in `extensions` (Supabase default) or `public`; the
-- functions below set this path explicitly so they resolve either way.
set search_path = public, extensions;

alter table public.captain_profiles
  add column if not exists current_lat double precision;
alter table public.captain_profiles
  add column if not exists current_lng double precision;
alter table public.captain_profiles
  add column if not exists is_online boolean not null default false;

alter table public.captain_profiles
  add column if not exists current_location geography(Point, 4326)
  generated always as (
    case
      when current_lat is not null and current_lng is not null
      then st_setsrid(st_makepoint(current_lng, current_lat), 4326)::geography
      else null
    end
  ) stored;

create index if not exists idx_captains_location_gist
  on public.captain_profiles using gist (current_location);

-- Only online, active, docs-verified captains with a position are candidates.
-- SECURITY DEFINER so a rider never needs SELECT on captain_profiles; STABLE so
-- the planner can inline it and the caller can reuse it inside a join.
create or replace function public.nearby_captains(
  p_lat double precision,
  p_lng double precision,
  p_radius_meters int default 5000
) returns table (captain_id uuid, distance_meters double precision)
language sql stable security definer set search_path = public, extensions as $$
  select
    cp.user_id,
    st_distance(
      cp.current_location,
      st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography
    ) as distance_meters
  from public.captain_profiles cp
  where cp.is_online = true
    and cp.active = true
    and cp.docs_verified = true
    and cp.current_location is not null
    and st_dwithin(
      cp.current_location,
      st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography,
      greatest(p_radius_meters, 1)
    )
  order by distance_meters asc
  limit 50
$$;

comment on function public.nearby_captains(double precision, double precision, int) is
  'Online, active, docs-verified captains within p_radius_meters of a point, nearest first (max 50). PostGIS GiST index on captain_profiles.current_location.';

-- The write path. Letting the app UPDATE captain_profiles directly would mean a
-- broad policy on a table that also carries verification flags; one RPC that can
-- only touch the caller's own row is smaller and auditable.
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
         is_online = coalesce(p_online, true)
   where user_id = auth.uid();

  if not found then
    raise exception 'captain_profile_missing';
  end if;
end $$;

comment on function public.captain_set_location(double precision, double precision, boolean) is
  'Stores the calling captain lat/lng/online flag. SECURITY DEFINER: only auth.uid() row, no table-wide UPDATE grant.';

grant execute on function public.nearby_captains(double precision, double precision, int) to authenticated;
grant execute on function public.captain_set_location(double precision, double precision, boolean) to authenticated;
