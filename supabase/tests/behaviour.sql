-- ═══════════════════════════════════════════════════════════════════════════
-- supabase/tests/behaviour.sql — does the rebuilt database still behave?
-- ═══════════════════════════════════════════════════════════════════════════
-- The replay proves the schema can be built. It cannot prove the schema still
-- does what it did, and every failure that cost a night of production this week
-- was of that second kind: a function that exists, compiles, and either writes
-- the wrong amount or refuses the wrong thing.
--
-- Seven assertions, chosen because each one is a bug that was live:
--
--   1. A wallet debit lands the exact amount. The ledger, the wallet row and
--      the ride's own price must agree, to the pound.
--   2. Submitting the same completion twice debits once. The client retries on
--      a timeout; a retry that charges twice is money taken from a rider.
--   3. An insufficient balance is refused with no row written. The refusal has
--      to happen before the write, not after it.
--   4. A delivery is priced by the region it lands in, and by distance and time
--      when it lands outside every region. Charging the first region in the
--      list charged the whole country one fee, and the owner's rule is a fixed
--      fee inside a region and a measured one outside.
--
-- The whole file runs inside one transaction and rolls back: it must be safe to
-- run against any database, including production, without leaving a trace.
-- Any failed assertion raises, psql exits non-zero, and the job goes red.
-- ═══════════════════════════════════════════════════════════════════════════

\set ON_ERROR_STOP on

begin;

do $behaviour$
declare
  v_rider   uuid := '00000000-0000-4000-8000-0000000000a1';
  v_captain uuid := '00000000-0000-4000-8000-0000000000b2';
  v_service uuid;
  v_request uuid;
  v_trip    uuid;
  v_fare    numeric;
  v_opening numeric;
  v_rate    numeric;
  v_commission numeric;
  v_rider_after numeric;
  v_captain_after numeric;
  v_commissions int;
  v_ledger int;
  v_refused boolean := false;
begin
  select id into v_service from public.service_types order by code limit 1;
  if v_service is null then
    raise exception 'BEHAVIOUR SETUP: service_types is empty, so no ride can be built';
  end if;

  insert into auth.users (id, phone) values
    (v_rider,   '+2010000000a1'),
    (v_captain, '+2010000000b2')
  on conflict (id) do nothing;

  insert into public.users (id, role, phone, name) values
    (v_rider,   'rider',   '+2010000000a1', 'behaviour rider'),
    (v_captain, 'captain', '+2010000000b2', 'behaviour captain')
  on conflict (id) do update set role = excluded.role;

  insert into public.wallets (user_id, balance) values (v_rider, 100.00)
  on conflict (user_id) do update set balance = 100.00;
  insert into public.wallets (user_id, balance) values (v_captain, 0.00)
  on conflict (user_id) do update set balance = 0.00;

  -- A captain with no captain_profiles row has no level, and captain_level_discount
  -- returns no row at all for her, which makes the subtraction NULL and
  -- greatest(0, NULL) zero: the commission would silently be 0%. The row is part
  -- of the fixture because a real captain has one, and the assertion below
  -- refuses a zero rate so the test cannot pass on a broken commission rule.
  insert into public.captain_profiles (user_id, docs_verified) values (v_captain, true)
  on conflict (user_id) do update set docs_verified = true;

  -- ── assertion 3 first: the refusal must not leave a row behind ──────────
  -- A wallet ride priced above the balance is refused when it is created, not
  -- when it is completed. Before 20270190 the row landed and the refusal came
  -- after the captain had driven.
  insert into public.wallets (user_id, balance) values (v_rider, 5.00)
  on conflict (user_id) do update set balance = 5.00;
  v_fare := 30.00;

  begin
    insert into public.requests
      (rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address,
       payment_method, rider_price)
    values
      (v_rider, v_service, 30.00, 31.00, 'behaviour pickup', 'wallet', v_fare);
  exception
    when others then
      if sqlerrm like 'insufficient_balance%' then
        v_refused := true;
      else
        raise;
      end if;
  end;

  if not v_refused then
    raise exception 'ASSERTION 3 FAILED: a wallet ride above the balance was accepted';
  end if;

  select count(*) into v_ledger
    from public.requests
   where rider_id = v_rider and pickup_address = 'behaviour pickup';
  if v_ledger <> 0 then
    raise exception 'ASSERTION 3 FAILED: the refused ride still wrote % request row(s)', v_ledger;
  end if;
  raise notice 'ASSERTION 3 PASS: an unaffordable wallet ride is refused and writes no row';

  -- ── assertions 1 and 2: a real ride, completed, then completed again ─────
  -- The price is not chosen here: `trg_requests_price` computes it from the
  -- service and the distance on insert and on update, so the row carries
  -- whatever the pricing engine says. The assertions read that number back and
  -- hold the ledger to it, which is the stronger test: the debit must match the
  -- price the row actually has, not a number the test liked.
  insert into public.requests
    (rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address,
     payment_method, status)
  values
    (v_rider, v_service, 30.00, 31.00, 'behaviour ride', 'wallet', 'accepted')
  returning id into v_request;

  select rider_price into v_fare from public.requests where id = v_request;
  if v_fare is null or v_fare <= 0 then
    raise exception 'BEHAVIOUR SETUP: the request carries no price (%), so a debit cannot be checked', v_fare;
  end if;

  v_opening := v_fare + 70.00;
  update public.wallets set balance = v_opening where user_id = v_rider;

  insert into public.trips
    (request_id, captain_id, status, started_at, completed_at, final_price)
  values
    (v_request, v_captain, 'completed', now(), now(), v_fare)
  returning id into v_trip;

  perform set_config('request.jwt.claim.sub', v_captain::text, true);
  perform public.complete_trip(v_trip);

  select balance into v_rider_after from public.wallets where user_id = v_rider;
  if v_rider_after <> v_opening - v_fare then
    raise exception 'ASSERTION 1 FAILED: the rider was left with %, expected % (opening % less the fare %)',
      v_rider_after, v_opening - v_fare, v_opening, v_fare;
  end if;

  v_rate := public.commission_rate_for(v_captain);
  if v_rate is null or v_rate <= 0 then
    raise exception 'ASSERTION 1 FAILED: the commission rate for a captain with no override and no level discount is %, expected the company rate', v_rate;
  end if;
  v_commission := round(v_fare * v_rate / 100.0, 2);
  select balance into v_captain_after from public.wallets where user_id = v_captain;
  if v_captain_after <> v_fare - v_commission then
    raise exception 'ASSERTION 1 FAILED: the captain was left with %, expected % (fare % less commission %)',
      v_captain_after, v_fare - v_commission, v_fare, v_commission;
  end if;

  select count(*) into v_ledger from public.transactions
   where trip_id = v_trip and affects_balance;
  if v_ledger <> 3 then
    raise exception 'ASSERTION 1 FAILED: the ride wrote % balance-moving ledger rows, expected 3 (commission, rider adjustment, captain payout)', v_ledger;
  end if;
  raise notice 'ASSERTION 1 PASS: a wallet ride of % debits the rider and pays the captain % less % commission', v_fare, v_fare, v_commission;

  perform public.complete_trip(v_trip);

  select count(*) into v_commissions from public.transactions
   where trip_id = v_trip and type = 'commission';
  if v_commissions <> 1 then
    raise exception 'ASSERTION 2 FAILED: completing the same ride twice wrote % commission rows, expected 1', v_commissions;
  end if;

  select balance into v_rider_after from public.wallets where user_id = v_rider;
  if v_rider_after <> v_opening - v_fare then
    raise exception 'ASSERTION 2 FAILED: the retry debited again - the rider is at %, expected %',
      v_rider_after, v_opening - v_fare;
  end if;
  raise notice 'ASSERTION 2 PASS: completing the same ride twice debits once';
end
$behaviour$;

-- ASSERTION 4: a delivery pays the fee of the region it lands in, and outside
-- every region a fee that grows with the distance and the time. The two rows
-- are written here and rolled back, so the assertion does not depend on what
-- the panel happens to hold.
do $delivery$
declare
  v_fee  numeric;
  v_zone text;
  v_by   text;
  v_km   numeric;
  v_min  int;
  v_rates jsonb;
  v_expect numeric;
