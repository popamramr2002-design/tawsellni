-- =============================================================================
-- PAYMENT_E2E_MATRIX.sql — 15 payment methods × 4 services, on a live database.
--
-- How to run (needs SQL access: SQL Editor, Management API /database/query, or psql):
--     psql "$DATABASE_URL" -f supabase/PAYMENT_E2E_MATRIX.sql
--
-- Everything runs inside ONE transaction that ends in ROLLBACK, so the database
-- keeps no rows from this file: the requests, shipments, grocery orders, invoices
-- and payments it creates disappear when the last line runs.
--
-- Prerequisites (present on the alpha project):
--   * supabase/SEED_TEST_USERS.sql  → the four accounts below
--   * 0004_seed.sql                 → service_types 'inside_city', levels, cities
--   * 0035_grocery_tables.sql       → at least one active grocery product
--   * 0027_school_extension.sql     → the parent's students + their school
--   * 0055 + 0056                   → the fifteen-code constraints and helpers
--
-- Why `set_config('request.jwt.claims', …)` instead of auth.uid():
--   auth.uid() reads that GUC. Setting it makes the SECURITY DEFINER RPCs and the
--   RLS policies behave exactly as they do for the signed-in app user, with no
--   real JWT needed. `true` = transaction-local, so the next statement can switch
--   identity and nothing leaks past the ROLLBACK.
--
-- What is asserted per cell:
--   ride      INSERT requests(payment_method)                    → accepts the code
--   shipment  INSERT shipments(payment_method)                    → accepts the code
--   grocery   place_grocery_order(..., p_payment_method)          → returns order_id
--   school    admin INSERT invoice + parent pay_school_invoice()  → invoice paid
-- A cell is a FAIL only when the statement raises; the notices carry the SQLSTATE.
-- =============================================================================

begin;

-- -----------------------------------------------------------------------------
-- 1) the matrix
-- -----------------------------------------------------------------------------
do $$
declare
  v_methods constant text[] := array[
    'cash', 'wallet', 'visa', 'mastercard', 'meeza',
    'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
    'apple', 'google', 'valu', 'points'
  ];
  v_m       text;
  v_rider   constant uuid := '95f920d7-e480-0873-46c5-64920fe5a4cb';
  v_parent  constant uuid := 'ca808d49-ada1-7583-af72-5535ea9cc6fa';
  v_admin   constant uuid := '0bb28d5f-04e0-f378-f7e2-9ca81483af4e';
  v_service uuid;
  v_product uuid;
  v_student uuid;
  v_school  uuid;
  v_id      uuid;
  v_res     jsonb;
  v_pass    int := 0;
  v_fail    int := 0;
  v_failures text[] := array[]::text[];
begin
  select id into v_service from public.service_types where code = 'inside_city' limit 1;
  select id into v_product from public.grocery_products where active order by id limit 1;
  select s.id, s.school_id into v_student, v_school
    from public.students s
   where s.guardian_id = v_parent
   order by s.created_at
   limit 1;

  if v_service is null or v_product is null or v_student is null then
    raise exception
      'seed missing: need service_types(inside_city), an active grocery_products row and a student for the parent';
  end if;

  foreach v_m in array v_methods loop

    -- ---- ride -------------------------------------------------------------
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_rider, 'role', 'authenticated')::text, true);
    begin
      insert into public.requests (
        rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address,
        drop_lat, drop_lng, drop_address, distance_km, duration_min,
        suggested_price, rider_price, payment_method
      ) values (
        v_rider, v_service, 29.96, 31.03, 'matrix pickup',
        29.97, 31.04, 'matrix drop', 3, 8, 45, 45, v_m
      ) returning id into v_id;
      v_pass := v_pass + 1;
    exception when others then
      v_fail := v_fail + 1;
      v_failures := v_failures || format('ride×%s (%s %s)', v_m, sqlstate, sqlerrm);
    end;

    -- ---- shipment ---------------------------------------------------------
    begin
      insert into public.shipments (
        rider_id, pickup_lat, pickup_lng, pickup_address,
        drop_lat, drop_lng, drop_address, distance_km, price,
        payment_method, payment_channel
      ) values (
        v_rider, 30.04, 31.23, 'matrix pickup',
        29.96, 31.26, 'matrix drop', 10, 100, v_m, 'wallet'
      ) returning id into v_id;
      v_pass := v_pass + 1;
    exception when others then
      v_fail := v_fail + 1;
      v_failures := v_failures || format('shipment×%s (%s %s)', v_m, sqlstate, sqlerrm);
    end;

    -- ---- grocery (server re-prices and checks payment_methods.active) ------
    begin
      v_res := public.place_grocery_order(
        jsonb_build_array(jsonb_build_object('product_id', v_product, 'qty', 1)),
        jsonb_build_object('address', 'matrix', 'lat', 29.96, 'lng', 31.03),
        v_m,
        'now',
        null,
        format('matrix-%s-%s', v_m, clock_timestamp()),
        null,
        null
      );
      if v_res ? 'order_id' then
        v_pass := v_pass + 1;
      else
        v_fail := v_fail + 1;
        v_failures := v_failures || format('grocery×%s (%s)', v_m, v_res::text);
      end if;
    exception when others then
      v_fail := v_fail + 1;
      v_failures := v_failures || format('grocery×%s (%s %s)', v_m, sqlstate, sqlerrm);
    end;

    -- ---- school invoice: admin issues, parent pays ------------------------
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
    begin
      insert into public.school_invoices (
        student_id, guardian_id, school_id, period,
        amount, discount, total, status, payment_method
      ) values (
        v_student, v_parent, v_school, 'monthly', 100, 0, 100, 'pending', v_m
      ) returning id into v_id;

      perform set_config('request.jwt.claims',
        json_build_object('sub', v_parent, 'role', 'authenticated')::text, true);
      perform public.pay_school_invoice(v_id, v_m);
      v_pass := v_pass + 1;
    exception when others then
      v_fail := v_fail + 1;
      v_failures := v_failures || format('school×%s (%s %s)', v_m, sqlstate, sqlerrm);
    end;

  end loop;

  raise notice '=============================================================';
  raise notice 'MATRIX: % passed, % failed  (4 services × 15 methods = 60)', v_pass, v_fail;
  if v_fail > 0 then
    raise notice 'FAILURES: %', array_to_string(v_failures, ' | ');
  end if;
  raise notice '=============================================================';
