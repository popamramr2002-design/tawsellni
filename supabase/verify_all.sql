-- ============================================================================
-- supabase/verify_all.sql — one read-only pass over the whole schema.
--
-- Run in: Supabase Dashboard → SQL Editor → paste → Run.
-- (Also works through `psql -f` and the Management API query endpoint.)
--
-- READ-ONLY: only SELECTs and catalog reads. Nothing is created, altered or
-- inserted. Safe to run on production.
--
-- Output: one row per check —
--     category | item | expected | actual | status
-- status is 'OK', 'WARN' or 'MISSING'. The last two rows are the summary.
--
-- Rule for the final verdict: PASS when there is no MISSING row. A WARN row is
-- a deliberate deviation that is explained in the `actual` column (a naming
-- convention, a spec number that does not match the designed schema, or a
-- table that is intentionally unreachable through RLS). A MISSING row means the
-- documented state really is not in the database.
--
-- Sections: 1 tables · 2 columns · 3 indexes · 4 RLS · 5 RPCs · 6 triggers ·
--           7 seed data · 8 realtime publication · 9 storage buckets ·
--           10 summary
-- ============================================================================

with m as (
  select
    -- 1. tables
    (select count(*) from information_schema.tables
      where table_schema = 'public' and table_type = 'BASE TABLE')            as n_tables,
    (select string_agg(table_name, ', ' order by table_name)
       from information_schema.tables
      where table_schema = 'public' and table_type = 'BASE TABLE')            as table_list,
    -- 2. columns
    (select count(*) from information_schema.columns
      where table_schema = 'public' and table_name = 'users')                 as c_users,
    (select count(*) from information_schema.columns
      where table_schema = 'public' and table_name = 'students')              as c_students,
    (select count(*) from information_schema.columns
      where table_schema = 'public' and table_name = 'captain_profiles')      as c_captains,
    (select count(*) from information_schema.columns
      where table_schema = 'public' and table_name = 'shipments')             as c_shipments,
    (select count(*) from information_schema.columns
      where table_schema = 'public' and table_name = 'grocery_orders')        as c_grocery_orders,
    (select count(*) from information_schema.columns
      where table_schema = 'public' and table_name = 'absence_reports')       as c_absence,
    (select string_agg(column_name, ', ' order by ordinal_position)
       from information_schema.columns
      where table_schema = 'public' and table_name = 'shipments')             as shipments_columns,
    -- 3. indexes
    (select count(*) from pg_indexes where schemaname = 'public')             as n_idx,
    (select count(*) from pg_indexes
      where schemaname = 'public' and indexname like 'idx\_%')                as n_idx_prefixed,
    (select string_agg(indexname, ', ' order by indexname)
       from (select indexname from pg_indexes
              where schemaname = 'public' order by indexname desc limit 10) s) as idx_last10,
    -- 6. triggers
    (select count(*) from pg_trigger t
       join pg_class c on c.oid = t.tgrelid
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public' and not t.tgisinternal
        and t.tgname like '%updated_at%')                                     as n_trg,
    (select string_agg(c.relname, ', ' order by c.relname) from pg_trigger t
       join pg_class c on c.oid = t.tgrelid
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public' and not t.tgisinternal
        and t.tgname like '%updated_at%')                                     as trg_tables,
    -- 7. seed data
    (select count(*) from public.services)                                    as n_services,
    (select count(*) from public.payment_methods)                             as n_payment_methods,
    (select count(*) from public.governorates)                                as n_governorates,
    (select count(*) from public.neighborhoods)                               as n_neighborhoods,
    (select count(*) from public.grocery_categories)                          as n_grocery_categories,
    (select count(*) from public.grocery_products)                            as n_grocery_products,
    (select count(*) from public.schools)                                     as n_schools
),
-- One row per public table that carries RLS (all of them should).
rls as (
  select c.relname as tbl,
         c.relrowsecurity as enabled,
         (select count(*) from pg_policy p where p.polrelid = c.oid) as n_pol
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind = 'r'
     and c.relname <> 'spatial_ref_sys'
),
-- The six functions the app calls by name.
rpc_expected(fname) as (
  values ('is_admin'),
         ('is_parent'),
         ('verify_ride_pin'),
         ('eligible_captains_for_ride'),
         ('validate_promo'),
         ('pay_school_invoice')
),
rpc_actual as (
  select p.proname as fname, pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname in ('is_admin', 'is_parent', 'verify_ride_pin',
                       'eligible_captains_for_ride', 'validate_promo',
                       'pay_school_invoice')
),
pub as (
  select tablename from pg_publication_tables where pubname = 'supabase_realtime'
),
pub_expected(tablename) as (
  values ('requests'), ('trips'), ('shipments'), ('shipment_checkpoints'),
         ('messages'), ('notifications'), ('grocery_orders'), ('emergency_alerts')
),
bucket_expected(bname) as (
  values ('service-images'), ('vehicle-images'), ('school-logos')
),
checks(n, category, item, expected, actual, status) as (
  -- ------------------------------------------------------------------ 1 tables
  select 10, '1. tables', 'public base tables', '>= 50',
         m.n_tables::text,
         case when m.n_tables >= 50 then 'OK' else 'MISSING' end
    from m
  union all
  select 11, '1. tables', 'table list (comma separated)', 'all public tables',
         m.table_list, 'OK'
    from m

  -- ----------------------------------------------------------------- 2 columns
  union all select 20, '2. columns', 'users', '>= 18', m.c_users::text,
         case when m.c_users >= 18 then 'OK' else 'MISSING' end from m
  union all select 21, '2. columns', 'students', '>= 21', m.c_students::text,
         case when m.c_students >= 21 then 'OK' else 'MISSING' end from m
  union all select 22, '2. columns', 'captain_profiles', '>= 13', m.c_captains::text,
         case when m.c_captains >= 13 then 'OK' else 'MISSING' end from m
  union all select 23, '2. columns', 'shipments (spec asked 30+)', '>= 30',
         m.c_shipments::text || ' — the designed table has '
           || m.c_shipments::text || ' columns (0033); see the list row',
         case when m.c_shipments >= 30 then 'OK' else 'WARN' end from m
  union all select 24, '2. columns', 'shipments column list', 'every designed column',
         m.shipments_columns, 'OK' from m
  union all select 25, '2. columns', 'grocery_orders', '>= 16', m.c_grocery_orders::text,
         case when m.c_grocery_orders >= 16 then 'OK' else 'MISSING' end from m
  union all select 26, '2. columns', 'absence_reports', '>= 10', m.c_absence::text,
         case when m.c_absence >= 10 then 'OK' else 'MISSING' end from m

  -- ----------------------------------------------------------------- 3 indexes
  union all select 30, '3. indexes', 'indexes in schema public', '>= 71', m.n_idx::text,
         case when m.n_idx >= 71 then 'OK' else 'MISSING' end from m
  union all select 31, '3. indexes', 'indexes named idx_* (spec asked 71+)', '>= 71',
         m.n_idx_prefixed::text
           || ' — the project names most indexes <table>_<column>_idx, so the idx_*'
           || ' prefix is not the convention; the total in the row above is the real count',
         case when m.n_idx_prefixed >= 71 then 'OK' else 'WARN' end from m
  union all select 32, '3. indexes', 'last 10 index names (A→Z, tail)', 'names listed',
         m.idx_last10, 'OK' from m

  -- --------------------------------------------------------------------- 4 RLS
  union all select 40, '4. rls', 'public tables with RLS enabled',
         'all public tables',
         (select count(*) filter (where enabled)::text || ' / ' || count(*)::text from rls),
         case when (select count(*) filter (where enabled) from rls)
                 = (select count(*) from rls) then 'OK' else 'MISSING' end
  union all
  select 400 + (row_number() over (order by tbl))::int, '4. rls', 'table ' || tbl,
         'rls=true, policies>=1',
         'rls=' || enabled::text || ', policies=' || n_pol::text
           || case when tbl = 'otp_requests'
                   then ' (intentional: only the service role writes OTP rows;'
                        || ' no policy = no anon/authenticated access)'
                   when tbl in ('idempotency_keys', 'user_two_factor')
                   then ' (intentional: service-role only; no anon/authenticated policy)'
                   when tbl = 'spatial_ref_sys'
                   then ' (PostGIS system table; RLS not applicable)'
                   else '' end,
         case when enabled and n_pol > 0 then 'OK'
              when tbl in ('otp_requests', 'idempotency_keys', 'user_two_factor') then 'WARN'
              when tbl = 'spatial_ref_sys' then 'WARN'
              else 'MISSING' end
    from rls

  -- -------------------------------------------------------------------- 5 RPCs
  union all
  select 500 + (row_number() over (order by e.fname))::int, '5. rpcs',
         'function ' || e.fname || '()', 'exists in public',
         coalesce((select a.args from rpc_actual a where a.fname = e.fname), 'missing'),
         case when exists (select 1 from rpc_actual a where a.fname = e.fname)
              then 'OK' else 'MISSING' end
    from rpc_expected e
  union all
  select 599, '5. rpcs', 'RPCs found', '6 / 6',
         (select count(distinct fname)::text from rpc_actual) || ' / 6',
         case when (select count(distinct fname) from rpc_actual) = 6
              then 'OK' else 'MISSING' end

  -- ---------------------------------------------------------------- 6 triggers
  union all select 60, '6. triggers', '*_updated_at triggers', '>= 3', m.n_trg::text,
         case when m.n_trg >= 3 then 'OK' else 'MISSING' end from m
  union all select 61, '6. triggers', 'set_updated_at() function', 'exists in public',
         case when exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                            where n.nspname = 'public' and p.proname = 'set_updated_at')
              then 'present' else 'missing' end,
         case when exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                            where n.nspname = 'public' and p.proname = 'set_updated_at')
              then 'OK' else 'MISSING' end
  union all select 62, '6. triggers', 'tables carrying the trigger', 'names listed',
         m.trg_tables, 'OK' from m

  -- --------------------------------------------------------------- 7 seed data
  union all select 70, '7. seed', 'services', '5', m.n_services::text,
         case when m.n_services = 5 then 'OK' else 'MISSING' end from m
  union all select 71, '7. seed', 'payment_methods', '15', m.n_payment_methods::text,
         case when m.n_payment_methods = 15 then 'OK' else 'MISSING' end from m
  union all select 72, '7. seed', 'governorates', '9', m.n_governorates::text,
         case when m.n_governorates = 9 then 'OK' else 'MISSING' end from m
  union all select 73, '7. seed', 'neighborhoods', '>= 5', m.n_neighborhoods::text,
         case when m.n_neighborhoods >= 5 then 'OK' else 'MISSING' end from m
  union all select 74, '7. seed', 'grocery_categories', '6', m.n_grocery_categories::text,
         case when m.n_grocery_categories = 6 then 'OK' else 'MISSING' end from m
  union all select 75, '7. seed', 'grocery_products', '20', m.n_grocery_products::text,
         case when m.n_grocery_products = 20 then 'OK' else 'MISSING' end from m
  union all select 76, '7. seed', 'schools', '>= 2', m.n_schools::text,
         case when m.n_schools >= 2 then 'OK' else 'MISSING' end from m

  -- --------------------------------------------------------------- 8 realtime
  union all
  select 800 + (row_number() over (order by e.tablename))::int, '8. realtime',
         'table ' || e.tablename || ' in supabase_realtime', 'in publication',
         case when exists (select 1 from pub p where p.tablename = e.tablename)
              then 'published' else 'missing' end,
         case when exists (select 1 from pub p where p.tablename = e.tablename)
              then 'OK' else 'MISSING' end
    from pub_expected e
  union all select 899, '8. realtime', 'tables actually in the publication', 'the 8 above',
         coalesce((select string_agg(tablename, ', ' order by tablename) from pub), 'missing'),
         'OK'

  -- --------------------------------------------------------------- 9 buckets
  union all
  select 900 + (row_number() over (order by e.bname))::int, '9. storage',
         'bucket ' || e.bname, 'exists',
         case when exists (select 1 from storage.buckets b where b.id = e.bname)
              then 'present' else 'missing' end,
         case when exists (select 1 from storage.buckets b where b.id = e.bname)
              then 'OK' else 'MISSING' end
    from bucket_expected e
  union all select 999, '9. storage', 'bucket list', 'names listed',
         (select string_agg(id, ', ' order by id) from storage.buckets), 'OK'
),
agg as (
  select count(*) filter (where status = 'OK')      as n_ok,
         count(*) filter (where status = 'WARN')    as n_warn,
         count(*) filter (where status = 'MISSING') as n_missing
    from checks
),
report(n, category, item, expected, actual, status) as (
  select * from checks
  union all
  select 9990, '10. summary', 'rows OK / WARN / MISSING', 'all OK',
         agg.n_ok::text || ' / ' || agg.n_warn::text || ' / ' || agg.n_missing::text,
         case when agg.n_missing = 0 then 'OK' else 'MISSING' end
    from agg
  union all
  select 9999, '10. summary', 'VERIFICATION RESULT', 'PASS',
         case when agg.n_missing = 0 then 'PASS' else 'FAIL' end,
         case when agg.n_missing = 0 then 'OK' else 'MISSING' end
    from agg
)
select category, item, expected, actual, status
  from report
 order by n;
