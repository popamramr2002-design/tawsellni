-- verification for 0044 — PostGIS spatial indexing (DEBT-034)
-- Every row must be OK. Read-only. The final query is the functional check:
-- it must return no error (0 rows is fine on an empty fixture).
with checks(kind, name, ok) as (
  select 'extension', 'postgis installed', exists (select 1 from pg_extension where extname = 'postgis')
  union all select 'column', 'captain_profiles.current_lat',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'captain_profiles' and column_name = 'current_lat')
  union all select 'column', 'captain_profiles.current_lng',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'captain_profiles' and column_name = 'current_lng')
  union all select 'column', 'captain_profiles.is_online',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'captain_profiles' and column_name = 'is_online')
  union all select 'column', 'captain_profiles.current_location is GENERATED STORED',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'captain_profiles' and column_name = 'current_location' and is_generated = 'ALWAYS')
  union all select 'index', 'idx_captains_location_gist', to_regclass('public.idx_captains_location_gist') is not null
  union all select 'function', 'nearby_captains(double,double,int)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'nearby_captains')
  union all select 'function', 'captain_set_location(double,double,boolean)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'captain_set_location')
  union all select 'grant', 'authenticated can execute nearby_captains',
    has_function_privilege('authenticated', 'public.nearby_captains(double precision, double precision, int)', 'EXECUTE')
  union all select 'grant', 'authenticated can execute captain_set_location',
    has_function_privilege('authenticated', 'public.captain_set_location(double precision, double precision, boolean)', 'EXECUTE')
)
select kind, name, ok, case when ok then 'OK' else 'MISSING' end as status
  from checks
 order by ok, kind, name;

-- Functional check: must not raise.
select count(*) as nearby_captains_at_tahrir
  from public.nearby_captains(30.0444, 31.2357, 1000);
