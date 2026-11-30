-- =============================================================================
--  FULL_AUDIT.sql — read-only production-readiness audit
--  Project: myptlgscewojxsisulwt  (Tawsellni / توصّلني)
--
--  READ-ONLY. Every statement is a SELECT over catalog views or aggregates over
--  seeded tables. There is no INSERT / UPDATE / DELETE / DDL anywhere in this
--  file, so it is safe to run against production.
--
--  Run it two ways:
--    * Supabase Dashboard → SQL Editor → paste → Run (one result set per query)
--    * psql "$DATABASE_URL" -f supabase/FULL_AUDIT.sql
--
--  Every section prints its own table. Section 12 rolls the whole thing up into
--  the | category | item | expected | actual | status | shape used by
--  `supabase/FULL_AUDIT_RESULTS.md`.
--
--  Expected values come from the 54 migrations in supabase/migrations.
--  Baseline (static, from source): 54 tables, 68 functions, 15 enums,
--  84 indexes (25 of them named idx_*), 6 storage buckets, 8 realtime tables.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 0. Identity — prove which database and which migration head you audited.
-- -----------------------------------------------------------------------------
select current_database()                                     as database,
       current_setting('server_version')                       as pg_version,
       now()                                                  as audited_at,
       (select count(*) from supabase_migrations.schema_migrations) as migrations_applied,
       (select max(version) from supabase_migrations.schema_migrations) as migration_head;

-- -----------------------------------------------------------------------------
-- 1. Tables and their column counts.
--    1a — headline numbers.
-- -----------------------------------------------------------------------------
select count(*) as tables_in_public
  from information_schema.tables
 where table_schema = 'public' and table_type = 'BASE TABLE';

--    1b — per-table column count, ordered the way the docs list them.
select t.table_name                        as table_name,
       count(c.column_name)                as columns,
       count(*) filter (where c.is_nullable = 'NO') as not_null_columns,
       count(*) filter (where c.column_default is not null) as defaulted_columns
  from information_schema.tables t
  join information_schema.columns c
    on c.table_schema = t.table_schema and c.table_name = t.table_name
 where t.table_schema = 'public' and t.table_type = 'BASE TABLE'
 group by t.table_name
 order by t.table_name;

--    1c — tables the migrations create but that are MISSING from the database.
--         An empty result set is the pass condition.
with expected(table_name) as (
  values ('absence_reports'),('app_settings'),('audit_logs'),('captain_profiles'),
         ('cities'),('complaints'),('documents'),('emergency_alerts'),('fraud_alerts'),
         ('governorates'),('grocery_categories'),('grocery_orders'),('grocery_products'),
         ('idempotency_keys'),('levels'),('linked_areas'),('market_categories'),
         ('market_order_items'),('market_orders'),('market_products'),('messages'),
         ('neighborhoods'),('notifications'),('offers'),('otp_requests'),('parent_messages'),
         ('payment_methods'),('post_comments'),('post_likes'),('posts'),('promo_codes'),
         ('ratings'),('requests'),('school_attendance'),('school_invoices'),('school_routes'),
         ('school_subscriptions'),('schools'),('service_types'),('services'),
         ('shipment_checkpoints'),('shipments'),('students'),('topup_requests'),
         ('transactions'),('trip_locations'),('trips'),('user_safety_settings'),
         ('user_two_factor'),('users'),('vehicles'),('violations'),('wallets'),
         ('withdrawal_requests')
)
select e.table_name as missing_table
  from expected e
 where not exists (
   select 1 from information_schema.tables t
    where t.table_schema = 'public' and t.table_name = e.table_name
 );

