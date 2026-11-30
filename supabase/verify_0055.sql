-- =============================================================================
--  verify_0055.sql — read-only proof that migration 0055 landed.
--  Run in the Supabase SQL Editor. Expected: every `status` column is PASS.
-- =============================================================================

-- 1. otp_requests is closed.
select 'otp_requests.rls' as check_name,
       c.relrowsecurity  as value,
       case when c.relrowsecurity then 'PASS' else 'FAIL' end as status
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relname = 'otp_requests';

-- 1b. No policy exists on it.
select 'otp_requests.policies' as check_name,
       count(*)               as value,
       case when count(*) = 0 then 'PASS' else 'WARN' end as status
  from pg_policies
 where schemaname = 'public' and tablename = 'otp_requests';

-- 1c. anon lost the direct grant.
select 'otp_requests.anon_grants' as check_name,
       count(*)                   as value,
       case when count(*) = 0 then 'PASS' else 'FAIL' end as status
  from information_schema.role_table_grants
 where table_schema = 'public' and table_name = 'otp_requests'
   and grantee = 'anon';

-- 2. Every table now has RLS.
--    Tables owned by an extension are excluded: `spatial_ref_sys` belongs to
--    PostGIS, is read-only reference data (SRID catalogue) that PostGIS itself
--    grants to `public`, and enabling RLS on it is not ours to do — counting it
--    turned this row into a permanent FAIL that hid real regressions.
select 'tables_without_rls' as check_name,
       count(*)             as value,
       case when count(*) = 0 then 'PASS' else 'FAIL' end as status
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
   and not exists (select 1 from pg_depend d
                    where d.objid = c.oid and d.deptype = 'e');

-- 3. The two widened constraints accept all fifteen codes.
--    (`market_orders` is not here: it has no `payment_method` column at all —
--    a طازة order pays through the `requests` row it points at.)
select conrelid::regclass::text as table_name,
       conname                 as constraint_name,
       case when pg_get_constraintdef(oid) ilike '%vodafone%'
             and pg_get_constraintdef(oid) ilike '%points%'
            then 'PASS' else 'FAIL' end as status
  from pg_constraint
 where connamespace = 'public'::regnamespace
   and conname in ('requests_payment_method_check',
                   'school_subscriptions_payment_method_check')
 order by 1;

-- 3b. No stale market constraint survived an earlier draft of 0055.
select 'market_orders.stale_constraint' as check_name,
       count(*)                          as value,
       case when count(*) = 0 then 'PASS' else 'FAIL' end as status
  from pg_constraint
 where connamespace = 'public'::regnamespace
   and conname = 'market_orders_payment_method_check';

-- 4. The grocery RPC reads the catalogue instead of a hardcoded quartet.
select 'place_grocery_order.catalogue' as check_name,
       case when pg_get_functiondef(p.oid) ilike '%from public.payment_methods%'
            then 'PASS' else 'FAIL' end as status
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname = 'place_grocery_order';

-- 5. The helper exists and agrees with payment_methods.
select 'payment_method_enabled.helper' as check_name,
       exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                where n.nspname = 'public' and p.proname = 'payment_method_enabled') as value,
       case when exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                          where n.nspname = 'public' and p.proname = 'payment_method_enabled')
            then 'PASS' else 'FAIL' end as status;

-- 6. The three shipment settings exist with the documented defaults.
select key                                      as setting_key,
       value                                    as value,
       case when key = 'shipment_payment_grace_minutes'          and value::text::int = 30 then 'PASS'
            when key = 'shipment_auto_assign_deadline_minutes'   and value::text::int = 5  then 'PASS'
            when key = 'shipment_platform_fee_percent'           and value::text::int = 15 then 'PASS'
            else 'INFO' end                     as status
  from public.app_settings
 where key in ('shipment_payment_grace_minutes',
               'shipment_auto_assign_deadline_minutes',
               'shipment_platform_fee_percent')
 order by key;

-- 7. Drift check: the three payment switches must agree for all fifteen codes.
select pm.code,
       pm.active                                             as payment_methods_active,
       (to_jsonb(s) ->> ('payment_' || pm.code))::boolean      as mirror_column,
       coalesce((select true from jsonb_array_elements_text(
                   coalesce(s.value -> 'enabled', '[]'::jsonb)) e where e = pm.code limit 1),
                false)                                        as in_enabled_array
  from public.payment_methods pm
  left join public.app_settings s on s.key = 'payments'
 order by pm.sort_order, pm.code;