begin
  insert into public.app_settings (key, value, value_type, category, is_public)
  values ('market_zones',
    '{"zones":[{"name":"zone-a","lat":30.0000,"lng":31.0000,"radius_km":2,"delivery_fee":25,"active":true}]}'::jsonb,
    'json', 'general', false)
  on conflict (key) do update set value = excluded.value;

  insert into public.app_settings (key, value, value_type, category, is_public)
  values ('delivery_pricing',
    '{"base":10,"per_km":5,"per_minute":0.5,"avg_kmh":22}'::jsonb,
    'json', 'pricing', true)
  on conflict (key) do update set value = excluded.value;

  select (q ->> 'fee')::numeric, q ->> 'zone', q ->> 'priced_by',
         nullif(q ->> 'distance_km', '')::numeric, nullif(q ->> 'minutes', '')::int
    into v_fee, v_zone, v_by, v_km, v_min
    from public.delivery_quote(30.0000, 31.0000) q;
  if v_by <> 'zone' or v_fee <> 25 or v_zone <> 'zone-a' then
    raise exception 'ASSERTION 4 FAILED: inside a region the fee is that region''s 25, got % from %, priced by %',
      v_fee, coalesce(v_zone, 'nothing'), v_by;
  end if;

  -- ~10 km north of the only region, so nothing covers it.
  select (q ->> 'fee')::numeric, q ->> 'zone', q ->> 'priced_by',
         nullif(q ->> 'distance_km', '')::numeric, nullif(q ->> 'minutes', '')::int
    into v_fee, v_zone, v_by, v_km, v_min
    from public.delivery_quote(30.0900, 31.0000) q;
  if v_by <> 'distance' or v_zone is not null then
    raise exception 'ASSERTION 4 FAILED: outside every region the fee must be measured, got priced_by % in %',
      v_by, coalesce(v_zone, 'nothing');
  end if;
  v_rates := public.delivery_rates();
  v_expect := round((v_rates ->> 'base')::numeric
                    + (v_rates ->> 'per_km')::numeric * v_km
                    + (v_rates ->> 'per_minute')::numeric * v_min, 2);
  if v_fee <> v_expect then
    raise exception 'ASSERTION 4 FAILED: % does not follow from the stored % km and % minutes, which price at %',
      v_fee, v_km, v_min, v_expect;
  end if;
  raise notice 'ASSERTION 4 PASS: a region charges its own fee, and outside every region % km and % minutes price at %',
    v_km, v_min, v_fee;
end
$delivery$;
-- ASSERTION 5: the cash gate is wired to the accept path, reads the order's
-- frozen due, and lets through a captain who is near the cap but under it.
-- The numbers are the owner's: cap 2000, settle-now half of it, settle hour 22.
do $cashgate$
declare
  v_captain uuid := '00000000-0000-4000-8000-0000000000c1';
  v_cook    uuid := '00000000-0000-4000-8000-0000000000c3';
  v_kitchen uuid := '00000000-0000-4000-8000-0000000000c2';
  v_service uuid;
  v_req     uuid;
  v_gate    jsonb;
  v_detail  text;
begin
  insert into public.app_settings (key, value, value_type, category, is_public)
  values ('captain_cash_in_hand_cap', '2000'::jsonb, 'number', 'pricing', false)
  on conflict (key) do update set value = excluded.value;
  -- The settle hour is pinned ahead of the database's own clock, not to 22.
  -- `captain_can_take_cash_order` refuses any captain holding cash once
  -- `extract(hour from now()) >= settle_hour`, so with 22 this assertion passed
  -- before 22:00 UTC and failed after it: on 25 Dec at 22:18 UTC step 4 was
  -- refused with past_daily_deadline and the whole file went red on a rule that
  -- was working exactly as written. An assertion about the cap must not depend
  -- on what time it is run.
  insert into public.app_settings (key, value, value_type, category, is_public)
  values ('captain_cash_settle_hour',
          to_jsonb(extract(hour from now())::int + 1), 'number', 'pricing', false)
  on conflict (key) do update set value = excluded.value;

  insert into auth.users (id, phone) values (v_captain, '+2010000000c1'), (v_cook, '+2010000000c3')
    on conflict (id) do nothing;
  insert into public.users (id, role, phone, name) values
    (v_captain, 'captain', '+2010000000c1', 'cash gate captain'),
    (v_cook, 'cook', '+2010000000c3', 'cash gate cook')
    on conflict (id) do update set role = excluded.role;

  -- service_fee is not null with no default once 20270216 removes it: a kitchen
  -- created without one would ship a fee nobody chose, which is the whole point
  -- of that migration. The test supplies it explicitly.
  insert into public.kitchens (id, name, cook_name, phone, area, city, status, service_fee)
  values (v_kitchen, 'cash gate kitchen', 'cook', '+2010000000c3', 'فيصل', 'الجيزة', 'active', 3)
  on conflict (id) do update set service_fee = 3;

  select id into v_service from public.service_types order by id limit 1;

  -- 1. The rule itself: holding 1900 against a 150 due is over the settle-now
  --    line of 1000, and it says so before it looks at the due at all.
  insert into public.wallets (user_id, balance, cash_in_hand)
  values (v_captain, 0, 1900)
  on conflict (user_id) do update set cash_in_hand = 1900;

  v_gate := public.captain_can_take_cash_order(v_captain, 150);
  if coalesce((v_gate ->> 'ok')::boolean, true) is not false
     or v_gate ->> 'reason' is distinct from 'settle_first' then
    raise exception 'ASSERTION 5 FAILED: holding 1900 against a due of 150 must be settle_first, got %', v_gate;
  end if;

  -- 2. The guard is on the accept path at all. It lives in a before-insert
  --    trigger on trips, not in accept_offer, so the only way to prove it is to
  --    take a trip the way the accept does and require the refusal.
  insert into public.requests
    (rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address,
     payment_method, status)
  values
    (v_cook, v_service, 30.00, 31.00, 'cash gate', 'cash', 'accepted')
  returning id into v_req;

  -- `20270216` added a check: the paid part and the due add back to the total,
  -- so a row written here has to carry both halves.
  insert into public.kitchen_orders
    (user_id, kitchen_id, request_id, total, paid_amount, due_amount, status)
  values
    (v_cook, v_kitchen, v_req, 300.00, 150.00, 150.00, 'on_the_way');

  begin
    insert into public.trips (request_id, captain_id) values (v_req, v_captain);
    raise exception 'ASSERTION 5 FAILED: a trip was created for a captain the cash gate refused';
  exception
    when others then
      if sqlerrm not like 'CASH_GATE_REFUSED%' then raise; end if;
      get stacked diagnostics v_detail = pg_exception_detail;
      if v_detail not like '%settle_first%' then
        raise exception 'ASSERTION 5 FAILED: the refusal did not carry settle_first, detail was %', v_detail;
      end if;
  end;

  -- 3. The trigger reads the order's frozen due_amount, never a recomputed one.
  --    This order's total is 300 and its frozen due is 2500 — impossible in
  --    practice, and exactly why it is the right probe: a guard that recomputed
  --    the due from the total would allow it, and the cap would leak silently.
  update public.wallets set cash_in_hand = 0 where user_id = v_captain;

  insert into public.requests
    (rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address,
     payment_method, status)
  values
    (v_cook, v_service, 30.00, 31.00, 'cash gate frozen due', 'cash', 'accepted')
  returning id into v_req;

  -- The frozen due is what the guard reads, and it is larger than the cap. The
  -- total carries it because the split has to add up.
  insert into public.kitchen_orders
    (user_id, kitchen_id, request_id, total, paid_amount, due_amount, status)
  values
    (v_cook, v_kitchen, v_req, 2500.00, 0.00, 2500.00, 'on_the_way');

  begin
    insert into public.trips (request_id, captain_id) values (v_req, v_captain);
    raise exception 'ASSERTION 5 FAILED: a frozen due of 2500 over a 2000 cap was accepted - the guard is recomputing the due';
  exception
    when others then
      if sqlerrm not like 'CASH_GATE_REFUSED%' then raise; end if;
      get stacked diagnostics v_detail = pg_exception_detail;
      if v_detail not like '%over_cap%' then
        raise exception 'ASSERTION 5 FAILED: the frozen due of 2500 should be over_cap, detail was %', v_detail;
      end if;
  end;

  -- 4. Near the cap is not over it. Holding 900 with a due of 1000 projects to
  --    1900 against a 2000 cap, so he is allowed - the guard must not be
  --    satisfied by refusing everyone who is close.
  update public.wallets set cash_in_hand = 900 where user_id = v_captain;

  insert into public.requests
    (rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address,
     payment_method, status)
  values
    (v_cook, v_service, 30.00, 31.00, 'cash gate near cap', 'cash', 'accepted')
  returning id into v_req;

  insert into public.kitchen_orders
    (user_id, kitchen_id, request_id, total, paid_amount, due_amount, status)
  values
    (v_cook, v_kitchen, v_req, 2000.00, 1000.00, 1000.00, 'on_the_way');

  insert into public.trips (request_id, captain_id) values (v_req, v_captain);

  raise notice 'ASSERTION 5 PASS: the cash gate refuses on the accept path, reads the frozen due, and allows a captain at 1900 of a 2000 cap';
end
$cashgate$;

-- ASSERTION 6: a kitchen order still prices its delivery through
-- `delivery_quote`. The kitchen's own flat `kitchens.delivery_fee` was one
-- number for the whole country, and a later `create or replace` of this
-- function that quietly went back to it would compile, succeed, and misprice
-- every order. So this compares the order's fee with the quote itself rather
-- than with a number written here.
do $kitchenfee$
declare
  v_before numeric;
  v_after numeric;
  v_cancel jsonb;
  v_cancel_out jsonb;
  v_customer uuid := '00000000-0000-4000-8000-0000000000d1';
  v_kitchen  uuid := '00000000-0000-4000-8000-0000000000d2';
  v_dish     uuid := '00000000-0000-4000-8000-0000000000d3';
  v_items    jsonb;
  v_in       jsonb;
  v_out      jsonb;
  v_quote    jsonb;
  v_row      public.kitchen_orders%rowtype;
