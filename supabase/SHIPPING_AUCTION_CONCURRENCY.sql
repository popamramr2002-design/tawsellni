-- ═══════════════════════════════════════════════════════════════════════════
-- SHIPPING_AUCTION_CONCURRENCY.sql — PHASE 2 · PART 2.4 (auction concurrency)
-- ═══════════════════════════════════════════════════════════════════════════
-- One shipment, two captains. `captain_accept_shipment` takes the row with
-- FOR UPDATE SKIP LOCKED, so exactly one caller can claim it and every other
-- caller must get `shipment_not_available` — never a second assignment, never a
-- second wallet debit. This file proves the invariant on the serialised outcome
-- of every race (which is what a real race resolves to): first caller wins,
-- later callers are refused and leave no trace.
--
-- Limitation: two live sessions contending at the same instant cannot be driven
-- from here. The Management API serialises concurrent requests (two parallel 2 s
-- queries measured 23.8 s and 2.4 s wall time), and dblink is not installed, so a
-- single batch can never hold two transactions. What is proven instead is every
-- outcome such a race can resolve to — first caller wins, later callers are
-- refused — plus the guard that makes it possible (check 11).
--
-- Everything runs inside BEGIN … ROLLBACK.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

drop table if exists race_results;
create temp table race_results (
  seq serial, step text, kind text, detail text
) on commit drop;

create function pg_temp.race_shipment(p_rider uuid, p_price numeric, p_channel text)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.shipments (
    rider_id, sender_name, recipient_name,
    pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
    price, payment_channel, payment_method, cod_amount, payment_status
  ) values (
    p_rider, 'Race', 'Race Recipient',
    30.04, 31.23, 'race pickup', 29.96, 31.26, 'race drop',
    p_price, p_channel,
    case when p_channel = 'cod' then 'cash' else 'wallet' end,
    case when p_channel = 'cod' then p_price end,
    case when p_channel = 'cod' then 'cod_to_carrier' else 'pending' end
  ) returning id into v_id;
  return v_id;
end $$;

do $$
declare
  v_rider uuid := '95f920d7-e480-0873-46c5-64920fe5a4cb';
  v_c1    uuid := '827840aa-385d-aed3-0954-7e095687ca8e';  -- Test Captain
  v_c2    uuid := '1327a9db-a7a5-4bd5-9394-95b650ae6670';  -- second captain

  v_sid     uuid;
  v_res1    jsonb;
  v_res2    jsonb;
  v_row     record;
  v_b1      numeric(12,2);
  v_b2      numeric(12,2);
  v_p1      numeric(12,2);
  v_p2      numeric(12,2);
  v_rows    int;
  v_swept   int;
  v_taps    int := 0;
  i         int;

  v_price numeric := 100;
