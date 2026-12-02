-- Tawsellni — 0058: repair refresh_captain_level (trip completion was failing)
--
-- 0003 resolved the captain's city with `select v.city_id from vehicles v`, but
-- `vehicles` has no city_id column and no other table records a captain's city,
-- so every call raised:
--     ERROR: 42703: column v.city_id does not exist
-- complete_trip() calls this function, so the last step of the ride lifecycle
-- ("completed") failed for every ride: the trip stayed "delivered", no ledger
-- rows were written and the captain was never charged.
--
-- levels.city_id is nullable (null = applies everywhere). Without a captain
-- city only the global levels can be resolved, so those are the ones selected.
--
-- The privileges are re-asserted because a database that applied an earlier
-- 0057 without its privilege section still exposes these RPCs to `anon`.

create or replace function public.refresh_captain_level(p_captain uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_trips int;
  v_complaints int;
  v_level uuid;
begin
  select count(*) into v_trips
    from public.trips
   where captain_id = p_captain
     and completed_at >= date_trunc('month', now());

  select count(*) into v_complaints
    from public.complaints c
    join public.trips t on t.id = c.trip_id
   where t.captain_id = p_captain
     and c.created_at >= date_trunc('month', now());

  -- global levels only: nothing in the schema stores a captain's city.
  select l.id into v_level
    from public.levels l
   where l.city_id is null
     and l.min_trips <= v_trips
     and l.max_complaints >= v_complaints
   order by l.sort desc
   limit 1;

  update public.captain_profiles
     set level_id = coalesce(v_level, level_id),
         trips_count = (select count(*) from public.trips
                         where captain_id = p_captain and completed_at is not null),
         complaints_count = v_complaints,
         level_renewed_at = now()
   where user_id = p_captain;

  return v_level;
end;
$$;

-- ── privileges: the client only ever needs `authenticated` ──────────────────
revoke all on function public.advance_trip(uuid, public.trip_status) from public, anon;
revoke all on function public.complete_trip(uuid, numeric)           from public, anon;
revoke all on function public.verify_ride_pin(uuid, text)            from public, anon;
revoke all on function public.cancel_request(uuid, text)             from public, anon;
revoke all on function public.rider_confirm_delivery(uuid)           from public, anon;

grant execute on function public.advance_trip(uuid, public.trip_status) to authenticated;
grant execute on function public.complete_trip(uuid, numeric)           to authenticated;
grant execute on function public.verify_ride_pin(uuid, text)            to authenticated;
grant execute on function public.cancel_request(uuid, text)             to authenticated;
grant execute on function public.rider_confirm_delivery(uuid)           to authenticated;

-- ── verification — both rows must read OK ───────────────────────────────────
select 'refresh_captain_level has no broken city lookup' as check,
       case when exists (
         select 1
           from pg_proc p
           join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public'
            and p.proname = 'refresh_captain_level'
            and p.prosrc not like '%v.city_id%'
       ) then 'OK' else 'FAIL' end as result
union all
select 'anon cannot execute advance_trip',
       case when not has_function_privilege(
                    'anon', 'public.advance_trip(uuid, public.trip_status)', 'execute'
                  )
            then 'OK' else 'FAIL' end;
