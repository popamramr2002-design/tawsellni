-- ═══════════════════════════════════════════════════════════════════════════
-- SHIPPING_NEGATIVE_FLOOR_TEST.sql — migration 0060 verification
-- ═══════════════════════════════════════════════════════════════════════════
-- Proves the admin-controlled floor (app_settings.captain_min_wallet_balance):
--   * above the floor: accepting still works (grace for wallet shipments);
--   * at or below the floor: shipping accept returns wallet_below_limit and
--     ride accept raises WALLET_BELOW_LIMIT;
--   * changing the setting changes the gate (admin control);
--   * topup_required = the amount needed to clear the debt to zero.
-- Everything runs inside BEGIN … ROLLBACK.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

drop table if exists floor_results;
create temp table floor_results (
  seq serial, step text, kind text, detail text
) on commit drop;

do $$
declare
  v_rider   uuid := '95f920d7-e480-0873-46c5-64920fe5a4cb';
  v_captain uuid := '827840aa-385d-aed3-0954-7e095687ca8e';
  v_sid     uuid;
  v_res     jsonb;
  v_floor   numeric;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_captain, 'role', 'authenticated')::text, true);

  -- ── 0. default setting ───────────────────────────────────────────────────
  select (value #>> '{}')::numeric into v_floor
    from app_settings where key = 'captain_min_wallet_balance';
  insert into floor_results(step, kind, detail)
  values ('0.default_setting', case when v_floor = -200 then 'PASS' else 'FAIL' end,
          coalesce(v_floor::text, 'NULL') || ' (expected -200)');

  -- ── 1. above floor: COD accept allowed ───────────────────────────────────
  update wallets set balance = -150, updated_at = now() where user_id = v_captain;
  insert into shipments (
    rider_id, sender_name, recipient_name,
    pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
    price, status, payment_channel, cod_amount, payment_status, payment_method
  ) values (
    v_rider, 'Floor COD', 'R',
    30.04, 31.23, 'p', 29.96, 31.26, 'd',
    100, 'pending', 'cod', 100, 'cod_to_carrier', 'cash'
  ) returning id into v_sid;
  v_res := captain_accept_shipment(v_sid);
  insert into floor_results(step, kind, detail)
  values ('1.cod_above_floor', case when (v_res->>'error') is null then 'PASS' else 'FAIL' end,
          coalesce(v_res->>'error', 'accepted'));

  -- ── 2. above floor: wallet accept -> grace (pending) ─────────────────────
  update wallets set balance = -150, updated_at = now() where user_id = v_captain;
  insert into shipments (
    rider_id, sender_name, recipient_name,
    pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
    price, status, payment_channel, payment_method, payment_status
  ) values (
    v_rider, 'Floor W', 'R',
    30.04, 31.23, 'p', 29.96, 31.26, 'd',
    100, 'pending', 'wallet', 'wallet', 'pending'
  ) returning id into v_sid;
  v_res := captain_accept_shipment(v_sid);
  insert into floor_results(step, kind, detail)
  values ('2.wallet_above_floor_grace',
          case when (v_res->>'error') is null and (v_res->>'payment_status') = 'pending' then 'PASS' else 'FAIL' end,
          coalesce(v_res->>'payment_status', v_res->>'error'));

  -- ── 3. at floor (-200): blocked ──────────────────────────────────────────
  update wallets set balance = -200, updated_at = now() where user_id = v_captain;
  insert into shipments (
    rider_id, sender_name, recipient_name,
    pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
    price, status, payment_channel, cod_amount, payment_status, payment_method
  ) values (
    v_rider, 'Floor At', 'R',
    30.04, 31.23, 'p', 29.96, 31.26, 'd',
    100, 'pending', 'cod', 100, 'cod_to_carrier', 'cash'
  ) returning id into v_sid;
  v_res := captain_accept_shipment(v_sid);
  insert into floor_results(step, kind, detail)
  values ('3.at_floor_blocked',
          case when (v_res->>'error') = 'wallet_below_limit'
                and (v_res->>'topup_required')::numeric = 200 then 'PASS' else 'FAIL' end,
          coalesce(v_res->>'error', 'accepted') || ' topup=' || coalesce(v_res->>'topup_required', '-'));

  -- ── 4. below floor (-250): blocked, topup 250 ────────────────────────────
  update wallets set balance = -250, updated_at = now() where user_id = v_captain;
  insert into shipments (
    rider_id, sender_name, recipient_name,
    pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
    price, status, payment_channel, payment_method, payment_status
  ) values (
    v_rider, 'Floor Below', 'R',
    30.04, 31.23, 'p', 29.96, 31.26, 'd',
    100, 'pending', 'wallet', 'wallet', 'pending'
  ) returning id into v_sid;
  v_res := captain_accept_shipment(v_sid);
  insert into floor_results(step, kind, detail)
  values ('4.below_floor_blocked',
          case when (v_res->>'error') = 'wallet_below_limit'
                and (v_res->>'topup_required')::numeric = 250 then 'PASS' else 'FAIL' end,
          coalesce(v_res->>'error', 'accepted') || ' topup=' || coalesce(v_res->>'topup_required', '-'));

  -- ── 5. admin changes floor to -50 -> -60 blocked ─────────────────────────
  update app_settings set value = '-50'::jsonb, updated_at = now()
    where key = 'captain_min_wallet_balance';
  update wallets set balance = -60, updated_at = now() where user_id = v_captain;
  insert into shipments (
    rider_id, sender_name, recipient_name,
    pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
    price, status, payment_channel, cod_amount, payment_status, payment_method
  ) values (
    v_rider, 'Floor Admin', 'R',
    30.04, 31.23, 'p', 29.96, 31.26, 'd',
    100, 'pending', 'cod', 100, 'cod_to_carrier', 'cash'
  ) returning id into v_sid;
  v_res := captain_accept_shipment(v_sid);
  insert into floor_results(step, kind, detail)
  values ('5.admin_floor_minus50',
          case when (v_res->>'error') = 'wallet_below_limit' then 'PASS' else 'FAIL' end,
          coalesce(v_res->>'error', 'accepted'));

  -- ── 6. admin floor 0 -> -1 blocked, +1 allowed ───────────────────────────
  update app_settings set value = '0'::jsonb, updated_at = now()
    where key = 'captain_min_wallet_balance';
  update wallets set balance = -1, updated_at = now() where user_id = v_captain;
  insert into shipments (
    rider_id, sender_name, recipient_name,
    pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
    price, status, payment_channel, cod_amount, payment_status, payment_method
  ) values (
    v_rider, 'Floor Zero A', 'R',
    30.04, 31.23, 'p', 29.96, 31.26, 'd',
    100, 'pending', 'cod', 100, 'cod_to_carrier', 'cash'
  ) returning id into v_sid;
  v_res := captain_accept_shipment(v_sid);
  insert into floor_results(step, kind, detail)
  values ('6a.floor_zero_block',
          case when (v_res->>'error') = 'wallet_below_limit' then 'PASS' else 'FAIL' end,
          coalesce(v_res->>'error', 'accepted'));

  update wallets set balance = 1, updated_at = now() where user_id = v_captain;
  insert into shipments (
    rider_id, sender_name, recipient_name,
    pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
    price, status, payment_channel, cod_amount, payment_status, payment_method
  ) values (
    v_rider, 'Floor Zero B', 'R',
    30.04, 31.23, 'p', 29.96, 31.26, 'd',
    100, 'pending', 'cod', 100, 'cod_to_carrier', 'cash'
  ) returning id into v_sid;
  v_res := captain_accept_shipment(v_sid);
  insert into floor_results(step, kind, detail)
  values ('6b.floor_zero_allow',
          case when (v_res->>'error') is null then 'PASS' else 'FAIL' end,
          coalesce(v_res->>'error', 'accepted'));

  -- ── 7. ride accept blocked at floor ──────────────────────────────────────
  update app_settings set value = '-200'::jsonb, updated_at = now()
    where key = 'captain_min_wallet_balance';
  update wallets set balance = -200, updated_at = now() where user_id = v_captain;
  begin
    perform captain_accept_request(gen_random_uuid(), 50);
    insert into floor_results(step, kind, detail)
    values ('7.ride_at_floor_blocked', 'FAIL', 'ride accepted unexpectedly');
  exception when others then
    insert into floor_results(step, kind, detail)
    values ('7.ride_at_floor_blocked',
            case when SQLERRM = 'WALLET_BELOW_LIMIT' then 'PASS' else 'FAIL' end,
            SQLERRM);
  end;

  -- ── 8. ride accept passes the gate above floor ───────────────────────────
  update wallets set balance = -150, updated_at = now() where user_id = v_captain;
  begin
    perform captain_accept_request(gen_random_uuid(), 50);
    insert into floor_results(step, kind, detail)
    values ('8.ride_above_floor_gate', 'PASS', 'no gate error');
  exception when others then
    insert into floor_results(step, kind, detail)
    values ('8.ride_above_floor_gate',
            case when SQLERRM = 'REQUEST_NOT_FOUND' then 'PASS' else 'FAIL' end,
            SQLERRM || ' (expected REQUEST_NOT_FOUND = passed gate)');
  end;
end $$;

select seq, step, kind, detail from floor_results order by seq;

rollback;