-- -----------------------------------------------------------------------------
-- 2. Critical columns. One row per column, `present` = t/f.
-- -----------------------------------------------------------------------------
with required(tbl, col) as (
  values ('shipments','sender_name'),('shipments','recipient_name'),
         ('shipments','payment_status'),('shipments','payment_channel'),
         ('shipments','cod_amount'),('shipments','assigned_at'),
         ('shipments','payment_deadline'),('shipments','carrier_id'),
         ('shipments','status'),('shipments','sender_phone'),('shipments','recipient_phone'),
         ('users','two_factor_secret'),('users','two_factor_enabled'),
         ('users','role'),('users','deleted_at'),
         ('app_settings','key'),('app_settings','value'),('app_settings','updated_by'),
         ('app_settings','font_family'),('app_settings','font_scale'),
         ('app_settings','tier_color_intra'),('app_settings','tier_color_inter'),
         ('app_settings','tier_color_travel'),('app_settings','admin_accent_color'),
         ('app_settings','payment_vodafone'),('app_settings','payment_cash'),
         ('app_settings','payment_wallet'),('app_settings','payment_points'),
         ('requests','payment_method'),('requests','tier'),
         ('grocery_orders','idempotency_key'),('grocery_orders','payment_method'),
         ('wallets','balance'),('payment_methods','active'),('payment_methods','code')
)
select r.tbl || '.' || r.col as column_ref,
       (c.column_name is not null) as present,
       c.data_type,
       c.is_nullable
  from required r
  left join information_schema.columns c
    on c.table_schema = 'public' and c.table_name = r.tbl and c.column_name = r.col
 order by r.tbl, r.col;

--    2b — count of missing critical columns (0 is the pass condition).
select count(*) as missing_critical_columns
  from (
    select 1
      from (values ('shipments','sender_name'),('shipments','recipient_name'),
                   ('shipments','payment_status'),('shipments','payment_channel'),
                   ('shipments','cod_amount'),('shipments','assigned_at'),
                   ('shipments','payment_deadline'),
                   ('users','two_factor_secret'),('users','two_factor_enabled')) as r(tbl, col)
     where not exists (
       select 1 from information_schema.columns c
        where c.table_schema = 'public' and c.table_name = r.tbl and c.column_name = r.col
     )
  ) missing;

-- -----------------------------------------------------------------------------
-- 3. RPCs / functions. 3a — every public function with its volatility.
-- -----------------------------------------------------------------------------
select p.proname                                     as function_name,
       pg_get_function_identity_arguments(p.oid)     as arguments,
       case p.provolatile when 'i' then 'immutable'
                           when 's' then 'stable'
                           else 'volatile' end       as volatility,
       p.prosecdef                                   as security_definer,
       p.proretset                                   as returns_set,
       pg_get_function_result(p.oid)                 as returns
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
 order by p.proname;

--    3b — the specific RPCs the app and the acceptance criteria depend on.
with required(fn) as (
  values ('captain_accept_shipment'),('captain_pay_shipment'),('captain_collect_cod'),
         ('check_shipment_payment_deadlines'),('place_grocery_order'),('validate_promo'),
         ('verify_ride_pin'),('nearby_captains'),('eligible_captains_for_ride'),
         ('is_admin'),('is_parent'),('captain_accept_request'),('advance_trip'),
         ('complete_trip'),('accept_offer'),('place_market_order'),('pay_school_invoice'),
         ('ride_confirm_delivery'),('rider_confirm_delivery'),('rate_trip'),
          ('suggest_price'),('company_commission_rate'),('commission_rate_for'),
         ('count_eligible_captains'),('refresh_captain_level'),('admin_overview')
)
select r.fn as required_rpc,
       exists (
         select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname = r.fn
       ) as present
  from required r
 order by r.fn;

--    3c — signature drift guard for the four money RPCs: the argument list the
--         Flutter war layer calls with. A change here breaks the app silently.
select p.proname as function_name,
       pg_get_function_identity_arguments(p.oid) as arguments
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
   and p.proname in ('captain_accept_shipment','captain_pay_shipment',
                     'captain_collect_cod','place_grocery_order','validate_promo')
 order by p.proname;

-- -----------------------------------------------------------------------------
-- 4. RLS. 4a — tables WITHOUT row level security. Must be empty.
-- -----------------------------------------------------------------------------
select c.relname as table_without_rls
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public'
   and c.relkind = 'r'
   and not c.relrowsecurity
 order by c.relname;

