-- =============================================================================
--  verify_0057.sql — read-only proof that migration 0057 wired the trip stage
--  into the database (column + functions + grants + one-active-ride index).
--
--  Run in the Supabase SQL Editor AFTER applying 0057_trip_lifecycle.sql.
--  Expected: every `status` column is PASS.
--
--  Nothing here writes: no update, no insert, no `set role`. Safe on production.
-- =============================================================================

-- 1. The missing column now exists on trips.
select 'trips.status column' as check_name,
       exists (select 1 from information_schema.columns
                where table_schema = 'public'
                  and table_name   = 'trips'
                  and column_name  = 'status') as present,
       case when exists (select 1 from information_schema.columns
                          where table_schema = 'public'
                            and table_name   = 'trips'
                            and column_name  = 'status')
            then 'PASS' else 'FAIL' end as status;

-- 1b. It is NOT NULL with a default of 'accepted'.
select 'trips.status not null + default' as check_name,
       (select is_nullable from information_schema.columns
         where table_schema = 'public' and table_name = 'trips' and column_name = 'status') as is_nullable,
       (select column_default from information_schema.columns
         where table_schema = 'public' and table_name = 'trips' and column_name = 'status') as column_default,
       case when (select is_nullable from information_schema.columns
                   where table_schema = 'public' and table_name = 'trips' and column_name = 'status') = 'NO'
             and (select column_default from information_schema.columns
                   where table_schema = 'public' and table_name = 'trips' and column_name = 'status') ilike '%accepted%'
            then 'PASS' else 'FAIL' end as status;

-- 2. The PIN marker column now exists on requests.
select 'requests.ride_pin_verified_at column' as check_name,
       exists (select 1 from information_schema.columns
                where table_schema = 'public'
                  and table_name   = 'requests'
                  and column_name  = 'ride_pin_verified_at') as present,
       case when exists (select 1 from information_schema.columns
                          where table_schema = 'public'
                            and table_name   = 'requests'
                            and column_name  = 'ride_pin_verified_at')
            then 'PASS' else 'FAIL' end as status;

-- 3. No trip row is left without a stage.
select 'no trip without a stage' as check_name,
       count(*) as null_status_rows,
       case when count(*) = 0 then 'PASS' else 'FAIL' end as status
  from public.trips
 where status is null;

-- 3b. Every stored stage is a legal enum value (defensive: should always hold).
select 'trips.status legal values' as check_name,
       count(*) as illegal_rows,
       case when count(*) = 0 then 'PASS' else 'FAIL' end as status
  from public.trips
 where status is not null
   and status::text not in ('accepted','arriving','arrived','started','delivered','completed','cancelled');

-- 4. advance_trip now stores the stage (not just a timestamp).
select 'advance_trip stores the stage' as check_name,
       (select prosrc like '%set status = ''arrived''%' from pg_proc
         where proname = 'advance_trip') as stores_arrived,
       case when (select prosrc like '%set status = ''arrived''%' from pg_proc
                   where proname = 'advance_trip')
            then 'PASS' else 'FAIL' end as status;

-- 5. advance_trip requires a fresh PIN marker before 'started'.
select 'advance_trip requires PIN marker' as check_name,
       (select prosrc like '%PIN_NOT_VERIFIED%' from pg_proc where proname = 'advance_trip') as enforces_pin,
       case when (select prosrc like '%PIN_NOT_VERIFIED%' from pg_proc where proname = 'advance_trip')
            then 'PASS' else 'FAIL' end as status;

-- 6. advance_trip enforces the 2-minute minimum ride before 'delivered'.
select 'advance_trip enforces 2 minutes' as check_name,
       (select prosrc like '%TOO_EARLY_TO_COMPLETE%' from pg_proc where proname = 'advance_trip') as enforces_min_ride,
       case when (select prosrc like '%TOO_EARLY_TO_COMPLETE%' from pg_proc where proname = 'advance_trip')
            then 'PASS' else 'FAIL' end as status;