begin
  insert into public.app_settings (key, value, value_type, category, is_public)
  values ('market_zones',
    '{"zones":[{"name":"zone-a","lat":30.0000,"lng":31.0000,"radius_km":5,"delivery_fee":25,"active":true}]}'::jsonb,
    'json', 'general', false)
  on conflict (key) do update set value = excluded.value;
  insert into public.app_settings (key, value, value_type, category, is_public)
  values ('delivery_pricing',
    '{"base":10,"per_km":5,"per_minute":0.5,"avg_kmh":22}'::jsonb,
    'json', 'pricing', true)
  on conflict (key) do update set value = excluded.value;

  insert into auth.users (id, phone) values (v_customer, '+2010000000d1')
    on conflict (id) do nothing;
  insert into public.users (id, role, phone, name)
  values (v_customer, 'rider', '+2010000000d1', 'kitchen fee customer')
  on conflict (id) do update set role = excluded.role;

  insert into public.kitchens (id, name, cook_name, phone, area, city, status, is_open, min_order, commission_pct, service_fee)
  values (v_kitchen, 'fee kitchen', 'cook', '+2010000000d9', 'فيصل', 'الجيزة', 'active', true, 0, 0, 3)
  on conflict (id) do update set is_open = true, min_order = 0, commission_pct = 0, service_fee = 3;

  insert into public.kitchen_pickup (kitchen_id, street_address, lat, lng)
  values (v_kitchen, 'her door', 30.0000, 31.0000)
  on conflict (kitchen_id) do update set lat = 30.0000, lng = 31.0000;

  -- `20270223` took the default off the unit: a published dish has to say how it
  -- is sold, so the fixture says it.
  insert into public.kitchen_dishes (id, kitchen_id, name, unit, section, price, available)
  values (v_dish, v_kitchen, 'dish', 'طبق', 'أكل بيتي جاهز', 100.00, true)
  on conflict (id) do update set unit = 'طبق', section = 'أكل بيتي جاهز', price = 100.00, available = true;

  v_items := jsonb_build_array(jsonb_build_object('dish_id', v_dish, 'qty', 1));

  perform set_config('request.jwt.claim.sub', v_customer::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_customer)::text, true);

  -- Inside the region: the region's fixed fee, and the region's name stored.
  v_in := public.place_kitchen_order(
    v_kitchen, v_items,
    jsonb_build_object('id','a1','label','home','details','inside','lat',30.0100,'lng',31.0100),
    'cash', null, null, 'assert6-in-' || gen_random_uuid()::text, null, null, 100);
  if not (v_in ? 'order_id') then
    raise exception 'ASSERTION 6 FAILED: the inside-region kitchen order was refused: %', v_in;
  end if;
  select * into v_row from public.kitchen_orders where id = (v_in ->> 'order_id')::uuid;
  if v_row.delivery_fee <> 25 or v_row.delivery_zone is distinct from 'zone-a' then
    raise exception 'ASSERTION 6 FAILED: inside a 25 region the order charged % in region %',
      v_row.delivery_fee, coalesce(v_row.delivery_zone, 'nothing');
  end if;

  -- Outside every region: the measured fee, the same number `delivery_quote`
  -- gives for that point measured from her own pin.
  v_out := public.place_kitchen_order(
    v_kitchen, v_items,
    jsonb_build_object('id','a2','label','home','details','outside','lat',30.2000,'lng',31.0000),
    'cash', null, null, 'assert6-out-' || gen_random_uuid()::text, null, null, 100);
  if not (v_out ? 'order_id') then
    raise exception 'ASSERTION 6 FAILED: the outside-region kitchen order was refused: %', v_out;
  end if;
  v_quote := public.delivery_quote(30.2000, 31.0000, 30.0000, 31.0000);
  select * into v_row from public.kitchen_orders where id = (v_out ->> 'order_id')::uuid;
  if v_row.delivery_fee <> (v_quote ->> 'fee')::numeric then
    raise exception 'ASSERTION 6 FAILED: outside every region the order charged %, but delivery_quote says % - the function is not pricing through the quote',
      v_row.delivery_fee, v_quote ->> 'fee';
  end if;
  if v_row.delivery_zone is not null or v_row.delivery_distance_km is null then
    raise exception 'ASSERTION 6 FAILED: a measured fee must store its distance and no region, got region % and distance %',
      coalesce(v_row.delivery_zone, 'nothing'), coalesce(v_row.delivery_distance_km::text, 'nothing');
  end if;

  -- The deposit (20270230): what is paid now is the panel's number, deducted
  -- from the total, and the two parts add back to it exactly. Also its two
  -- clamps: never above the ceiling, and never more than the order itself.
  if v_row.paid_amount is distinct from public.kitchen_deposit_for(v_row.total) then
    raise exception 'ASSERTION 6 FAILED: paid now is %, but kitchen_deposit_for(%) says %',
      v_row.paid_amount, v_row.total, public.kitchen_deposit_for(v_row.total);
  end if;
  if v_row.paid_amount + v_row.due_amount <> v_row.total then
    raise exception 'ASSERTION 6 FAILED: the deposit % and the remainder % do not add back to the total %',
      v_row.paid_amount, v_row.due_amount, v_row.total;
  end if;
  if public.kitchen_deposit_for(1000) <> 200 or public.kitchen_deposit_for(50) <> 20
     or public.kitchen_deposit_for(1) <> 1 then
    raise exception 'ASSERTION 6 FAILED: the deposit is not clamped as the panel says: % of 1000, % of 50, % of 1',
      public.kitchen_deposit_for(1000), public.kitchen_deposit_for(50), public.kitchen_deposit_for(1);
  end if;

  -- ASSERTION 10 (20270239): a refund cannot exceed what was collected. On a cash
  -- order the deposit is a number on the order and no money ever moved, so
  -- cancelling must refund zero and leave the customer's wallet alone.
  v_before := coalesce((select balance from public.wallets where user_id = v_customer), 0);

  v_cancel := public.place_kitchen_order(
    v_kitchen, v_items,
    jsonb_build_object('id','a3','label','home','details','cancel me','lat',30.0100,'lng',31.0100),
    'cash', null, null, 'assert10-' || gen_random_uuid()::text, null, null, 100);
  if not (v_cancel ? 'order_id') then
    raise exception 'ASSERTION 10 FAILED: the cash order for the refund check was refused: %', v_cancel;
  end if;

  v_cancel_out := public.kitchen_cancel_order((v_cancel ->> 'order_id')::uuid, 'assertion 10');

  if coalesce((v_cancel_out ->> 'refunded_to_customer')::numeric, -1) <> 0 then
    raise exception 'ASSERTION 10 FAILED: a cash order that collected nothing refunded %',
      v_cancel_out ->> 'refunded_to_customer';
  end if;

  v_after := coalesce((select balance from public.wallets where user_id = v_customer), 0);
  if v_after <> v_before then
    raise exception 'ASSERTION 10 FAILED: the customer wallet moved from % to % on a refund of nothing', v_before, v_after;
  end if;

  raise notice 'ASSERTION 10 PASS: a cash order refunds nothing, and the wallet does not move';

  -- ASSERTION 9 (20270235): the money split adds up, and the kitchen is paid
  -- the goods less her commission — never the total, which would hand her the
  -- delivery fee and the service fee as well. The settle trigger fires on the
  -- move to `on_the_way`, so that move is made here and her wallet read before
  -- and after.
  insert into public.kitchen_members (kitchen_id, user_id, role)
  values (v_kitchen, v_customer, 'owner')
  on conflict do nothing;

  select coalesce((select balance from public.wallets where user_id = v_customer), 0)
    into v_before;

  update public.kitchen_orders set status = 'on_the_way' where id = (v_out ->> 'order_id')::uuid;
  select * into v_row from public.kitchen_orders where id = (v_out ->> 'order_id')::uuid;

  select coalesce((select balance from public.wallets where user_id = v_customer), 0)
    into v_after;

  if round(v_after - v_before, 2) <> round(v_row.subtotal - v_row.commission_amount, 2) then
    raise exception 'ASSERTION 9 FAILED: the kitchen was credited % on dispatch, expected the goods less her commission (% - %)',
      round(v_after - v_before, 2), v_row.subtotal, v_row.commission_amount;
  end if;

  if v_row.delivery_fee + v_row.service_fee > 0
     and round(v_after - v_before, 2) >= round(v_row.total - v_row.commission_amount, 2) then
    raise exception 'ASSERTION 9 FAILED: the kitchen credit % still carries the delivery and the service fee (total - commission is %)',
      round(v_after - v_before, 2), round(v_row.total - v_row.commission_amount, 2);
  end if;

  -- The three parts, and the two commissions, add back to the customer's total.
  if round((v_row.subtotal - v_row.commission_amount)
           + (v_row.delivery_fee - round(v_row.delivery_fee * 10 / 100.0, 2))
           + v_row.service_fee
           + v_row.commission_amount
           + round(v_row.delivery_fee * 10 / 100.0, 2), 2)
     <> round(v_row.total - v_row.discount, 2) then
    raise exception 'ASSERTION 9 FAILED: goods % + delivery % + service % + commissions % do not add back to the total %',
      v_row.subtotal - v_row.commission_amount,
      v_row.delivery_fee - round(v_row.delivery_fee * 10 / 100.0, 2),
      v_row.service_fee,
      v_row.commission_amount + round(v_row.delivery_fee * 10 / 100.0, 2),
      v_row.total - v_row.discount;
  end if;

  raise notice 'ASSERTION 9 PASS: the kitchen got % (goods less commission), the split adds back to %',
    round(v_after - v_before, 2), v_row.total;

  raise notice 'ASSERTION 6 PASS: a kitchen order charges the region fee (%) inside a region and the quoted % outside it',
    25, v_quote ->> 'fee';