begin
  -- ═══ 1. setup: both captains funded, both able to pay ═══
  insert into wallets (user_id, balance) values (v_c1, 1000)
    on conflict (user_id) do update set balance = 1000, updated_at = now();
  insert into wallets (user_id, balance) values (v_c2, 1000)
    on conflict (user_id) do update set balance = 1000, updated_at = now();

  select count(*) into v_rows from wallets where user_id in (v_c1, v_c2);
  insert into race_results(step, kind, detail)
  values ('1.setup', case when v_rows = 2 then 'PASS' else 'FAIL' end,
          format('wallets=%s balance=1000 each', v_rows));

  -- ═══ 2. both captains tap the same shipment: first wins, second refused ═══
  v_sid := pg_temp.race_shipment(v_rider, v_price, 'wallet');

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_c1, 'role', 'authenticated')::text, true);
  v_res1 := captain_accept_shipment(v_sid);

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_c2, 'role', 'authenticated')::text, true);
  v_res2 := captain_accept_shipment(v_sid);

  insert into race_results(step, kind, detail)
  values ('2.second_accept_refused',
          case when (v_res1->>'error') is null
                and (v_res2->>'error') = 'shipment_not_available'
               then 'PASS' else 'FAIL' end,
          format('first=%s second=%s',
                 coalesce(v_res1->>'error', 'accepted'),
                 coalesce(v_res2->>'error', 'accepted')));

  -- ═══ 3. the shipment carries exactly one carrier ═══
  select status, carrier_id, assigned_at into v_row from shipments where id = v_sid;
  insert into race_results(step, kind, detail)
  values ('3.single_carrier',
          case when v_row.status = 'assigned' and v_row.carrier_id = v_c1
                and v_row.assigned_at is not null then 'PASS' else 'FAIL' end,
          format('status=%s carrier=%s', v_row.status, v_row.carrier_id));

  -- ═══ 4. the loser paid nothing and left no ledger row ═══
  select balance into v_b1 from wallets where user_id = v_c1;
  select balance into v_b2 from wallets where user_id = v_c2;
  select count(*) into v_rows from transactions where ref = v_sid::text;

  insert into race_results(step, kind, detail)
  values ('4.single_debit',
          case when v_b1 = 1000 - v_price and v_b2 = 1000 and v_rows = 1
               then 'PASS' else 'FAIL' end,
          format('winner=%s loser=%s ledger_rows=%s', v_b1, v_b2, v_rows));

  -- ═══ 5. the loser's only footprint is the refusal itself ═══
  insert into race_results(step, kind, detail)
  values ('5.loser_is_untouched',
          case when not exists (select 1 from transactions
                                 where user_id = v_c2 and ref = v_sid::text)
                and not exists (select 1 from shipments
                                 where carrier_id = v_c2)
               then 'PASS' else 'FAIL' end,
          'no ledger row, no shipment carried by the loser');

  -- ═══ 6. the winner is whoever got there first, not a fixed captain ═══
  v_sid := pg_temp.race_shipment(v_rider, v_price, 'wallet');

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_c2, 'role', 'authenticated')::text, true);
  v_res1 := captain_accept_shipment(v_sid);

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_c1, 'role', 'authenticated')::text, true);
  v_res2 := captain_accept_shipment(v_sid);

  select carrier_id into v_row from shipments where id = v_sid;
  insert into race_results(step, kind, detail)
  values ('6.reversed_order',
          case when (v_res1->>'error') is null
                and (v_res2->>'error') = 'shipment_not_available'
                and v_row.carrier_id = v_c2 then 'PASS' else 'FAIL' end,
          format('first=%s second=%s carrier=%s',
                 coalesce(v_res1->>'error', 'accepted'),
                 coalesce(v_res2->>'error', 'accepted'), v_row.carrier_id));

  -- ═══ 7. repeated taps on an assigned shipment never charge again ═══
  for i in 1..5 loop
    perform set_config('request.jwt.claims',
      json_build_object('sub', case when i % 2 = 1 then v_c2 else v_c1 end,
                        'role', 'authenticated')::text, true);
    v_res1 := captain_accept_shipment(
      (select id from shipments where carrier_id = v_c1 and status = 'assigned'
        order by created_at limit 1));
    if (v_res1->>'error') = 'shipment_not_available' then
      v_taps := v_taps + 1;
    end if;
  end loop;

  select count(*) into v_rows from transactions where ref = v_sid::text;
  select balance into v_b1 from wallets where user_id = v_c1;

  insert into race_results(step, kind, detail)
  values ('7.repeat_taps',
          case when v_taps = 5 and v_rows = 1 and v_b1 = 1000 - v_price
               then 'PASS' else 'FAIL' end,
          format('refused=%s/5 ledger_rows=%s winner=%s', v_taps, v_rows, v_b1));

  -- ═══ 8. COD: the race costs nothing and still assigns once ═══
  v_sid := pg_temp.race_shipment(v_rider, v_price, 'cod');
  select balance into v_p1 from wallets where user_id = v_c1;
  select balance into v_p2 from wallets where user_id = v_c2;

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_c1, 'role', 'authenticated')::text, true);
  v_res1 := captain_accept_shipment(v_sid);

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_c2, 'role', 'authenticated')::text, true);
  v_res2 := captain_accept_shipment(v_sid);
  select balance into v_b2 from wallets where user_id = v_c2;

  select status, payment_status, carrier_id, payment_deadline
    into v_row from shipments where id = v_sid;

  insert into race_results(step, kind, detail)
  values ('8.cod_race',
          case when (v_res1->>'error') is null
                and (v_res2->>'error') = 'shipment_not_available'
                and v_row.carrier_id = v_c1
                and v_row.payment_status = 'cod_to_carrier'
                and v_row.payment_deadline is null
                and v_b2 = v_p2
                and (select balance from wallets where user_id = v_c1) = v_p1
               then 'PASS' else 'FAIL' end,
          format('second=%s carrier=%s payment=%s balances=%s/%s (was %s/%s)',
                 coalesce(v_res2->>'error', 'accepted'), v_row.carrier_id,
                 v_row.payment_status,
                 (select balance from wallets where user_id = v_c1), v_b2,
                 v_p1, v_p2));

  -- ═══ 9. grace accept is exclusive too ═══
  update wallets set balance = 0, updated_at = now() where user_id = v_c2;
  v_sid := pg_temp.race_shipment(v_rider, v_price, 'wallet');

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_c2, 'role', 'authenticated')::text, true);
  v_res1 := captain_accept_shipment(v_sid);

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_c1, 'role', 'authenticated')::text, true);
  v_res2 := captain_accept_shipment(v_sid);

  select carrier_id, payment_deadline into v_row from shipments where id = v_sid;
  insert into race_results(step, kind, detail)
  values ('9.grace_race',
          case when (v_res1->>'error') is null
                and (v_row.carrier_id = v_c2)
                and v_row.payment_deadline is not null
                and (v_res2->>'error') = 'shipment_not_available'
               then 'PASS' else 'FAIL' end,
          format('second=%s carrier=%s deadline=%s',
                 coalesce(v_res2->>'error', 'accepted'),
                 v_row.carrier_id, v_row.payment_deadline));

  -- ═══ 10. the deadline sweep leaves an assigned, paid shipment alone ═══
  v_swept := check_shipment_payment_deadlines();
  insert into race_results(step, kind, detail)
  values ('10.sweep_ignores_assigned',
          case when v_swept = 0 then 'PASS' else 'FAIL' end,
          format('swept=%s (expected 0)', v_swept));

  -- ═══ 11. the guard the two races above depend on is really there ═══
  insert into race_results(step, kind, detail)
  values ('11.skip_locked_guard',
          case when pg_get_functiondef(
                      'public.captain_accept_shipment(uuid)'::regprocedure)
                    ~* 'for update skip locked'
               then 'PASS' else 'FAIL' end,
          'accept claims the row with FOR UPDATE SKIP LOCKED');
end $$;

select seq, step, kind, detail from race_results order by seq;

rollback;