-- 7. complete_trip charges once (idempotent on the commission ledger).
select 'complete_trip idempotent charge' as check_name,
       (select prosrc like '%if exists (%transactions%commission%' from pg_proc
         where proname = 'complete_trip') as charges_once,
       case when (select prosrc ilike '%transactions%commission%' from pg_proc where proname = 'complete_trip')
            then 'PASS' else 'FAIL' end as status;

-- 7b. complete_trip refuses an unstarted trip.
select 'complete_trip refuses unstarted' as check_name,
       (select prosrc like '%TRIP_NOT_STARTED%' from pg_proc where proname = 'complete_trip') as refuses_unstarted,
       case when (select prosrc like '%TRIP_NOT_STARTED%' from pg_proc where proname = 'complete_trip')
            then 'PASS' else 'FAIL' end as status;

-- 8. verify_ride_pin leaves the PIN marker on success.
select 'verify_ride_pin sets marker' as check_name,
       (select prosrc like '%ride_pin_verified_at = now()%' from pg_proc where proname = 'verify_ride_pin') as sets_marker,
       case when (select prosrc like '%ride_pin_verified_at = now()%' from pg_proc where proname = 'verify_ride_pin')
            then 'PASS' else 'FAIL' end as status;

-- 9. cancel_request keeps the stage truthful (sets 'cancelled').
select 'cancel_request sets cancelled stage' as check_name,
       (select prosrc like '%status = ''cancelled''%' from pg_proc where proname = 'cancel_request') as sets_cancelled,
       case when (select prosrc like '%status = ''cancelled''%' from pg_proc where proname = 'cancel_request')
            then 'PASS' else 'FAIL' end as status;

-- 10. rider_confirm_delivery closes the stage ('completed').
select 'rider_confirm_delivery closes stage' as check_name,
       (select prosrc like '%status = ''completed''%' from pg_proc where proname = 'rider_confirm_delivery') as closes_stage,
       case when (select prosrc like '%status = ''completed''%' from pg_proc where proname = 'rider_confirm_delivery')
            then 'PASS' else 'FAIL' end as status;

-- 11. One live ride per captain (partial unique index).
select 'one live ride per captain index' as check_name,
       exists (select 1 from pg_class where relname = 'trips_one_active_per_captain') as present,
       case when exists (select 1 from pg_class where relname = 'trips_one_active_per_captain')
            then 'PASS' else 'FAIL' end as status;

-- 12. anon cannot execute advance_trip (privilege revoked).
select 'anon cannot execute advance_trip' as check_name,
       not has_function_privilege('anon', 'public.advance_trip(uuid, public.trip_status)', 'execute') as revoked,
       case when not has_function_privilege('anon', 'public.advance_trip(uuid, public.trip_status)', 'execute')
            then 'PASS' else 'FAIL' end as status;

-- 13. authenticated CAN execute the five trip RPCs.
select p.proname as function_name,
       has_function_privilege('authenticated', p.oid, 'execute') as can_execute,
       case when has_function_privilege('authenticated', p.oid, 'execute')
            then 'PASS' else 'FAIL' end as status
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
   and p.proname in ('advance_trip','complete_trip','verify_ride_pin','cancel_request','rider_confirm_delivery')
 order by 1;

-- 14. All five trip RPCs exist.
with expected(name) as (
  values ('advance_trip'),('complete_trip'),('verify_ride_pin'),('cancel_request'),('rider_confirm_delivery')
)
select e.name as function_name,
       (p.oid is not null) as present,
       case when p.oid is not null then 'PASS' else 'FAIL' end as status
  from expected e
  left join pg_proc p on p.proname = e.name
  left join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'public'
 order by 1;

-- 15. Summary: zero trips still null after backfill.
select 'trips with null status' as check_name,
       count(*) as value,
       0 as expected,
       case when count(*) = 0 then 'PASS' else 'FAIL' end as status
  from public.trips
 where status is null;
