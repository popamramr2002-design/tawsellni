-- =============================================================================
--  verify_0056.sql — read-only proof that migrations 0055 + 0056 unified the
--  payment catalogue across every writer.
--
--  Run in the Supabase SQL Editor. Expected: every `status` column is PASS.
--
--  Nothing here writes: no update, no insert, no `set role`. Run it on
--  production without a transaction.
--
--  `market_orders` is absent on purpose: it has no `payment_method` column
--  (0001) — a طازة order pays through the `requests` row it points at, and that
--  table is covered by `requests_payment_method_check`.
-- =============================================================================

-- 1. The five payment constraints exist (0055: requests, school_subscriptions;
--    0056: grocery_orders, shipments, school_invoices).
with expected(conname) as (
  values ('requests_payment_method_check'),
         ('school_subscriptions_payment_method_check'),
         ('grocery_orders_payment_method_check'),
         ('shipments_payment_method_check'),
         ('school_invoices_payment_method_check')
)
select e.conname                                            as constraint_name,
       (c.oid is not null)                                  as present,
       case when c.oid is not null then 'PASS' else 'FAIL' end as status
  from expected e
  left join pg_constraint c
    on c.conname = e.conname
   and c.connamespace = 'public'::regnamespace
 order by 1;

-- 1b. Summary: five of five.
with expected(conname) as (
  values ('requests_payment_method_check'),
         ('school_subscriptions_payment_method_check'),
         ('grocery_orders_payment_method_check'),
         ('shipments_payment_method_check'),
         ('school_invoices_payment_method_check')
)
select 'payment constraints'                        as check_name,
       count(c.oid)                                 as value,
       5                                            as expected,
       case when count(c.oid) = 5 then 'PASS' else 'FAIL' end as status
  from expected e
  left join pg_constraint c
    on c.conname = e.conname
   and c.connamespace = 'public'::regnamespace
  where true;

-- 1c. No stale `market_orders` constraint survived an earlier draft of 0055.
select 'market_orders.stale_constraint' as check_name,
       count(*)                          as value,
       case when count(*) = 0 then 'PASS' else 'FAIL' end as status
  from pg_constraint
 where connamespace = 'public'::regnamespace
   and conname = 'market_orders_payment_method_check';

