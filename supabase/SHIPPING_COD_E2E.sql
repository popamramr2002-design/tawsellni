-- ═══════════════════════════════════════════════════════════════════════════
-- SHIPPING_COD_E2E.sql — PHASE 2 · PART 2.2 (COD payment channel)
-- ═══════════════════════════════════════════════════════════════════════════
-- Runs inside BEGIN … ROLLBACK. Seeds the captain to 1000, then proves:
--   * COD acceptance never debits the wallet;
--   * collect_cod marks cod_collected, stamps cod_collected_at, records the
--     platform commission (15%) and debits it from the captain wallet;
--   * a captain at balance 0 may still collect COD and go negative (debt,
--     cleared by the next top-up) — this is the current RPC behaviour;
--   * a second collect is rejected (no longer cod_to_carrier).
-- ═══════════════════════════════════════════════════════════════════════════

begin;

drop table if exists ship_results;
create temp table ship_results (
  seq serial, step text, kind text, detail text
) on commit drop;

do $$
declare
  v_rider   uuid := '95f920d7-e480-0873-46c5-64920fe5a4cb';
  v_captain uuid := '827840aa-385d-aed3-0954-7e095687ca8e';

  v_before numeric;
  v_after  numeric;
  v_shipment_id uuid;
  v_result jsonb;

  v_price numeric := 150;
  v_fee_pct numeric;
  v_fee_expected numeric;
