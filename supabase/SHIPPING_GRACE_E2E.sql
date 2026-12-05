-- ═══════════════════════════════════════════════════════════════════════════
-- SHIPPING_GRACE_E2E.sql — PHASE 2 · PART 2.3 (payment grace period)
-- ═══════════════════════════════════════════════════════════════════════════
-- Covers the "accept now, pay within N minutes" path end to end:
--   * balance 0 + wallet shipment  -> accepted with payment_status 'pending',
--     amount_due = price, no wallet debit, no ledger row, deadline = now()+30m;
--   * the sweep does nothing before the deadline;
--   * after the deadline the sweep returns the shipment to the auction, clears
--     the carrier, keeps payment 'pending', sets cancel_reason and notifies;
--   * a second sweep is a no-op (idempotent);
--   * changing shipment_payment_grace_minutes changes the deadline (admin);
--   * re-accepting the swept shipment after a top-up pays it from the wallet.
-- Everything runs inside BEGIN … ROLLBACK.
--
-- Note: now() is the transaction timestamp, so grace_until compares exactly to
-- now() + grace. The lapse is simulated by moving payment_deadline into the past.
-- WARN rows are informational (observed behaviour), not failures.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

drop table if exists grace_results;
create temp table grace_results (
  seq serial, step text, kind text, detail text
) on commit drop;

-- status / payment_status default to 'pending'; payment_method defaults to
-- 'cash', so the wallet channel has to be named explicitly.
create function pg_temp.wallet_shipment(p_rider uuid, p_price numeric, p_label text)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.shipments (
    rider_id, sender_name, recipient_name,
    pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
    price, payment_channel, payment_method
  ) values (
    p_rider, p_label, 'Grace Recipient',
    30.04, 31.23, p_label || ' pickup', 29.96, 31.26, p_label || ' drop',
    p_price, 'wallet', 'wallet'
  ) returning id into v_id;
  return v_id;
end $$;

