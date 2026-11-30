-- =============================================================================
--  test_0056_payment_rpc.sql — the RPC half of the payment unification.
--
--  Run ONE block at a time in the Supabase SQL Editor. Every block is a
--  transaction that ends in `rollback`, so the catalogue, the orders and the
--  wallets are exactly as they were. No row is created for real.
--
--  What is proven:
--    A. an enabled catalogue code is accepted by `place_grocery_order`;
--    B. a legacy spelling (`card`, `vodafone_cash`) is normalised and accepted;
--    C. a code the admin disabled is rejected with `invalid_payment_method`;
--    D. a code that is not in the catalogue at all is rejected the same way;
--    E. `pay_school_invoice` rejects a disabled method before touching the row.
--
--  Preconditions: migrations 0055 + 0056 applied, the 0028 catalogue seeded
--  (15 rows) and at least one active `grocery_products` row. The rider account is
--  the oldest row in `public.users`; set it explicitly if your seed differs.
-- =============================================================================

-- ── A. Enabled canonical code is accepted ────────────────────────────────────
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', (select id::text from public.users order by created_at limit 1),
    'role', 'authenticated'
  )::text,
  true
);
set local role authenticated;

select public.place_grocery_order(
  (select jsonb_build_array(jsonb_build_object('product_id', id, 'qty', 1))
     from public.grocery_products
    where active
    order by price
    limit 1),
  '{"details": "شارع 9، المعادي"}'::jsonb,
  'vodafone'
) as result_should_have_order_id;
rollback;

-- ── B. Legacy spelling is normalised and accepted ────────────────────────────
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', (select id::text from public.users order by created_at limit 1),
    'role', 'authenticated'
  )::text,
  true
);
set local role authenticated;

-- `card` → `visa`; store the row so the assertion can read it.
select public.place_grocery_order(
  (select jsonb_build_array(jsonb_build_object('product_id', id, 'qty', 1))
     from public.grocery_products
    where active
    order by price
    limit 1),
  '{"details": "شارع 9، المعادي"}'::jsonb,
  'card'
) as result_should_have_order_id;

reset role;
select payment_method as stored_as_visa, status
  from public.grocery_orders
 order by created_at desc
 limit 1;
rollback;

-- ── C. A disabled method is refused ──────────────────────────────────────────
begin;
reset role;
update public.payment_methods set active = false where code = 'vodafone';

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', (select id::text from public.users order by created_at limit 1),
    'role', 'authenticated'
  )::text,
  true
);
set local role authenticated;

select public.place_grocery_order(
  (select jsonb_build_array(jsonb_build_object('product_id', id, 'qty', 1))
     from public.grocery_products
    where active
    order by price
    limit 1),
  '{"details": "شارع 9، المعادي"}'::jsonb,
  'vodafone'
) as result_should_be_error_invalid_payment_method;
rollback;

-- ── D. An unknown code is refused ────────────────────────────────────────────
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', (select id::text from public.users order by created_at limit 1),
    'role', 'authenticated'
  )::text,
  true
);
set local role authenticated;

select public.place_grocery_order(
  (select jsonb_build_array(jsonb_build_object('product_id', id, 'qty', 1))
     from public.grocery_products
    where active
    order by price
    limit 1),
  '{"details": "شارع 9، المعادي"}'::jsonb,
  'bitcoin'
) as result_should_be_error_invalid_payment_method;
rollback;

-- ── E. pay_school_invoice refuses a disabled method before the row lookup ────
begin;
reset role;
update public.payment_methods set active = false where code = 'fawry';

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', (select id::text from public.users order by created_at limit 1),
    'role', 'authenticated'
  )::text,
  true
);
set local role authenticated;

-- Expected: ERROR 'invalid_payment_method' (not `invoice_not_payable`), even
-- though the invoice id does not exist — the guard runs first on purpose.
select public.pay_school_invoice(gen_random_uuid(), 'fawry');
rollback;

-- ── E2. …and an enabled method reaches the owner check ──────────────────────
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', (select id::text from public.users order by created_at limit 1),
    'role', 'authenticated'
  )::text,
  true
);
set local role authenticated;

-- Expected: ERROR 'invoice_not_payable' — proof the method guard passed.
select public.pay_school_invoice(gen_random_uuid(), 'cash');
rollback;

-- ── Clean up if a block was interrupted before its rollback ─────────────────
-- `select code, active from public.payment_methods order by sort_order;`
-- All fifteen must read `true` again. If not:
--   update public.payment_methods set active = true
--    where code in ('vodafone', 'fawry');