end
$kitchenfee$;

-- ASSERTION 7: `place_kitchen_order` has exactly one signature and its current
-- arity still resolves. Adding a parameter with a default without dropping the
-- old function leaves two candidates and makes every call at the old arity fail
-- with "function is not unique" - which compiles, replays green, and breaks the
-- app. This is the assertion that would have caught it.
do $arity$
declare
  v_count int;
  v_call  jsonb;
begin
  select count(*) into v_count
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'place_kitchen_order';
  if v_count <> 1 then
    raise exception 'ASSERTION 7 FAILED: % functions are named place_kitchen_order; a defaulted parameter without dropping the old one leaves the old arity ambiguous', v_count;
  end if;

  begin
    v_call := public.place_kitchen_order(
      '00000000-0000-4000-8000-00000000dead'::uuid,
      '[{"dish_id":"00000000-0000-4000-8000-00000000beef","qty":1}]'::jsonb,
      '{"lat":30.0,"lng":31.0}'::jsonb, 'cash');
  exception
    when others then
      if sqlerrm like '%is not unique%' then
        raise exception 'ASSERTION 7 FAILED: a call at the old arity is ambiguous: %', sqlerrm;
      end if;
      raise;
  end;
  if v_call is null then
    raise exception 'ASSERTION 7 FAILED: a call at the old arity resolved to nothing';
  end if;

  raise notice 'ASSERTION 7 PASS: one place_kitchen_order, and a call at the old arity still resolves';
end
$arity$;
-- ASSERTION 8: the settings are not writable by the public. `app_settings` holds
-- the theme, the fees, the delivery cap and the deposit, and the app bundle that
-- ships the anon key is public, so a write policy that does not go through
-- `is_admin()` is a hole in the prices themselves. This reads the catalog rather
-- than trusting a policy name, and then, where the `anon` role exists, it tries
-- the write and counts the rows it touched.
do $settings$
declare
  v_bad text;
  v_n integer;
begin
  if not (select c.relrowsecurity from pg_class c where c.oid = 'public.app_settings'::regclass) then
    raise exception 'ASSERTION 8 FAILED: app_settings has RLS switched off, so the anon key can rewrite every fee';
  end if;

  select string_agg(p.policyname || ' (' || p.cmd || ' to ' || array_to_string(p.roles, ',') || ')', ', ')
    into v_bad
  from pg_policies p
  where p.schemaname = 'public'
    and p.tablename = 'app_settings'
    and p.cmd in ('ALL', 'INSERT', 'UPDATE', 'DELETE')
    and p.roles && array['anon', 'authenticated', 'public']::name[]
    and coalesce(p.qual, 'true') not in ('false')
    and coalesce(p.qual, 'true') not like '%is_admin()%'
    and coalesce(p.with_check, 'true') not in ('false')
    and coalesce(p.with_check, 'true') not like '%is_admin()%';
  if v_bad is not null then
    raise exception 'ASSERTION 8 FAILED: app_settings has a write policy that never asks is_admin(): %', v_bad;
  end if;

  -- The error log: insert stays open for a crashing client, rewrite does not.
  select string_agg(p.policyname, ', ')
    into v_bad
  from pg_policies p
  where p.schemaname = 'public'
    and p.tablename = 'client_errors'
    and p.cmd in ('ALL', 'UPDATE')
    and p.roles && array['anon', 'authenticated', 'public']::name[]
    and coalesce(p.qual, 'true') not in ('false')
    and coalesce(p.qual, 'true') not like '%is_admin()%'
    and coalesce(p.with_check, 'true') not in ('false')
    and coalesce(p.with_check, 'true') not like '%is_admin()%';
  if v_bad is not null then
    raise exception 'ASSERTION 8 FAILED: client_errors can be rewritten by anyone: %', v_bad;
  end if;

  if exists (select 1 from pg_roles where rolname = 'anon') then
    begin
      set local role anon;
      update public.app_settings set value = value where key = (select key from public.app_settings order by key limit 1);
      get diagnostics v_n = row_count;
      reset role;
      if v_n <> 0 then
        raise exception 'ASSERTION 8 FAILED: a write as anon touched % app_settings row(s)', v_n;
      end if;
    exception
      when insufficient_privilege then
        reset role;
      when others then
        reset role;
        raise;
    end;
    raise notice 'ASSERTION 8 PASS: app_settings refuses the anon write (0 rows), only an admin policy writes it, and the error log cannot be rewritten by anyone';
  else
    raise notice 'ASSERTION 8 PASS: only an admin policy writes app_settings or the error log (no anon role here to try it)';
  end if;
end
$settings$;

-- ASSERTION 11 (20270242): the cook's change requests are hers alone.
--
-- `my_kitchen_change_requests` takes no kitchen id. It reads the caller from
-- auth.uid() and returns the rows she submitted. The second cook below is a
-- member of the SAME kitchen, which is exactly the case a p_kitchen_id
-- parameter would have leaked: her rejected submission, her admin note, her
-- payload. The happy path is not the test; this is.
do $changereq$
declare
  v_cook1   uuid := gen_random_uuid();
  v_cook2   uuid := gen_random_uuid();
  v_kitchen uuid := gen_random_uuid();
  v_req     uuid := gen_random_uuid();
  v_n       int;
  v_note    text;
  v_status  text;
  v_stamp   timestamptz;
begin
  insert into auth.users (id, phone) values (v_cook1, '+2010000000e1'), (v_cook2, '+2010000000e2')
    on conflict (id) do nothing;
  insert into public.users (id, role, phone, name)
  values (v_cook1, 'cook', '+2010000000e1', 'first cook'),
         (v_cook2, 'cook', '+2010000000e2', 'second cook')
  on conflict (id) do update set role = excluded.role;

  insert into public.kitchens (id, name, cook_name, phone, area, city, status, is_open, min_order, commission_pct, service_fee)
  values (v_kitchen, 'change kitchen', 'first cook', '+2010000000e1', 'فيصل', 'الجيزة', 'active', true, 0, 0, 3)
  on conflict (id) do nothing;

  insert into public.kitchen_members (kitchen_id, user_id, role)
  values (v_kitchen, v_cook1, 'owner'), (v_kitchen, v_cook2, 'helper')
  on conflict do nothing;

  insert into public.kitchen_change_requests (id, kitchen_id, submitted_by, payload, status, admin_note)
  values (v_req, v_kitchen, v_cook1, jsonb_build_object('name', 'her new name'), 'rejected', 'a note only she should read')
  on conflict (id) do nothing;

  -- The first cook, calling as herself.
  perform set_config('request.jwt.claim.sub', v_cook1::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_cook1)::text, true);

  select count(*) into v_n from public.my_kitchen_change_requests();
  if v_n <> 1 then
    raise exception 'ASSERTION 11 FAILED: the cook who submitted one change request was shown %', v_n;
  end if;

  select admin_note, status, submitted_at into v_note, v_status, v_stamp
    from public.my_kitchen_change_requests();
  if v_note is distinct from 'a note only she should read' then
    raise exception 'ASSERTION 11 FAILED: admin_note came back as %', coalesce(v_note, 'null');
  end if;
  if v_status is distinct from 'rejected' then
    raise exception 'ASSERTION 11 FAILED: status came back as %', coalesce(v_status, 'null');
  end if;
  if v_stamp is null then
    raise exception 'ASSERTION 11 FAILED: submitted_at came back null, so the screen has no date to show';
  end if;

  -- The second cook, in the same kitchen, calling as herself.
  perform set_config('request.jwt.claim.sub', v_cook2::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_cook2)::text, true);

  select count(*) into v_n from public.my_kitchen_change_requests();
  if v_n <> 0 then
    raise exception 'ASSERTION 11 FAILED: the second cook, a member of the same kitchen, was shown % of the first cook''s change requests', v_n;
  end if;

  -- Nobody anonymous, and the signature has no kitchen parameter to abuse.
  if not has_function_privilege('authenticated', 'public.my_kitchen_change_requests()', 'execute') then
    raise exception 'ASSERTION 11 FAILED: authenticated cannot execute my_kitchen_change_requests';
  end if;
  if exists (select 1 from pg_roles where rolname = 'anon')
     and has_function_privilege('anon', 'public.my_kitchen_change_requests()', 'execute') then
    raise exception 'ASSERTION 11 FAILED: anon can execute my_kitchen_change_requests';
  end if;
  if exists (
    select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace
     where s.nspname = 'public' and p.proname = 'my_kitchen_change_requests'
       and pg_get_function_identity_arguments(p.oid) <> ''
  ) then
    raise exception 'ASSERTION 11 FAILED: my_kitchen_change_requests takes an argument, so a caller can name a kitchen that is not hers';
  end if;

  raise notice 'ASSERTION 11 PASS: a cook sees her own change request (status, note and date), the cook beside her in the same kitchen sees none of it, and the function takes no kitchen id';