do $$
declare
  v_rider   uuid := '95f920d7-e480-0873-46c5-64920fe5a4cb';
  v_captain uuid := '827840aa-385d-aed3-0954-7e095687ca8e';

  v_sid      uuid;
  v_res      jsonb;
  v_grace    int;
  v_deadline timestamptz;
  v_swept    int;
  v_rows     int;
  v_row      record;
  v_balance  numeric(12,2);

  v_price numeric := 100;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_captain, 'role', 'authenticated')::text, true);

  select coalesce((value #>> '{}')::int, 30) into v_grace
    from app_settings where key = 'shipment_payment_grace_minutes';

  -- ═══ 1. setup: broke captain, 30-minute grace window ═══
  update wallets set balance = 0, updated_at = now() where user_id = v_captain;
  insert into grace_results(step, kind, detail)
  values ('1.setup', case when v_grace = 30 then 'PASS' else 'FAIL' end,
          format('balance=0, grace_minutes=%s (expected 30)', v_grace));

  -- ═══ 2. accept without funds -> grace, not blocked (0 > -200) ═══
  v_sid := pg_temp.wallet_shipment(v_rider, v_price, 'Grace');
  v_res := captain_accept_shipment(v_sid);

  insert into grace_results(step, kind, detail)
  values ('2.accept',
          case when (v_res->>'error') is null
                and (v_res->>'payment_status') = 'pending'
                and (v_res->>'amount_due')::numeric = v_price
               then 'PASS' else 'FAIL' end,
          coalesce('payment_status=' || (v_res->>'payment_status')
                     || ' amount_due=' || (v_res->>'amount_due'),
                   'error=' || (v_res->>'error')));

  -- ═══ 3. grace handled without charging the wallet ═══
  select balance into v_balance from wallets where user_id = v_captain;
  select count(*) into v_rows from transactions
   where user_id = v_captain and ref = v_sid::text;

  insert into grace_results(step, kind, detail)
  values ('3.no_charge_on_grace',
          case when v_balance = 0 and v_rows = 0 then 'PASS' else 'FAIL' end,
          format('balance=%s ledger_rows=%s (expected 0/0)', v_balance, v_rows));

  -- ═══ 4. shipment row: assigned, pending payment, deadline now()+grace ═══
  select status, payment_status, payment_channel, carrier_id, payment_deadline,
         assigned_at
    into v_row
    from shipments where id = v_sid;

  insert into grace_results(step, kind, detail)
  values ('4.grace_row',
          case when v_row.status = 'assigned'
                and v_row.payment_status = 'pending'
                and v_row.payment_channel = 'wallet'
                and v_row.carrier_id = v_captain
                and v_row.assigned_at is not null
                and v_row.payment_deadline = now() + make_interval(mins => v_grace)
               then 'PASS' else 'FAIL' end,
          format('status=%s payment=%s channel=%s carrier=%s deadline=%s',
                 v_row.status, v_row.payment_status, v_row.payment_channel,
                 v_row.carrier_id, v_row.payment_deadline));

  -- ═══ 5. sweep before the deadline is a no-op ═══
  v_swept := check_shipment_payment_deadlines();
  select status, carrier_id into v_row from shipments where id = v_sid;

  insert into grace_results(step, kind, detail)
  values ('5.sweep_before_deadline',
          case when v_swept = 0 and v_row.status = 'assigned'
                and v_row.carrier_id = v_captain then 'PASS' else 'FAIL' end,
          format('swept=%s status=%s carrier=%s', v_swept, v_row.status, v_row.carrier_id));

  -- ═══ 6. deadline lapses -> sweep returns it to the auction ═══
  update shipments set payment_deadline = now() - interval '1 minute'
   where id = v_sid;

  v_swept := check_shipment_payment_deadlines();
  select status, payment_status, payment_channel, carrier_id, assigned_at,
         payment_deadline, cancel_reason
    into v_row
    from shipments where id = v_sid;

  insert into grace_results(step, kind, detail)
  values ('6.sweep_after_deadline',
          case when v_swept = 1
                and v_row.status = 'pending'
                and v_row.carrier_id is null
                and v_row.assigned_at is null
                and v_row.payment_channel is null
                and v_row.payment_deadline is null
                and v_row.payment_status = 'pending'
                and v_row.cancel_reason = 'payment_timeout'
               then 'PASS' else 'FAIL' end,
          format('swept=%s status=%s carrier=%s channel=%s deadline=%s reason=%s',
                 v_swept, v_row.status, v_row.carrier_id, v_row.payment_channel,
                 v_row.payment_deadline, v_row.cancel_reason));

  -- ═══ 7. the released captain is notified ═══
  select count(*) into v_rows
    from notifications
   where user_id = v_captain
     and payload->>'kind' = 'shipment_payment_timeout'
     and payload->>'shipment_id' = v_sid::text;

  insert into grace_results(step, kind, detail)
  values ('7.timeout_notification',
          case when v_rows = 1 then 'PASS' else 'FAIL' end,
          format('notifications=%s (expected 1)', v_rows));

  -- ═══ 8. second sweep is idempotent ═══
  v_swept := check_shipment_payment_deadlines();
  insert into grace_results(step, kind, detail)
  values ('8.sweep_idempotent', case when v_swept = 0 then 'PASS' else 'FAIL' end,
          format('swept=%s (expected 0)', v_swept));

  -- ═══ 9. admin grace setting drives the next deadline ═══
  update app_settings set value = '60'::jsonb, updated_at = now()
   where key = 'shipment_payment_grace_minutes';

  v_sid := pg_temp.wallet_shipment(v_rider, v_price, 'Grace 60');
  v_res := captain_accept_shipment(v_sid);
  select payment_deadline into v_deadline from shipments where id = v_sid;

  insert into grace_results(step, kind, detail)
  values ('9.admin_grace_60',
          case when (v_res->>'error') is null
                and v_deadline = now() + interval '60 minutes'
               then 'PASS' else 'FAIL' end,
          format('error=%s deadline=%s', v_res->>'error', v_deadline));

  update app_settings set value = '30'::jsonb, updated_at = now()
   where key = 'shipment_payment_grace_minutes';

  -- ═══ 10. re-accept the timed-out shipment after a top-up ═══
  update shipments set payment_deadline = now() - interval '1 minute'
   where id = v_sid;
  v_swept := check_shipment_payment_deadlines();

  update wallets set balance = 1000, updated_at = now() where user_id = v_captain;
  v_res := captain_accept_shipment(v_sid);
  select balance into v_balance from wallets where user_id = v_captain;

  insert into grace_results(step, kind, detail)
  values ('10.reaccept_after_topup',
          case when v_swept = 1
                and (v_res->>'error') is null
                and (v_res->>'payment_status') = 'paid_to_platform'
                and v_balance = 1000 - v_price
               then 'PASS' else 'FAIL' end,
          format('released=%s error=%s payment=%s balance=%s',
                 v_swept, v_res->>'error', v_res->>'payment_status', v_balance));

  -- ═══ 11. paying clears the grace deadline ═══
  select payment_deadline into v_deadline from shipments where id = v_sid;
  insert into grace_results(step, kind, detail)
  values ('11.paid_has_no_deadline',
          case when v_deadline is null then 'PASS' else 'FAIL' end,
          format('deadline=%s (expected null)', v_deadline));

  -- ═══ 12. re-accepted shipment still carries the timeout reason ═══
  select cancel_reason into v_row from shipments where id = v_sid;
  insert into grace_results(step, kind, detail)
  values ('12.stale_cancel_reason',
          case when v_row.cancel_reason is null then 'PASS' else 'WARN' end,
          format('cancel_reason=%s on an assigned shipment', v_row.cancel_reason));

  -- ═══ 13. pending shipments without a deadline are left alone ═══
  perform pg_temp.wallet_shipment(v_rider, v_price, 'Untouched');
  v_swept := check_shipment_payment_deadlines();

  insert into grace_results(step, kind, detail)
  values ('13.no_deadline_untouched',
          case when v_swept = 0 then 'PASS' else 'FAIL' end,
          format('swept=%s (expected 0: no deadline)', v_swept));
end $$;

select seq, step, kind, detail from grace_results order by seq;

rollback;