--    4b — every table with its policy count. A table with RLS on and zero
--         policies is closed to everyone but service_role: check each one.
select c.relname                                       as table_name,
       c.relrowsecurity                                as rls_enabled,
       count(p.polname)                                as policies,
       string_agg(p.polname, ', ' order by p.polname)   as policy_names
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  left join pg_policy p on p.polrelid = c.oid
 where n.nspname = 'public' and c.relkind = 'r'
 group by c.relname, c.relrowsecurity
 order by c.relrowsecurity, policies, c.relname;

--    4c — headline: RLS coverage.
select count(*)                                as public_tables,
       count(*) filter (where c.relrowsecurity) as with_rls,
       count(*) filter (where not c.relrowsecurity) as without_rls
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r';

-- -----------------------------------------------------------------------------
-- 5. Storage buckets and their object policies.
-- -----------------------------------------------------------------------------
select b.id            as bucket_id,
       b.name          as bucket_name,
       b.public        as is_public,
       b.file_size_limit,
       (select count(*) from storage.objects o where o.bucket_id = b.id) as objects
  from storage.buckets b
 order by b.id;

--    5b — buckets expected by the app (0005/0038) and whether they exist.
with expected(bucket_id) as (
  values ('service-images'),('vehicle-images'),('school-logos'),
         ('ride-recordings'),('avatars'),('documents'),
         ('market'),('payment-proofs'),('service-art')
)
select e.bucket_id as expected_bucket,
       exists (select 1 from storage.buckets b where b.id = e.bucket_id) as present
  from expected e
 order by e.bucket_id;

--    5c — storage RLS: every policy on storage.objects.
select policyname, cmd, roles::text, qual::text, with_check::text
  from pg_policies
 where schemaname = 'storage' and tablename = 'objects'
 order by policyname;

-- -----------------------------------------------------------------------------
-- 6. Realtime publication membership.
-- -----------------------------------------------------------------------------
select schemaname, tablename
  from pg_publication_tables
 where pubname = 'supabase_realtime' and schemaname = 'public'
 order by tablename;

--    6b — the ten tables the app subscribes to, and whether each is published.
with expected(tbl) as (
  values ('requests'),('trips'),('shipments'),('shipment_checkpoints'),('messages'),
         ('notifications'),('grocery_orders'),('emergency_alerts'),('offers')
)
select e.tbl as table_name,
       exists (
         select 1 from pg_publication_tables p
          where p.pubname = 'supabase_realtime' and p.schemaname = 'public'
            and p.tablename = e.tbl
       ) as published
  from expected e
 order by e.tbl;

-- -----------------------------------------------------------------------------
-- 7. Seed data.
-- -----------------------------------------------------------------------------
select 'services'            as seed, count(*) as row_count, 4  as expected from public.services
union all
select 'service_types',      count(*), 8  from public.service_types
union all
select 'payment_methods',    count(*), 15 from public.payment_methods
union all
select 'governorates',       count(*), 9  from public.governorates
union all
select 'neighborhoods',      count(*), 6  from public.neighborhoods
union all
select 'grocery_categories', count(*), 6  from public.grocery_categories
union all
select 'grocery_products',   count(*), 20 from public.grocery_products
union all
select 'levels',             count(*), 0  from public.levels
union all
select 'users',              count(*), 0  from public.users
order by seed;

--    7b — the fifteen payment methods and their live `active` flag.
select code, name_ar, kind, sort_order, active
  from public.payment_methods
 order by sort_order, code;

--    7c — services catalogue with its bookmark.
select code, name, scope, base_fare, per_km, per_min, min_fare, active
  from public.service_types
 order by sort_order, code;