end
$changereq$;

-- ASSERTION 12 (20270243): the coupon knows which service it is for, and a
-- limit counts the kitchen.
--
-- Three things, all of them end to end through `place_kitchen_order`, because
-- the client-side check is a courtesy and the order function is the authority:
--   * a code restricted to groceries is refused on a kitchen order,
--   * a code with usage_limit = 1 is refused on its second kitchen order,
--   * a code open to all services still takes its full percentage off a kitchen
--     order — which is the shape of the one live code, TAWSEL10, and must not
--     change.
do $promo$
declare
  v_cook     uuid := gen_random_uuid();
  v_customer uuid := gen_random_uuid();
  v_kitchen  uuid := gen_random_uuid();
  v_dish     uuid := gen_random_uuid();
  v_items    jsonb;
  v_first    jsonb;
  v_second   jsonb;
  v_row      record;
begin
  insert into auth.users (id, phone) values (v_cook, '+2010000000f1'), (v_customer, '+2010000000f2')
    on conflict (id) do nothing;
  insert into public.users (id, role, phone, name)
  values (v_cook, 'cook', '+2010000000f1', 'promo cook'),
         (v_customer, 'rider', '+2010000000f2', 'promo customer')
  on conflict (id) do update set role = excluded.role;

  insert into public.kitchens (id, name, cook_name, phone, area, city, status, is_open, min_order, commission_pct, service_fee)
  values (v_kitchen, 'promo kitchen', 'promo cook', '+2010000000f1', 'فيصل', 'الجيزة', 'active', true, 0, 0, 3)
  on conflict (id) do nothing;
  insert into public.kitchen_pickup (kitchen_id, street_address, lat, lng)
  values (v_kitchen, 'her door', 30.0000, 31.0000)
  on conflict (kitchen_id) do update set lat = 30.0000, lng = 31.0000;
  insert into public.kitchen_dishes (id, kitchen_id, name, unit, section, price, available)
  values (v_dish, v_kitchen, 'promo dish', 'طبق', 'أكل بيتي جاهز', 100.00, true)
  on conflict (id) do update set price = 100.00, available = true;

  insert into public.promo_codes (code, percent_off, amount_off, min_order, applicable_to, active)
  values ('TESTGROCERYONLY', 10, 0, 0, 'grocery', true)
  on conflict (code) do update set applicable_to = 'grocery', active = true, percent_off = 10, usage_limit = null;
  insert into public.promo_codes (code, percent_off, amount_off, min_order, applicable_to, active, usage_limit)
  values ('TESTONCEONLY', 10, 0, 0, 'all', true, 1)
  on conflict (code) do update set applicable_to = 'all', active = true, percent_off = 10, usage_limit = 1;
  insert into public.promo_codes (code, percent_off, amount_off, min_order, applicable_to, active, usage_limit)
  values ('TESTALLSERVICES', 10, 0, 0, 'all', true, null)
  on conflict (code) do update set applicable_to = 'all', active = true, percent_off = 10, usage_limit = null;

  v_items := jsonb_build_array(jsonb_build_object('dish_id', v_dish, 'qty', 2));

  perform set_config('request.jwt.claim.sub', v_customer::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_customer)::text, true);

  -- 1. A grocery-only code, on a kitchen order: refused, and refused by the
  --    order function itself, not by a screen.
  v_first := public.place_kitchen_order(
    v_kitchen, v_items,
    jsonb_build_object('id','p1','label','home','details','inside','lat',30.0100,'lng',31.0100),
    'cash', null, 'TESTGROCERYONLY', 'assert12-a-' || gen_random_uuid()::text, null, null, 100);
  if (v_first ->> 'order_id') is not null then
    raise exception 'ASSERTION 12 FAILED: a grocery-only code was accepted on a kitchen order (% off)', v_first ->> 'discount';
  end if;
  if coalesce((v_first ->> 'valid')::boolean, true) is not false then
    raise exception 'ASSERTION 12 FAILED: a grocery-only code on a kitchen order returned % instead of a refusal', v_first;
  end if;

  -- The same code on the grocery side still works: the refusal above is about
  -- the service, not about the code being broken.
  select * into v_row from public.validate_promo('TESTGROCERYONLY', 200, 'grocery');
  if not v_row.valid or v_row.discount <> 20.00 then
    raise exception 'ASSERTION 12 FAILED: the grocery-only code gave % / % on groceries', v_row.valid, v_row.discount;
  end if;

  -- 2. A code with one use: the first kitchen order takes it, the second is
  --    refused because the first one counted.
  v_first := public.place_kitchen_order(
    v_kitchen, v_items,
    jsonb_build_object('id','p2','label','home','details','inside','lat',30.0100,'lng',31.0100),
    'cash', null, 'TESTONCEONLY', 'assert12-b1-' || gen_random_uuid()::text, null, null, 100);
  if (v_first ->> 'order_id') is null then
    raise exception 'ASSERTION 12 FAILED: the first use of a one-use code was refused: %', v_first;
  end if;

  v_second := public.place_kitchen_order(
    v_kitchen, v_items,
    jsonb_build_object('id','p3','label','home','details','inside','lat',30.0100,'lng',31.0100),
    'cash', null, 'TESTONCEONLY', 'assert12-b2-' || gen_random_uuid()::text, null, null, 100);
  if (v_second ->> 'order_id') is not null then
    raise exception 'ASSERTION 12 FAILED: a one-use code was spent twice on the kitchen, second order %', v_second ->> 'order_id';
  end if;
  if (v_second ->> 'reason') is distinct from 'انتهى حد استخدام الكود' then
    raise exception 'ASSERTION 12 FAILED: the second use was refused for the wrong reason: %', coalesce(v_second ->> 'reason', 'no reason');
  end if;

  -- 3. The shape of the live code: all services, no limit, full percentage off.
  v_first := public.place_kitchen_order(
    v_kitchen, v_items,
    jsonb_build_object('id','p4','label','home','details','inside','lat',30.0100,'lng',31.0100),
    'cash', null, 'TESTALLSERVICES', 'assert12-c-' || gen_random_uuid()::text, null, null, 100);
  if (v_first ->> 'order_id') is null then
    raise exception 'ASSERTION 12 FAILED: an all-services code was refused on a kitchen order: %', v_first;
  end if;
  select * into v_row from public.kitchen_orders where id = (v_first ->> 'order_id')::uuid;
  if v_row.discount <> 20.00 then
    raise exception 'ASSERTION 12 FAILED: an all-services 10%% code took % off a 200 kitchen order, expected 20.00', v_row.discount;
  end if;

  -- 4. The service list names the kitchen now: a kitchen-only code works on a
  --    kitchen order and is refused on groceries.
  insert into public.promo_codes (code, percent_off, amount_off, min_order, applicable_to, active)
  values ('TESTKITCHENONLY', 10, 0, 0, 'kitchen', true)
  on conflict (code) do update set applicable_to = 'kitchen', active = true, percent_off = 10, usage_limit = null;

  v_first := public.place_kitchen_order(
    v_kitchen, v_items,
    jsonb_build_object('id','p5','label','home','details','inside','lat',30.0100,'lng',31.0100),
    'cash', null, 'TESTKITCHENONLY', 'assert12-d-' || gen_random_uuid()::text, null, null, 100);
  if (v_first ->> 'order_id') is null then
    raise exception 'ASSERTION 12 FAILED: a kitchen-only code was refused on a kitchen order: %', v_first;
  end if;

  select * into v_row from public.validate_promo('TESTKITCHENONLY', 200, 'grocery');
  if v_row.valid then
    raise exception 'ASSERTION 12 FAILED: a kitchen-only code was accepted on groceries (% off)', v_row.discount;
  end if;

  raise notice 'ASSERTION 12 PASS: a grocery-only code is refused on a kitchen order but still works on groceries, a kitchen-only code is the other way round, a one-use code is spent once across both sides, and an all-services code still takes its full 10%%';
end
$promo$;

-- ═══════════════════════════════════════════════════════════════════════════
-- 13. The cook door opens
-- ═══════════════════════════════════════════════════════════════════════════
-- Everything above proves a function is shaped right. This one calls the door a
-- real cook walks through: `submit_kitchen_application` for a throwaway account,
-- and then asks whether she actually owns a kitchen she can work in.
--
-- It exists because `20270250` applied cleanly and did nothing: the insert
-- skipped `kitchens.service_fee`, a `not null` column whose default `20270210`
-- removed on purpose, and the first thing that found out was production. A
-- migration nobody calls is a migration nobody has tested.
do $cookdoor$
declare
  v_user uuid := gen_random_uuid();
  v_result jsonb;
  v_kitchen uuid;
  v_status text;
  v_fee numeric;
  v_expected numeric;
  v_role text;
  v_street text;
  v_reason text;