end $$;

-- -----------------------------------------------------------------------------
-- 2) edge case — every method switched off must be refused by both RPCs
-- -----------------------------------------------------------------------------
do $$
declare
  v_rider   constant uuid := '95f920d7-e480-0873-46c5-64920fe5a4cb';
  v_parent  constant uuid := 'ca808d49-ada1-7583-af72-5535ea9cc6fa';
  v_admin   constant uuid := '0bb28d5f-04e0-f378-f7e2-9ca81483af4e';
  v_product uuid;
  v_student uuid;
  v_school  uuid;
  v_invoice uuid;
  v_res     jsonb;
  v_raised  boolean := false;
begin
  select id into v_product from public.grocery_products where active order by id limit 1;

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  update public.payment_methods set active = false where active;

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_rider, 'role', 'authenticated')::text, true);
  v_res := public.place_grocery_order(
    jsonb_build_array(jsonb_build_object('product_id', v_product, 'qty', 1)),
    jsonb_build_object('address', 'edge', 'lat', 30, 'lng', 31),
    'cash');
  raise notice 'zero methods → grocery returns %  (expected {"error":"invalid_payment_method"})', v_res;

  select s.id, s.school_id into v_student, v_school
    from public.students s where s.guardian_id = v_parent order by s.created_at limit 1;
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  insert into public.school_invoices (student_id, guardian_id, school_id, period, amount, total, status, payment_method)
  values (v_student, v_parent, v_school, 'monthly', 100, 100, 'pending', 'cash')
  returning id into v_invoice;

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_parent, 'role', 'authenticated')::text, true);
  begin
    perform public.pay_school_invoice(v_invoice, 'cash');
  exception when others then
    v_raised := sqlerrm = 'invalid_payment_method';
  end;
  raise notice 'zero methods → pay_school_invoice raised invalid_payment_method: %  (expected t)', v_raised;
end $$;

-- -----------------------------------------------------------------------------
-- 3) backward compatibility — the legacy spellings the old builds wrote
-- -----------------------------------------------------------------------------
do $$
begin
  raise notice 'normalize: card→%  vodafone_cash→%  etisalat_cash→%  loyalty_points→%  card_pay→%',
    public.normalize_payment_method('card'),
    public.normalize_payment_method('vodafone_cash'),
    public.normalize_payment_method('etisalat_cash'),
    public.normalize_payment_method('loyalty_points'),
    public.normalize_payment_method('  VISA  ');
  raise notice 'enabled: cash=% visa=% points=%  unknown=%',
    public.payment_method_enabled('cash'),
    public.payment_method_enabled('visa'),
    public.payment_method_enabled('points'),
    public.payment_method_enabled('bitcoin');
end $$;

-- Nothing above is kept: the matrix, the disabled flags and the invoices vanish.
rollback;