-- 2. Every constraint accepts all fifteen catalogue codes — no subset left.
--    One row per (constraint, table); `codes_accepted` must be 15.
with checks(table_name, conname, def) as (
  select conrelid::regclass::text, conname, pg_get_constraintdef(oid)
    from pg_constraint
   where connamespace = 'public'::regnamespace
     and conname in ('requests_payment_method_check',
                     'school_subscriptions_payment_method_check',
                     'grocery_orders_payment_method_check',
                     'shipments_payment_method_check',
                     'school_invoices_payment_method_check')
)
select chk.table_name,
       chk.conname,
       count(*)                                                          as catalogue_codes,
       count(*) filter (where chk.def like '%''' || pm.code || '''%')     as codes_accepted,
       case when count(*) filter (where chk.def like '%''' || pm.code || '''%') = count(*)
            then 'PASS' else 'FAIL' end                                   as status
  from checks chk
  cross join public.payment_methods pm
 group by 1, 2
 order by 1;

-- 2b. The mirror view of the same fact, one row per (constraint, missing code):
--     expected zero rows.
with checks(conname, def) as (
  select conname, pg_get_constraintdef(oid)
    from pg_constraint
   where connamespace = 'public'::regnamespace
     and conname in ('requests_payment_method_check',
                     'school_subscriptions_payment_method_check',
                     'grocery_orders_payment_method_check',
                     'shipments_payment_method_check',
                     'school_invoices_payment_method_check')
)
select chk.conname, pm.code as missing_code
  from checks chk
  cross join public.payment_methods pm
 where chk.def not like '%''' || pm.code || '''%'
 order by 1, 2;

-- 3. No constraint accepts a code the catalogue does not know.
--    (Parses every quoted token out of the constraint definition.)
with checks(table_name, conname, def) as (
  select conrelid::regclass::text, conname, pg_get_constraintdef(oid)
    from pg_constraint
   where connamespace = 'public'::regnamespace
     and conname in ('requests_payment_method_check',
                     'school_subscriptions_payment_method_check',
                     'grocery_orders_payment_method_check',
                     'shipments_payment_method_check',
                     'school_invoices_payment_method_check')
),
tokens as (
  select chk.table_name,
         chk.conname,
         m[1] as code
    from checks chk,
         lateral regexp_matches(chk.def, '''([a-z][a-z0-9_]*)''', 'g') as m
)
select t.table_name,
       t.conname,
       count(*) filter (where pm.code is null) as unknown_codes,
       case when count(*) filter (where pm.code is null) = 0
            then 'PASS' else 'FAIL' end       as status
  from tokens t
  left join public.payment_methods pm on pm.code = t.code
 group by 1, 2
 order by 1;

-- 4. No legacy spelling is left in any table that stores a method.
with rows as (
  select 'requests'             as table_name, payment_method from public.requests
  union all select 'school_subscriptions', payment_method from public.school_subscriptions
  union all select 'grocery_orders',       payment_method from public.grocery_orders
  union all select 'shipments',            payment_method from public.shipments
  union all select 'school_invoices',      payment_method from public.school_invoices
)
select 'legacy payment_method rows' as check_name,
       count(*)                     as value,
       case when count(*) = 0 then 'PASS' else 'FAIL' end as status
  from rows
 where payment_method in ('card', 'credit_card', 'debit_card',
                          'vodafone_cash', 'orange_cash', 'etisalat_cash',
                          'we_pay', 'apple_pay', 'google_pay', 'fawry_pay',
                          'loyalty_points');

-- 5. The normaliser maps every documented legacy spelling.
select v.legacy                       as legacy,
       v.expected                     as expected,
       public.normalize_payment_method(v.legacy) as actual,
       case when public.normalize_payment_method(v.legacy) = v.expected
            then 'PASS' else 'FAIL' end as status
  from (values ('card', 'visa'),
               ('vodafone_cash', 'vodafone'),
               ('orange_cash', 'orange'),
               ('etisalat_cash', 'etisalat'),
               ('we_pay', 'we'),
               ('apple_pay', 'apple'),
               ('google_pay', 'google'),
               ('fawry_pay', 'fawry'),
               ('loyalty_points', 'points'),
               ('cash', 'cash')) v(legacy, expected)
 order by 1;

-- 6. Both payment RPCs read the catalogue instead of a hardcoded quartet.
select p.proname                                                    as function_name,
       (pg_get_functiondef(p.oid) ilike '%from public.payment_methods%'
        or pg_get_functiondef(p.oid) ilike '%payment_method_enabled%') as reads_catalogue,
       (pg_get_functiondef(p.oid) ilike '%normalize_payment_method%')   as normalises_input,
       case when (pg_get_functiondef(p.oid) ilike '%from public.payment_methods%'
                  or pg_get_functiondef(p.oid) ilike '%payment_method_enabled%')
             and pg_get_functiondef(p.oid) ilike '%normalize_payment_method%'
            then 'PASS' else 'FAIL' end                             as status
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
   and p.proname in ('place_grocery_order', 'pay_school_invoice')
 order by 1;

-- 7. The settlement channel stays a three-value enum: unifying the method list
--    must not have touched it.
select 'shipments_payment_channel_check' as check_name,
       pg_get_constraintdef(oid)         as definition,
       case when pg_get_constraintdef(oid) ilike '%''wallet''%'
             and pg_get_constraintdef(oid) ilike '%''cod''%'
             and pg_get_constraintdef(oid) ilike '%''prepaid''%'
             and pg_get_constraintdef(oid) not ilike '%vodafone%'
            then 'PASS' else 'FAIL' end  as status
  from pg_constraint
 where connamespace = 'public'::regnamespace
   and conname = 'shipments_payment_channel_check';
