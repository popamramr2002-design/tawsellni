-- ═══════════════════════════════════════════════════════════════════════════
-- supabase/tests/behaviour.sql — does the rebuilt database still behave?
-- ═══════════════════════════════════════════════════════════════════════════
-- The replay proves the schema can be built. It cannot prove the schema still
-- does what it did, and every failure that cost a night of production this week
-- was of that second kind: a function that exists, compiles, and either writes
-- the wrong amount or refuses the wrong thing.
--
-- Four assertions, chosen because each one is a bug that was live:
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

rollback;