-- -----------------------------------------------------------------------------
-- 8. Indexes.
-- -----------------------------------------------------------------------------
select count(*)                                              as indexes_on_public,
       count(*) filter (where i.indexname like 'idx\_%')      as named_idx_prefix,
       count(*) filter (where i.indexname like '%\_pkey')     as primary_keys,
       count(*) filter (where i.indexname like '%\_key')      as unique_keys
  from pg_indexes i
 where i.schemaname = 'public';

--    8b — indexes that exist on disk but are never scanned: dead weight that
--         slows every write. Informational, not a failure.
select i.indexrelname                        as index_name,
       i.relname                             as table_name,
       i.idx_scan                            as scans,
       pg_size_pretty(pg_relation_size(i.indexrelid)) as size
  from pg_stat_user_indexes i
  join pg_index x on x.indexrelid = i.indexrelid
 where i.schemaname = 'public'
   and i.idx_scan = 0
   and not x.indisunique
   and not x.indisprimary
 order by pg_relation_size(i.indexrelid) desc
 limit 25;

-- -----------------------------------------------------------------------------
-- 9. app_settings — every admin-controlled value.
-- -----------------------------------------------------------------------------
select key,
       jsonb_typeof(value)          as value_type,
       length(value::text)          as bytes,
       updated_at,
       updated_by
  from public.app_settings
 order by key;

--    9b — the keys the app reads, and whether each row exists.
with expected(key) as (
  values ('theme'),('pricing_rules'),('payments'),('vehicle_options'),('feature_flags'),
         ('use_new_shells'),('safety_panel_enabled'),('realtime_enabled'),
         ('font_customization_enabled'),('payment_selector_enabled'),
         ('shipment_payment_grace_minutes'),('shipment_auto_assign_deadline_minutes'),
         ('shipment_platform_fee_percent'),('booking_rules'),('market_zones'),
         ('service_art'),('notifications'),('news_feed')
)
select e.key as setting_key,
       exists (select 1 from public.app_settings s where s.key = e.key) as present,
       (select jsonb_typeof(s.value) from public.app_settings s where s.key = e.key) as value_type
  from expected e
 order by e.key;

--    9c — the fifteen payment_* mirror columns and their values.
select key,
       payment_vodafone, payment_orange, payment_etisalat, payment_we, payment_instapay,
       payment_fawry, payment_visa, payment_mastercard, payment_meeza, payment_apple,
       payment_google, payment_cash, payment_wallet, payment_valu, payment_points
  from public.app_settings
 where key = 'payments';

--    9d — drift between the three places the fifteen switches live.
--         `payment_methods.active`, the `payment_<code>` columns and
--         `payments.value.enabled` must always agree. Any non-zero count is a bug.
select pm.code,
       pm.active                                            as payment_methods_active,
       (to_jsonb(s) ->> ('payment_' || pm.code))::boolean     as mirror_column,
       coalesce(
         (select true from jsonb_array_elements_text(coalesce(s.value -> 'enabled', '[]'::jsonb)) e
           where e = pm.code limit 1), false)                 as in_enabled_array
  from public.payment_methods pm
  left join public.app_settings s on s.key = 'payments'
 order by pm.sort_order, pm.code;

-- -----------------------------------------------------------------------------
-- 10. Constraint audit — which payment codes each service table accepts.
--     This is the section that catches "the admin enabled 15 methods but the
--     backend only stores 4".
-- -----------------------------------------------------------------------------
select conrelid::regclass::text as table_name,
       conname                 as constraint_name,
       pg_get_constraintdef(oid) as definition
  from pg_constraint
 where connamespace = 'public'::regnamespace
   and contype = 'c'
   and (pg_get_constraintdef(oid) ilike '%payment%'
        or pg_get_constraintdef(oid) ilike '%cash%'
        or pg_get_constraintdef(oid) ilike '%wallet%')
 order by 1, 2;

-- -----------------------------------------------------------------------------
-- 11. Row-level health: counts that must be believable before an Alpha.
-- -----------------------------------------------------------------------------
select 'users'                as entity, count(*) as row_count from public.users
union all select 'captains',            count(*) from public.users where role = 'captain'
union all select 'requests',            count(*) from public.requests
union all select 'trips',               count(*) from public.trips
union all select 'shipments',           count(*) from public.shipments
union all select 'shipments_open',      count(*) from public.shipments
                                          where carrier_id is null and status = 'pending'