begin
  -- The app's `users` row hangs off `auth.users`, so the throwaway needs both.
  insert into auth.users (id, phone) values (v_user, '+2010000000a9')
  on conflict (id) do nothing;

  insert into public.users (id, role, phone, name)
  values (v_user, 'cook', '+2010000000a9', 'cook door cook')
  on conflict (id) do update set role = excluded.role;

  perform set_config('request.jwt.claim.sub', v_user::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_user)::text, true);

  v_result := public.submit_kitchen_application(
    'طباخة الاختبار', '01000000099', 'فيصل', 'كشري وملوخية',
    array['https://example.com/a.jpg'], 'الجيزة', 'شارع الاختبار 12', 30.01, 31.20, null);

  if v_result ? 'error' then
    raise exception 'ASSERTION 13 FAILED: the door refused a real cook: %', v_result;
  end if;

  v_kitchen := (v_result ->> 'kitchen_id')::uuid;
  if v_kitchen is null then
    raise exception 'ASSERTION 13 FAILED: the application came back without a kitchen: %', v_result;
  end if;

  select k.status, k.service_fee into v_status, v_fee
    from public.kitchens k where k.id = v_kitchen;
  if v_status is distinct from 'draft' then
    raise exception 'ASSERTION 13 FAILED: her kitchen is %, and a kitchen nobody verified must be a draft', coalesce(v_status, '(missing)');
  end if;

  -- Not "not null": the panel's number. A function that writes zero satisfies
  -- the constraint and charges nobody, which is the bug this line exists for.
  v_expected := public.service_fee_for('kitchen');
  if v_fee is distinct from v_expected then
    raise exception 'ASSERTION 13 FAILED: the kitchen carries a service fee of % instead of the panel''s %', v_fee, v_expected;
  end if;

  select m.role into v_role
    from public.kitchen_members m
   where m.kitchen_id = v_kitchen and m.user_id = v_user;
  if v_role is distinct from 'owner' then
    raise exception 'ASSERTION 13 FAILED: she is % on her own kitchen, not the owner', coalesce(v_role, '(missing)');
  end if;

  select p.street_address into v_street
    from public.kitchen_pickup p where p.kitchen_id = v_kitchen;
  if v_street is distinct from 'شارع الاختبار 12' then
    raise exception 'ASSERTION 13 FAILED: the pickup street is %, not the one she typed', coalesce(v_street, '(missing)');
  end if;

  -- And the reason she cannot take orders yet is hers to act on, not a bare no.
  v_reason := public.kitchen_can_take_orders(v_kitchen) ->> 'reason';
  if v_reason is distinct from 'documents_pending' then
    raise exception 'ASSERTION 13 FAILED: a draft with no papers answers %, not documents_pending', coalesce(v_reason, '(nothing)');
  end if;

  raise notice 'ASSERTION 13 PASS: a cook who applies owns a kitchen at draft, with the panel''s service fee, her own membership row, the address she typed, and documents_pending as the reason it cannot take orders yet';
end
$cookdoor$;


-- ═══════════════════════════════════════════════════════════════════════════
-- 14. A cancellation reaches the people in it, and nobody else
-- ═══════════════════════════════════════════════════════════════════════════
-- His complaint, 25 Dec 19:11: a captain was told that a customer had cancelled
-- a request he had never accepted. `trg_requests_notify_cancel` wrote
-- «الراكب لغى الطلب قبل ما تقبله» to every captain holding a pending offer, and
-- the expiry sweep cancels requests too — so the same row told captains that a
-- person had done what a machine did. The screen was never the problem: RLS
-- gives a person only their own rows. The lie was written upstream.
--
-- Three cases, and the third is what keeps the fix from becoming silence:
--   * a rider cancels with two captains holding pending offers — those two hear
--     nothing at all, because they were never in it;
--   * a rider cancels a ride a captain had taken — that captain hears exactly
--     once, from the trip, and never twice;
--   * the platform cancels a request nobody took — the rider still hears, with
--     the reason, because the reverse mistake is worse than the first.
do $notify$
declare
  v_rider   uuid := gen_random_uuid();
  v_cap1    uuid := gen_random_uuid();
  v_cap2    uuid := gen_random_uuid();
  v_admin   uuid := gen_random_uuid();
  v_service uuid;
  v_open    uuid;
  v_taken   uuid;
  v_orphan  uuid;
  v_n       integer;
  v_body    text;
begin
  select id into v_service from public.service_types order by code limit 1;
  if v_service is null then
    raise exception 'ASSERTION 14 SETUP: service_types is empty, so no request can be built';
  end if;

  -- No signed-in caller while the fixtures are built: the admin guard refuses a
  -- self-granted admin, and an earlier assertion leaves its claim set.
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);

  -- n-prefixed phones: e1..e4 and f1..f4 belong to earlier assertions, and
  -- users.phone is unique across the whole file.
  insert into auth.users (id, phone) values
    (v_rider, '+2010000000n1'), (v_cap1, '+2010000000n2'),
    (v_cap2, '+2010000000n3'), (v_admin, '+2010000000n4')
  on conflict (id) do nothing;
  insert into public.users (id, role, phone, name) values
    (v_rider, 'rider',   '+2010000000n1', 'notify rider'),
    (v_cap1,  'captain', '+2010000000n2', 'notify captain one'),
    (v_cap2,  'captain', '+2010000000n3', 'notify captain two'),
    (v_admin, 'admin',   '+2010000000n4', 'notify admin')
  on conflict (id) do update set role = excluded.role;

  -- ── case 1: two captains were offered it, nobody took it, the rider cancels
  insert into public.requests
    (rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address, payment_method)
  values (v_rider, v_service, 30.00, 31.00, 'notify open', 'cash')
  returning id into v_open;

  insert into public.offers (request_id, captain_id, price, status)
  values (v_open, v_cap1, 40, 'pending'), (v_open, v_cap2, 45, 'pending');

  perform set_config('request.jwt.claim.sub', v_rider::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_rider)::text, true);
  perform public.cancel_request(v_open, 'غيّرت رأيي');

  select count(*) into v_n
    from public.notifications
   where user_id in (v_cap1, v_cap2);
  if v_n <> 0 then
    raise exception 'ASSERTION 14 FAILED: % notification(s) reached captains who only held a pending offer on a request the rider cancelled', v_n;
  end if;

  -- ── case 2: a captain took the ride, so he is in it, and he hears once
  insert into public.requests
    (rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address, payment_method, status)
  values (v_rider, v_service, 30.00, 31.00, 'notify taken', 'cash', 'accepted')
  returning id into v_taken;
  insert into public.offers (request_id, captain_id, price, status)
  values (v_taken, v_cap1, 40, 'accepted');
  insert into public.trips (request_id, captain_id, status, final_price)
  values (v_taken, v_cap1, 'accepted', 40);

  perform public.cancel_request(v_taken, 'غيّرت رأيي');

  select count(*) into v_n
    from public.notifications
   where user_id = v_cap1
     and coalesce(kind, payload ->> 'kind') = 'trip_cancelled';
  if v_n <> 1 then
    raise exception 'ASSERTION 14 FAILED: the captain who had taken the ride got % cancellation row(s), expected exactly 1', v_n;
  end if;
  select count(*) into v_n
    from public.notifications
   where user_id = v_cap1
     and coalesce(kind, payload ->> 'kind') = 'request_cancelled';
  if v_n <> 0 then
    raise exception 'ASSERTION 14 FAILED: the captain who took the ride also got % request_cancelled row(s) — one event, one row', v_n;
  end if;

  -- ── case 3: the platform cancels, nobody had taken it, the rider must hear
  insert into public.requests
    (rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address, payment_method)
  values (v_rider, v_service, 30.00, 31.00, 'notify orphan', 'cash')
  returning id into v_orphan;

  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin)::text, true);
  perform public.admin_cancel_request(v_orphan, 'خطأ في العنوان');

  select count(*), max(body) into v_n, v_body
    from public.notifications
   where user_id = v_rider
     and coalesce(kind, payload ->> 'kind') = 'request_cancelled'
     and (payload ->> 'request_id') = v_orphan::text;
  if v_n <> 1 then
    raise exception 'ASSERTION 14 FAILED: the rider got % row(s) when the platform cancelled a request nobody had taken, expected exactly 1', v_n;
  end if;
  if v_body is null or position('خطأ في العنوان' in v_body) = 0 then
    raise exception 'ASSERTION 14 FAILED: the rider''s row does not carry the reason it was cancelled: %', coalesce(v_body, 'null');
  end if;

  raise notice 'ASSERTION 14 PASS: a cancellation reaches the rider the platform left waiting, reaches the captain who had taken the ride exactly once, and reaches no captain who only held a pending offer';
end
$notify$;

-- ═══════════════════════════════════════════════════════════════════════════
-- 15. An order that dies tells the kitchen, and tells it what to do
-- ═══════════════════════════════════════════════════════════════════════════
-- `kitchen_order_notify` wrote the kitchen a row when an order arrived and the
-- customer a row when it was accepted or closed. A cancellation wrote nothing,
-- to anybody: food could be cooking for an order that no longer existed.
--
-- Three cases, and the money sentence is checked against the numbers the refund
-- uses rather than against a rule: nothing paid means nothing to say about
-- money; fifty paid and accepted means her half stays with the kitchen; an
-- admin's cancellation reaches the customer, who was otherwise told nothing.
do $kitchencancel$
declare
  v_cook    uuid := gen_random_uuid();
  v_help    uuid := gen_random_uuid();
  v_cust    uuid := gen_random_uuid();
  v_admin   uuid := gen_random_uuid();
  v_kitchen uuid := gen_random_uuid();
  v_order   uuid;
  v_n       integer;
  v_title   text;
  v_body    text;
