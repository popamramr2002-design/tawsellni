-- ============================================================================
-- supabase/verify_test_users.sql — checks what SEED_TEST_USERS.sql created.
--
-- Run after the seed (Dashboard → SQL Editor → paste → Run). Read-only.
-- Output: 16 rows, each with expected / actual / status (OK or MISSING).
-- A full pass is 16 OK and 0 MISSING.
-- ============================================================================

with t as (
  select
    (select u.id from auth.users u where u.email = 'rider-test@tawsila.local')   as rider_id,
    (select u.id from auth.users u where u.email = 'captain-test@tawsila.local') as captain_id,
    (select u.id from auth.users u where u.email = 'parent-test@tawsila.local')  as parent_id,
    (select u.id from auth.users u where u.email = 'admin-test@tawsila.local')   as admin_id
),
ids as (
  select rider_id as id from t
  union select captain_id from t
  union select parent_id  from t
  union select admin_id   from t
),
checks as (
  select 1 as n, 'auth.users — rider-test@tawsila.local' as "check",
         'row exists' as expected,
         coalesce((select rider_id::text from t), 'missing') as actual,
         case when (select rider_id from t) is null then 'MISSING' else 'OK' end as status
  union all
  select 2, 'public.users — rider-test (role rider, active, role_selected)',
         'rider / active / true',
         coalesce((select u.role::text || ' / ' || u.status || ' / ' || u.role_selected
                     from public.users u where u.id = (select rider_id from t)), 'missing'),
         case when exists (select 1 from public.users u
                            where u.id = (select rider_id from t)
                              and u.role = 'rider' and u.status = 'active' and u.role_selected)
              then 'OK' else 'MISSING' end
  union all
  select 3, 'auth.users — captain-test@tawsila.local',
         'row exists',
         coalesce((select captain_id::text from t), 'missing'),
         case when (select captain_id from t) is null then 'MISSING' else 'OK' end
  union all
  select 4, 'public.users — captain-test (role captain, active)',
         'captain / active',
         coalesce((select u.role::text || ' / ' || u.status
                     from public.users u where u.id = (select captain_id from t)), 'missing'),
         case when exists (select 1 from public.users u
                            where u.id = (select captain_id from t)
                              and u.role = 'captain' and u.status = 'active')
              then 'OK' else 'MISSING' end
  union all
  select 5, 'captain_profiles — captain-test (active + docs_verified)',
         'active / docs_verified = true',
         coalesce((select cp.active::text || ' / ' || cp.docs_verified::text
                     from public.captain_profiles cp where cp.user_id = (select captain_id from t)),
                  'missing'),
         case when exists (select 1 from public.captain_profiles cp
                            where cp.user_id = (select captain_id from t)
                              and cp.active and cp.docs_verified)
              then 'OK' else 'MISSING' end
  union all
  select 6, 'captain_profiles — captain-test (is_female_verified)',
         'is_female_verified = true',
         coalesce((select cp.is_female_verified::text
                     from public.captain_profiles cp where cp.user_id = (select captain_id from t)),
                  'missing'),
         case when exists (select 1 from public.captain_profiles cp
                            where cp.user_id = (select captain_id from t)
                              and cp.is_female_verified)
              then 'OK' else 'MISSING' end
  union all
  select 7, 'auth.users — parent-test@tawsila.local',
         'row exists',
         coalesce((select parent_id::text from t), 'missing'),
         case when (select parent_id from t) is null then 'MISSING' else 'OK' end
  union all
  select 8, 'public.users — parent-test (guardian is a rider)',
         'rider / active',
         coalesce((select u.role::text || ' / ' || u.status
                     from public.users u where u.id = (select parent_id from t)), 'missing'),
         case when exists (select 1 from public.users u
                            where u.id = (select parent_id from t)
                              and u.role = 'rider' and u.status = 'active')
              then 'OK' else 'MISSING' end
  union all
  select 9, 'students — parent-test children',
         '2 rows',
         (select count(*)::text from public.students s
           where s.guardian_id = (select parent_id from t)),
         case when (select count(*) from public.students s
                     where s.guardian_id = (select parent_id from t)) = 2
              then 'OK' else 'MISSING' end
  union all
  select 10, 'students — children are linked to a school',
         '2 rows with school_id',
         (select count(*)::text from public.students s
           where s.guardian_id = (select parent_id from t) and s.school_id is not null),
         case when (select count(*) from public.students s
                     where s.guardian_id = (select parent_id from t)
                       and s.school_id is not null) = 2
              then 'OK' else 'MISSING' end
  union all
  select 11, 'auth.users — admin-test@tawsila.local',
         'row exists',
         coalesce((select admin_id::text from t), 'missing'),
         case when (select admin_id from t) is null then 'MISSING' else 'OK' end
  union all
  select 12, 'public.users — admin-test (role admin)',
         'admin / active',
         coalesce((select u.role::text || ' / ' || u.status
                     from public.users u where u.id = (select admin_id from t)), 'missing'),
         case when exists (select 1 from public.users u
                            where u.id = (select admin_id from t)
                              and u.role = 'admin' and u.status = 'active')
              then 'OK' else 'MISSING' end
  union all
  select 13, 'user_safety_settings — one row per test user',
         '4 rows',
         (select count(*)::text from public.user_safety_settings ss
           where ss.user_id in (select id from ids)),
         case when (select count(*) from public.user_safety_settings ss
                     where ss.user_id in (select id from ids)) = 4
              then 'OK' else 'MISSING' end
  union all
  select 14, 'auth.identities — email provider for all four',
         '4 rows',
         (select count(*)::text from auth.identities i
           where i.provider = 'email' and i.user_id in (select id from ids)),
         case when (select count(*) from auth.identities i
                     where i.provider = 'email' and i.user_id in (select id from ids)) = 4
              then 'OK' else 'MISSING' end
  union all
  select 15, 'public.users — role_selected on all four',
         '4 rows with role_selected = true',
         (select count(*)::text from public.users u
           where u.id in (select id from ids) and u.role_selected),
         case when (select count(*) from public.users u
                     where u.id in (select id from ids) and u.role_selected) = 4
              then 'OK' else 'MISSING' end
  union all
  select 16, 'eligible_captains_for_ride() — sees captain-test',
         'captain-test in the result',
         coalesce((
           select count(*)::text
             from public.eligible_captains_for_ride((select rider_id from t), gen_random_uuid()) e
            where e.captain_id = (select captain_id from t)
         ), '0'),
         case when (
           select count(*)
             from public.eligible_captains_for_ride((select rider_id from t), gen_random_uuid()) e
            where e.captain_id = (select captain_id from t)
         ) = 1 then 'OK' else 'MISSING' end
)
select n,
       "check",
       expected,
       actual,
       status
  from checks
 order by n;
