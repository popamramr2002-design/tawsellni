-- Phase 12 Part G — structural verification for 0052.
-- Read-only. Every row must say OK.
with checks as (
  select * from (values
    ('function', 'count_eligible_captains exists',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and p.proname = 'count_eligible_captains')),
    ('function', 'count_eligible_captains is stable',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and p.proname = 'count_eligible_captains' and p.provolatile = 's')),
    ('function', 'count_eligible_captains is definer-rights (RLS-safe aggregate)',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and p.proname = 'count_eligible_captains' and p.prosecdef)),
    ('function', 'count_eligible_captains filters on is_female_verified',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and p.proname = 'count_eligible_captains'
                 and p.prosrc like '%is_female_verified%')),
    ('grant', 'authenticated may count captains',
      has_function_privilege('authenticated', 'public.count_eligible_captains(double precision,double precision,boolean,integer)', 'EXECUTE')),
    ('grant', 'anon may count captains (booking works before sign-in)',
      has_function_privilege('anon', 'public.count_eligible_captains(double precision,double precision,boolean,integer)', 'EXECUTE'))
  ) as t(kind, name, ok)
)
select kind, name, ok, case when ok then 'OK' else 'MISSING' end as status
  from checks
 order by ok, kind, name;
