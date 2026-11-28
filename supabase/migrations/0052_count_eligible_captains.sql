-- Phase 12 Part G — G4: the booking screen needs to know, *before* the request
-- is placed, whether a female-only ride has anyone who can take it.
--
-- `nearby_captains(lat, lng, radius)` already answers "who is around me" and is
-- what `eligible_captains_for_ride` builds on, so this is a thin count over the
-- same source of truth rather than a second geo query. `is_female_verified` is
-- the flag the enforcement side (`captain_accept_request`, Part F) already
-- checks; counting anything else would promise a driver the accept call then
-- rejects.
--
-- STABLE, not VOLATILE: it reads only, so PostgREST may cache it inside one
-- statement and the planner can inline it.
--
-- SECURITY DEFINER, measured rather than assumed: as invoker-rights the function
-- returned 0 for a captain who was online, verified and 0 m away, because anon /
-- a rider cannot `select` other captains' `captain_profiles` rows (RLS), so the
-- join saw nothing. The value returned is a single integer — no row, no column,
-- no identifier leaves the function — so running it with the owner's rights
-- leaks nothing while letting the booking screen ask before the request exists.

create or replace function public.count_eligible_captains(
  p_lat double precision,
  p_lng double precision,
  p_female_only boolean default false,
  p_radius_meters integer default 5000
) returns integer
language sql
stable
security definer
set search_path = public
as $$
  select count(*)::int
    from public.nearby_captains(p_lat, p_lng, p_radius_meters) nc
    join public.captain_profiles cp on cp.user_id = nc.captain_id
   where p_female_only = false
      or cp.is_female_verified = true;
$$;

grant execute on function public.count_eligible_captains(
  double precision, double precision, boolean, integer
) to authenticated;
grant execute on function public.count_eligible_captains(
  double precision, double precision, boolean, integer
) to anon;