begin
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);

  insert into auth.users (id, phone) values
    (v_cook, '+2010000000m1'), (v_help, '+2010000000m2'),
    (v_cust, '+2010000000m3'), (v_admin, '+2010000000m4')
  on conflict (id) do nothing;
  insert into public.users (id, role, phone, name) values
    (v_cook,  'cook',  '+2010000000m1', 'cancel cook'),
    (v_help,  'cook',  '+2010000000m2', 'cancel helper'),
    (v_cust,  'rider', '+2010000000m3', 'cancel customer'),
    (v_admin, 'admin', '+2010000000m4', 'cancel admin')
  on conflict (id) do update set role = excluded.role;

  insert into public.kitchens (id, name, cook_name, phone, area, city, status, service_fee)
  values (v_kitchen, 'cancel kitchen', 'cook', '+2010000000m1', 'فيصل', 'الجيزة', 'active', 3)
  on conflict (id) do update set service_fee = 3;
  insert into public.kitchen_members (kitchen_id, user_id, role)
  values (v_kitchen, v_cook, 'owner'), (v_kitchen, v_help, 'helper')
  on conflict do nothing;

  perform set_config('request.jwt.claim.sub', v_cust::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_cust)::text, true);

  -- ── a pending order, nothing paid: nothing to cook, nothing to settle
  insert into public.kitchen_orders (user_id, kitchen_id, total, paid_amount, due_amount, status)
  values (v_cust, v_kitchen, 200, 0, 200, 'pending')
  returning id into v_order;

  delete from public.notifications where user_id in (v_cook, v_help, v_cust);
  update public.kitchen_orders set status = 'cancelled' where id = v_order;

  select count(*) into v_n
    from public.notifications
   where user_id in (v_cook, v_help)
     and coalesce(kind, payload ->> 'kind') = 'kitchen_order_cancelled';
  if v_n <> 2 then
    raise exception 'ASSERTION 15 FAILED: % kitchen row(s) for a cancellation, expected one per member (2)', v_n;
  end if;

  select max(title), max(body) into v_title, v_body
    from public.notifications
   where user_id = v_cook and coalesce(kind, payload ->> 'kind') = 'kitchen_order_cancelled';
  if v_title is distinct from 'طلب اتلغى قبل القبول' then
    raise exception 'ASSERTION 15 FAILED: a pending cancellation is titled %, and she never took it', coalesce(v_title, 'null');
  end if;
  if position('مفيش حاجة تتطبخ' in v_body) = 0 then
    raise exception 'ASSERTION 15 FAILED: the cook is not told there is nothing to cook: %', v_body;
  end if;
  if position('وقّفي التحضير' in v_body) > 0 then
    raise exception 'ASSERTION 15 FAILED: the cook is told to stop cooking an order she never accepted: %', v_body;
  end if;

  select count(*) into v_n
    from public.notifications
   where user_id = v_cust and coalesce(kind, payload ->> 'kind') = 'kitchen_order_cancelled';
  if v_n <> 0 then
    raise exception 'ASSERTION 15 FAILED: the customer who cancelled got % row(s) about her own cancellation', v_n;
  end if;

  -- ── accepted, fifty collected: stop now, and her half stays with the kitchen
  insert into public.kitchen_orders (user_id, kitchen_id, total, paid_amount, due_amount, status)
  values (v_cust, v_kitchen, 200, 50, 150, 'accepted')
  returning id into v_order;
  insert into public.transactions (user_id, type, amount, status, ref, affects_balance)
  values (v_cust, 'adjustment', -50, 'completed', 'kitchen_order:' || v_order::text, true);

  delete from public.notifications where user_id in (v_cook, v_help, v_cust);
  update public.kitchen_orders set status = 'cancelled' where id = v_order;

  select max(title), max(body) into v_title, v_body
    from public.notifications
   where user_id = v_cook and coalesce(kind, payload ->> 'kind') = 'kitchen_order_cancelled';
  if v_title is distinct from 'طلب اتلغى — وقّفي التحضير' then
    raise exception 'ASSERTION 15 FAILED: an accepted cancellation is titled %', coalesce(v_title, 'null');
  end if;
  if position('وقّفي التحضير دلوقتي' in v_body) = 0 then
    raise exception 'ASSERTION 15 FAILED: the instruction to stop now is missing: %', v_body;
  end if;
  -- Fifty collected, her half is fifty less the customer's rounded half.
  if position('25.00 ج فضل معاك' in v_body) = 0 then
    raise exception 'ASSERTION 15 FAILED: the money sentence does not match the refund split: %', v_body;
  end if;

  -- ── an admin cancels: the customer hears it, and it names the admin
  insert into public.kitchen_orders (user_id, kitchen_id, total, paid_amount, due_amount, status)
  values (v_cust, v_kitchen, 200, 50, 150, 'preparing')
  returning id into v_order;
  insert into public.transactions (user_id, type, amount, status, ref, affects_balance)
  values (v_cust, 'adjustment', -50, 'completed', 'kitchen_order:' || v_order::text, true);

  delete from public.notifications where user_id in (v_cook, v_help, v_cust);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin)::text, true);
  update public.kitchen_orders set status = 'cancelled' where id = v_order;

  select count(*), max(body) into v_n, v_body
    from public.notifications
   where user_id = v_cust and coalesce(kind, payload ->> 'kind') = 'kitchen_order_cancelled';
  if v_n <> 1 then
    raise exception 'ASSERTION 15 FAILED: the customer got % row(s) when an admin cancelled her order, expected exactly 1', v_n;
  end if;
  if position('الإدارة' in v_body) = 0 then
    raise exception 'ASSERTION 15 FAILED: the customer''s row does not say who cancelled: %', v_body;
  end if;

  raise notice 'ASSERTION 15 PASS: a cancelled kitchen order reaches every cook (stop now, or nothing to cook), carries the deposit split the refund actually uses, and reaches the customer when the platform cancelled it';
end
$kitchencancel$;

-- ASSERTION 16: availability is a live position, and the panel's number is the
-- only window. His rule (24 Dec, 21:22): «طول ما الموقع مش مفعل للمستخدم يعتبر
-- غير متاح.» Three separate places each assumed another one enforced it, and a
-- captain whose position was two days old accepted a live ride on 25 Dec.
--
-- Every part of this is written to go red if the thing it tests is deleted:
--   * the freshness filter comes out of `nearby_captains`  -> the second half of
--     the distribution check finds him again;
--   * the guard comes out of `captain_accept_request`      -> the stale accept
--     stops raising;
--   * a default window is invented anywhere                -> the missing-row
--     check stops raising.
do $availability$
declare
  v_captain uuid := '00000000-0000-4000-8000-0000000000e1';
  v_rider   uuid := '00000000-0000-4000-8000-0000000000e2';
  v_service uuid;
  v_request uuid;
  v_trip    public.trips;
  v_window  int;
  v_state   text;
  v_found   int;
  v_answer  jsonb;
  v_refused boolean;
  v_said    text;