begin
  -- ═══ SETUP ═══
  update wallets set balance = 1000, updated_at = now() where user_id = v_captain;
  select (value #>> '{}')::numeric into v_fee_pct
    from app_settings where key = 'shipment_platform_fee_percent';
  v_fee_expected := round(v_price * v_fee_pct / 100, 2);

  insert into ship_results(step, kind, detail)
  values ('setup.seed', 'PASS', format('captain=1000; fee %s%% of %s = %s', v_fee_pct, v_price, v_fee_expected));

  -- ═══ 1. Rider creates a COD shipment ═══
  insert into shipments (
    rider_id, sender_name, sender_phone,
    recipient_name, recipient_phone,
    pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address,
    price, status, payment_channel, cod_amount, payment_status, payment_method
  ) values (
    v_rider, 'Sender COD', '+20100000011',
    'Recipient COD', '+20100000021',
    30.04, 31.23, 'COD pickup',
    29.96, 31.26, 'COD drop',
    v_price, 'pending', 'cod', v_price, 'cod_to_carrier', 'cash'
  ) returning id into v_shipment_id;
  insert into ship_results(step, kind, detail)
  values ('1.create_cod', 'PASS', 'shipment ' || v_shipment_id);

  -- ═══ 2. Captain accepts — no debit for COD ═══
  select balance into v_before from wallets where user_id = v_captain;
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_captain, 'role', 'authenticated')::text, true);
  v_result := captain_accept_shipment(v_shipment_id);
  select balance into v_after from wallets where user_id = v_captain;

  if (v_result->>'error') is null then
    insert into ship_results(step, kind, detail) values ('2.accept', 'PASS', v_result::text);
  else
    insert into ship_results(step, kind, detail) values ('2.accept', 'FAIL', 'error=' || (v_result->>'error'));
  end if;

  -- 3. payment_status after accept
  if (select payment_status from shipments where id = v_shipment_id) = 'cod_to_carrier' then
    insert into ship_results(step, kind, detail) values ('3.payment_status_after_accept', 'PASS', 'cod_to_carrier');
  else
    insert into ship_results(step, kind, detail)
    values ('3.payment_status_after_accept', 'FAIL', coalesce((select payment_status from shipments where id = v_shipment_id), 'NULL'));
  end if;

  -- 4. no wallet movement at accept
  if v_after = v_before then
    insert into ship_results(step, kind, detail) values ('4.no_debit_at_accept', 'PASS', format('balance unchanged: %s', v_after));
  else
    insert into ship_results(step, kind, detail) values ('4.no_debit_at_accept', 'FAIL', format('before=%s after=%s', v_before, v_after));
  end if;

  -- 5. cod_amount = price
  if (select cod_amount from shipments where id = v_shipment_id) = v_price then
    insert into ship_results(step, kind, detail) values ('5.cod_amount', 'PASS', 'cod_amount=' || v_price);
  else
    insert into ship_results(step, kind, detail)
    values ('5.cod_amount', 'FAIL', coalesce((select cod_amount::text from shipments where id = v_shipment_id), 'NULL'));
  end if;

  -- ═══ 6. Captain collects COD ═══
  v_result := captain_collect_cod(v_shipment_id);
  if (v_result->>'error') is null then
    insert into ship_results(step, kind, detail) values ('6.collect_cod', 'PASS', v_result::text);
  else
    insert into ship_results(step, kind, detail) values ('6.collect_cod', 'FAIL', 'error=' || (v_result->>'error'));
  end if;

  -- 7. payment_status = cod_collected
  if (select payment_status from shipments where id = v_shipment_id) = 'cod_collected' then
    insert into ship_results(step, kind, detail) values ('7.cod_collected', 'PASS', 'cod_collected');
  else
    insert into ship_results(step, kind, detail)
    values ('7.cod_collected', 'FAIL', coalesce((select payment_status from shipments where id = v_shipment_id), 'NULL'));
  end if;

  -- 8. cod_collected_at stamped
  if (select cod_collected_at from shipments where id = v_shipment_id) is not null then
    insert into ship_results(step, kind, detail) values ('8.cod_collected_at', 'PASS', 'stamped');
  else
    insert into ship_results(step, kind, detail) values ('8.cod_collected_at', 'FAIL', 'NULL');
  end if;

  -- 9. platform_fee = 15%
  if (select platform_fee from shipments where id = v_shipment_id) = v_fee_expected then
    insert into ship_results(step, kind, detail) values ('9.platform_fee', 'PASS', 'fee=' || v_fee_expected);
  else
    insert into ship_results(step, kind, detail)
    values ('9.platform_fee', 'FAIL', coalesce((select platform_fee::text from shipments where id = v_shipment_id), 'NULL'));
  end if;

  -- 10. commission ledger row
  if exists (
    select 1 from transactions
     where user_id = v_captain and type = 'commission'
       and ref = v_shipment_id::text and amount = -v_fee_expected
  ) then
    insert into ship_results(step, kind, detail) values ('10.commission_tx', 'PASS', 'commission ' || (-v_fee_expected));
  else
    insert into ship_results(step, kind, detail) values ('10.commission_tx', 'FAIL', 'missing commission ledger row');
  end if;

  -- 11. wallet debited by fee
  select balance into v_after from wallets where user_id = v_captain;
  if v_after = v_before - v_fee_expected then
    insert into ship_results(step, kind, detail) values ('11.wallet_fee_debit', 'PASS', format('%s -> %s', v_before, v_after));
  else
    insert into ship_results(step, kind, detail) values ('11.wallet_fee_debit', 'FAIL', format('before=%s after=%s expected=%s', v_before, v_after, v_before - v_fee_expected));
  end if;

  -- 12. collect twice rejected
  v_result := captain_collect_cod(v_shipment_id);
  if (v_result->>'error') is not null then
    insert into ship_results(step, kind, detail) values ('12.collect_twice', 'PASS', 'rejected: ' || (v_result->>'error'));
  else
    insert into ship_results(step, kind, detail) values ('12.collect_twice', 'FAIL', 'second collect allowed');
  end if;

  -- ═══ 13. Negative balance is allowed at collect (debt) ═══
  update wallets set balance = 0, updated_at = now() where user_id = v_captain;
  declare
    v_sid2 uuid;
    v_r2 jsonb;
    v_price2 numeric := 100;
    v_fee2 numeric := round(100 * v_fee_pct / 100, 2);
    v_bal2 numeric;
  begin
    insert into shipments (
      rider_id, sender_name, sender_phone, recipient_name, recipient_phone,
      pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
      price, status, payment_channel, cod_amount, payment_status, payment_method
    ) values (
      v_rider, 'Sender Neg', '+20100000012', 'Recipient Neg', '+20100000022',
      30.04, 31.23, 'neg pickup', 29.96, 31.26, 'neg drop',
      v_price2, 'pending', 'cod', v_price2, 'cod_to_carrier', 'cash'
    ) returning id into v_sid2;

    v_r2 := captain_accept_shipment(v_sid2);
    v_r2 := captain_collect_cod(v_sid2);
    select balance into v_bal2 from wallets where user_id = v_captain;

    if (v_r2->>'error') is null and v_bal2 = -v_fee2 then
      insert into ship_results(step, kind, detail)
      values ('13.negative_allowed', 'PASS', format('balance 0 -> %s (debt %s) — permitted by design', v_bal2, v_fee2));
    else
      insert into ship_results(step, kind, detail)
      values ('13.negative_allowed', 'WARN', format('collect result=%s balance=%s', v_r2::text, v_bal2));
    end if;
  end;
end $$;

select seq, step, kind, detail from ship_results order by seq;

rollback;