union all select 'grocery_orders',      count(*) from public.grocery_orders
union all select 'school_subscriptions',count(*) from public.school_subscriptions
union all select 'students',            count(*) from public.students
union all select 'wallets',             count(*) from public.wallets
union all select 'transactions',        count(*) from public.transactions
order by entity;

--    11b — shipments past their payment deadline that were never rolled back.
--          Must be 0: `check_shipment_payment_deadlines()` clears `carrier_id`.
select count(*) as expired_but_still_assigned
  from public.shipments
 where carrier_id is not null
   and payment_status = 'pending'
   and payment_deadline is not null
   and payment_deadline < now();

--    11c — COD shipments whose money was never collected.
select count(*) as cod_uncollected
  from public.shipments
 where payment_channel = 'cod'
   and payment_status = 'cod_to_carrier'
   and status in ('delivered', 'completed');

-- -----------------------------------------------------------------------------
-- 12. Verdict roll-up — the exact table shape of FULL_AUDIT_RESULTS.md.
-- -----------------------------------------------------------------------------
with facts as (
  select
    (select count(*) from information_schema.tables
      where table_schema='public' and table_type='BASE TABLE')                     as tables,
    (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public')                                                    as funcs,
    (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relkind='r' and not c.relrowsecurity)         as no_rls,
    (select count(*) from pg_indexes where schemaname='public')                    as indexes,
    (select count(*) from storage.buckets)                                         as buckets,
    (select count(*) from pg_publication_tables
      where pubname='supabase_realtime' and schemaname='public')                   as realtime,
    (select count(*) from public.payment_methods)                                  as methods,
    (select count(*) from public.governorates)                                     as govs,
    (select count(*) from public.neighborhoods)                                    as hoods,
    (select count(*) from public.grocery_categories)                               as cats,
    (select count(*) from public.grocery_products)                                 as prods,
    (select count(*) from public.services)                                         as svcs
)
select 'Schema'  as category, 'public tables'        as item, 54  as expected, tables   as actual, case when tables   >= 54 then 'PASS' else 'FAIL' end as status from facts
union all select 'Schema',  'public functions',        68, funcs,   case when funcs   >= 68 then 'PASS' else 'FAIL' end from facts
union all select 'Security','tables without RLS',       0, no_rls,  case when no_rls  =  0  then 'PASS' else 'FAIL' end from facts
union all select 'Schema',  'indexes',                138, indexes, case when indexes >= 138 then 'PASS' else 'FAIL' end from facts
union all select 'Storage', 'buckets',                  6, buckets, case when buckets >= 6  then 'PASS' else 'FAIL' end from facts
union all select 'Realtime','published tables',         9, realtime,case when realtime>= 9  then 'PASS' else 'FAIL' end from facts
union all select 'Seeds',   'payment_methods',         15, methods, case when methods = 15 then 'PASS' else 'FAIL' end from facts
union all select 'Seeds',   'governorates',             9, govs,    case when govs    =  9 then 'PASS' else 'FAIL' end from facts
union all select 'Seeds',   'neighborhoods',            6, hoods,   case when hoods   >= 6 then 'PASS' else 'FAIL' end from facts
union all select 'Seeds',   'grocery_categories',       6, cats,    case when cats    >= 6 then 'PASS' else 'FAIL' end from facts
union all select 'Seeds',   'grocery_products',        20, prods,   case when prods   >=20 then 'PASS' else 'FAIL' end from facts
union all select 'Seeds',   'services',                 4, svcs,    case when svcs    >= 4 then 'PASS' else 'FAIL' end from facts
order by category, item;

-- =============================================================================
--  End of read-only audit. Any result here can be pasted straight into
--  supabase/FULL_AUDIT_RESULTS.md.
-- =============================================================================