begin
  select id into v_service from public.service_types order by code limit 1;
  if v_service is null then
    raise exception 'BEHAVIOUR SETUP: service_types is empty, so no ride can be built';
  end if;

  v_window := public.captain_location_validity_seconds();
  if v_window is null or v_window <= 0 then
    raise exception 'ASSERTION 16 FAILED: the panel window reads as %', v_window;
  end if;

  -- The user row this assertion's captain needs: e1 belongs to no earlier
  -- assertion, and captain_profiles.user_id is a foreign key to it.
  insert into auth.users (id, phone) values
    (v_captain, '+2010000000p1'), (v_rider, '+2010000000p2')
  on conflict (id) do nothing;
  insert into public.users (id, role, phone, name) values
    (v_captain, 'captain', '+2010000000p1', 'availability captain'),
    (v_rider, 'rider', '+2010000000p2', 'availability rider')
  on conflict (id) do update set role = excluded.role;

  -- A captain who is online, approved, above the wallet floor, and standing at a
  -- point of his own (far from the other assertions' Cairo coordinates).
  insert into public.captain_profiles
    (user_id, docs_verified, active, is_online, current_lat, current_lng, location_updated_at)
  values
    (v_captain, true, true, true, 25.0000, 30.0000, now())
  on conflict (user_id) do update
    set docs_verified = true,
        active = true,
        is_online = true,
        current_lat = 25.0000,
        current_lng = 30.0000,
        location_updated_at = now(),
        availability_notified_at = null;

  insert into public.wallets (user_id, balance) values (v_captain, 0)
  on conflict (user_id) do update set balance = 0;

  perform set_config('request.jwt.claim.sub', v_captain::text, true);

  -- 1. A live position is available, and distribution sees him.
  v_state := public.captain_availability_state(true, true, now());
  if v_state <> 'available' then
    raise exception 'ASSERTION 16 FAILED: a position stamped now reads as %, not available', v_state;
  end if;

  v_answer := public.my_captain_availability();
  if (v_answer ->> 'state') <> 'available'
     or (v_answer ->> 'validity_seconds')::int <> v_window then
    raise exception 'ASSERTION 16 FAILED: the captain''s own availability answers % instead of available at % seconds',
      v_answer, v_window;
  end if;

  select count(*) into v_found
    from public.nearby_captains(25.0000, 30.0000, 5000) nc
   where nc.captain_id = v_captain;
  if v_found <> 1 then
    raise exception 'ASSERTION 16 FAILED: a captain with a live position is missing from distribution';
  end if;

  -- 2. The same captain, one second past the panel's window, is not available
  --    and distribution does not see him. This is the assertion the comment in
  --    20270102 promised and nothing enforced.
  update public.captain_profiles
     set location_updated_at = now() - make_interval(secs => v_window + 1)
   where user_id = v_captain;

  v_state := public.captain_availability_state(true, true, now() - make_interval(secs => v_window + 1));
  if v_state <> 'stale' then
    raise exception 'ASSERTION 16 FAILED: a position % seconds old reads as %, not stale', v_window + 1, v_state;
  end if;

  select count(*) into v_found
    from public.nearby_captains(25.0000, 30.0000, 5000) nc
   where nc.captain_id = v_captain;
  if v_found <> 0 then
    raise exception 'ASSERTION 16 FAILED: a captain whose position is % seconds old is still in distribution - the freshness filter is not running',
      v_window + 1;
  end if;

  -- 3. And he cannot accept. The request is a real one, priced by the trigger.
  insert into public.requests
    (rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address, payment_method, status)
  values
    (v_rider, v_service, 25.0000, 30.0000, 'behaviour availability', 'cash', 'searching')
  returning id into v_request;

  v_refused := false;
  begin
    v_trip := public.captain_accept_request(v_request);
  exception
    when others then
      v_said := sqlerrm;
      v_refused := true;
  end;

  if not v_refused then
    raise exception 'ASSERTION 16 FAILED: a captain whose position stopped accepted a live request - the accept guard is not running';
  end if;
  if v_said not like 'LOCATION_STALE%' then
    raise exception 'ASSERTION 16 FAILED: the refusal is not LOCATION_STALE (the app turns that code into his sentence), it says: %', v_said;
  end if;

  -- 4. A position arriving brings him straight back, and the same accept now
  --    goes through: the guard must refuse a dead position, not every position.
  perform public.captain_set_location(25.0000, 30.0000, true);

  v_state := (public.my_captain_availability() ->> 'state');
  if v_state <> 'available' then
    raise exception 'ASSERTION 16 FAILED: after a new position the state is %, not available', v_state;
  end if;

  v_trip := public.captain_accept_request(v_request);
  if v_trip.id is null or v_trip.captain_id <> v_captain then
    raise exception 'ASSERTION 16 FAILED: a captain with a live position could not accept the request';
  end if;

  -- 5. Going available with a dead position is refused, with the words he asked
  --    for, and the refusal is the location one - not the vehicle one behind it.
  update public.captain_profiles
     set location_updated_at = now() - make_interval(secs => v_window + 1)
   where user_id = v_captain;

  v_refused := false;
  begin
    perform public.set_captain_active(true);
  exception
    when others then
      v_said := sqlerrm;
      v_refused := true;
  end;

  if not v_refused then
    raise exception 'ASSERTION 16 FAILED: a captain went available with a dead position';
  end if;
  if v_said not like 'LOCATION_STALE%' then
    raise exception 'ASSERTION 16 FAILED: going available with a dead position says %, not the code the app turns into his sentence', v_said;
  end if;

  -- The positive control: the same call with a position in hand gets past the
  -- location gate and stops at the vehicle one, which is where it should stop.
  v_refused := false;
  begin
    perform public.set_captain_active(true, 25.0000, 30.0000);
  exception
    when others then
      v_said := sqlerrm;
      v_refused := true;
  end;
  if v_refused and v_said not like '%VEHICLE_NOT_APPROVED%' then
    raise exception 'ASSERTION 16 FAILED: a position in hand did not get past the location gate; it said: %', v_said;
  end if;

  -- 6. No default window. Deleting the row must fail loudly, not fall back.
  delete from public.app_settings where key = 'captain_location_validity_seconds';

  v_refused := false;
  begin
    perform public.captain_location_validity_seconds();
  exception
    when others then
      v_refused := true;
  end;
  if not v_refused then
    raise exception 'ASSERTION 16 FAILED: with the panel row deleted the window still answered - a default is hiding the missing setting';
  end if;

  insert into public.app_settings (key, value, category)
  values ('captain_location_validity_seconds', to_jsonb(v_window), 'dispatch')
  on conflict (key) do update set value = excluded.value;

  raise notice 'ASSERTION 16 PASS: availability is a live position - distribution drops a stale captain, the accept is refused in his words, a new position brings him back, going available without one is refused, and the panel row is the only window';
end
$availability$;

-- ASSERTION 17: a person's theme is a row of his own, and he is the only one who
-- writes it.
--
-- The picker used to write `app_settings` (key = 'theme'), the row the admin
-- publishes. That row's write policy is admin-only, so a rider's tap was refused
-- with 42501 and the app said the choice stayed on the device — which is exactly
-- what had happened. The row here is per person, so a choice follows him to
-- another phone without repainting anybody else's app.
--
-- Written to go red if any part of it is deleted:
--   * drop the owner policy on user_appearance -> his own write stops landing;
--   * loosen that policy to `true`             -> the other rider's write lands;
--   * reopen app_settings to a rider           -> the last check stops reading 0.
do $appearance$
declare
  v_a       uuid := '00000000-0000-4000-8000-0000000000f1';
  v_b       uuid := '00000000-0000-4000-8000-0000000000f2';
  v_n       integer;
  v_theme   text;
  v_mode    text;
  v_denied  boolean := false;
begin
  insert into auth.users (id, phone) values
    (v_a, '+2010000000f3'),
    (v_b, '+2010000000f4')
  on conflict (id) do nothing;

  insert into public.users (id, role, phone, name) values
    (v_a, 'rider', '+2010000000f3', 'appearance rider a'),
    (v_b, 'rider', '+2010000000f4', 'appearance rider b')
  on conflict (id) do update set role = excluded.role;

  -- 1. He writes his own row, as himself.
  perform set_config('request.jwt.claim.sub', v_a::text, true);
  begin
    set local role authenticated;
    insert into public.user_appearance (user_id, theme_id, theme_mode)
    values (v_a, 'mocha', 'dark')
    on conflict (user_id) do update
      set theme_id = excluded.theme_id,
          theme_mode = excluded.theme_mode;
    get diagnostics v_n = row_count;
    reset role;
  exception
    when others then
      reset role;
      raise;
  end;
  if v_n <> 1 then
    raise exception 'ASSERTION 17 FAILED: the owner wrote his own appearance and touched % row(s)', v_n;
  end if;

  -- 2. The row is what he wrote, and the second write replaced it rather than
  --    adding a second one: the upsert is what the app sends on every tap.
  select count(*), min(theme_id), min(theme_mode)
    into v_n, v_theme, v_mode
    from public.user_appearance
   where user_id = v_a;
  if v_n <> 1 or v_theme <> 'mocha' or v_mode <> 'dark' then
    raise exception 'ASSERTION 17 FAILED: after one write the account holds % row(s) reading % / %, expected 1 reading mocha / dark',
      v_n, v_theme, v_mode;
  end if;

  -- 3. Somebody else cannot read it and cannot rewrite it. This is the part a
  --    `using (true)` policy would pass and a per-person row must not.
  perform set_config('request.jwt.claim.sub', v_b::text, true);
  begin
    set local role authenticated;
    select count(*) into v_n from public.user_appearance where user_id = v_a;
    if v_n <> 0 then
      raise exception 'ASSERTION 17 FAILED: another signed-in person read % row(s) of somebody else''s appearance', v_n;
    end if;
    update public.user_appearance set theme_id = 'olive' where user_id = v_a;
    get diagnostics v_n = row_count;
    reset role;
  exception
    when others then
      reset role;
      raise;
  end;
  if v_n <> 0 then
    raise exception 'ASSERTION 17 FAILED: another signed-in person rewrote % row(s) of somebody else''s appearance', v_n;
  end if;

  -- 4. A guest cannot write it at all: there is no row to attach to.
  if exists (select 1 from pg_roles where rolname = 'anon') then
    begin
      set local role anon;
      insert into public.user_appearance (user_id, theme_id) values (v_a, 'olive');
      reset role;
    exception
      when insufficient_privilege then
        reset role;
        v_denied := true;
      when others then
        reset role;
        raise;
    end;
    if not v_denied then
      raise exception 'ASSERTION 17 FAILED: a guest wrote an appearance row';
    end if;
  end if;

  -- 5. The row that caused all this: a rider still cannot write the published
  --    theme. If this ever succeeds, one person's pick repaints everybody.
  perform set_config('request.jwt.claim.sub', v_a::text, true);
  begin
    set local role authenticated;
    update public.app_settings set value = value where key = 'theme';
    get diagnostics v_n = row_count;
    reset role;
  exception
    when others then
      reset role;
      raise;
  end;
  if v_n <> 0 then
    raise exception 'ASSERTION 17 FAILED: a rider rewrote the published theme row (% row(s))', v_n;
  end if;

  raise notice 'ASSERTION 17 PASS: a person writes only his own appearance row, the upsert leaves one row, another person reads and rewrites none of it, a guest cannot write it, and the published theme row still refuses a rider';
end
$appearance$;


rollback;
