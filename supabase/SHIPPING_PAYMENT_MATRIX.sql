-- ═══════════════════════════════════════════════════════════════════════════
-- SHIPPING_PAYMENT_MATRIX.sql — PHASE 2 · PART 2.5 (payment matrix 3 × 14 = 42)
-- ═══════════════════════════════════════════════════════════════════════════
-- `shipments.payment_channel` has exactly three values (0054/0056):
--   wallet  — the freight is charged to the captain's wallet at acceptance;
--   cod     — the recipient pays the captain on delivery (no wallet movement);
--   prepaid — the sender paid the platform in advance (no wallet movement).
--
-- The same fourteen behaviours are exercised on each channel, so the result is
-- a 42-cell matrix rather than one long happy path:
--
--   1  row created with the channel's own payment_status
--   2  acceptance succeeds
--   3  the shipment is assigned to the accepting captain
--   4  payment_status after acceptance (per channel)
--   5  wallet delta (wallet pays, cod/prepaid never do)
--   6  ledger rows for the shipment (1 for wallet, 0 otherwise)
--   7  amount_due reported to the captain
--   8  no grace deadline on a settled acceptance
--   9  cod_amount set on cod, null elsewhere
--  10  a stale cancel_reason is cleared on acceptance
--  11  the deadline sweep leaves a settled acceptance alone
--  12  a second captain cannot take the same shipment
--  13  a captain with a zero balance: wallet → grace, cod/prepaid → settled
--  14  the timeout loop never touches cod/prepaid (no release, no notification)
--
-- Everything runs inside BEGIN … ROLLBACK; the wallet balances of both test
-- captains are set inside the block and therefore restored by the rollback.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

drop table if exists matrix_results;
create temp table matrix_results (
  seq serial, channel text, case_no int, name text, verdict text, detail text
) on commit drop;

-- One booking per channel, with the payment_status that channel really arrives
-- with: a card booking is already 'paid_to_platform', a COD booking carries the
-- amount the recipient will hand over.
create function pg_temp.pay_shipment(
  p_rider uuid, p_price numeric, p_channel text, p_label text,
  p_reason text default null
) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.shipments (
    rider_id, sender_name, recipient_name,
    pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
    price, payment_channel, payment_method, payment_status, cod_amount, cancel_reason
  ) values (
    p_rider, p_label, 'Matrix Recipient',
    30.04, 31.23, p_label || ' pickup', 29.96, 31.26, p_label || ' drop',
    p_price, p_channel,
    case p_channel when 'cod' then 'cash' when 'prepaid' then 'visa' else 'wallet' end,
    case p_channel when 'cod' then 'cod_to_carrier'
                   when 'prepaid' then 'paid_to_platform'
                   else 'pending' end,
    case p_channel when 'cod' then p_price else null end,
    p_reason
  ) returning id into v_id;
  return v_id;
end $$;

do $$
declare
  v_rider uuid := '95f920d7-e480-0873-46c5-64920fe5a4cb';
  v_c1    uuid := '827840aa-385d-aed3-0954-7e095687ca8e';  -- Test Captain
  v_c2    uuid := '1327a9db-a7a5-4bd5-9394-95b650ae6670';  -- second captain

  v_ch      text;
  v_no      int;
  v_sid     uuid;
  v_sid_b   uuid;
  v_res     jsonb;
  v_res2    jsonb;
  v_row     record;
  v_b0      numeric(12,2);
  v_b1      numeric(12,2);
  v_rows    int;
  v_swept   int;
  v_notif   int;

  v_price   numeric := 100;
  v_grace   int;

  -- expectations, filled per channel at the top of each iteration
  v_exp_status   text;
  v_exp_delta    numeric;
  v_exp_ledger   int;
  v_exp_cod      numeric;
  v_broke_status text;
  v_broke_grace  boolean;
begin
  select coalesce((value #>> '{}')::int, 30) into v_grace
    from app_settings where key = 'shipment_payment_grace_minutes';
  v_grace := coalesce(v_grace, 30);

  foreach v_ch in array array['wallet', 'cod', 'prepaid'] loop
    v_exp_status := case v_ch when 'cod' then 'cod_to_carrier' else 'paid_to_platform' end;
    v_exp_delta  := case v_ch when 'wallet' then -v_price else 0 end;
    v_exp_ledger := case v_ch when 'wallet' then 1 else 0 end;
    v_exp_cod    := case v_ch when 'cod' then v_price else null end;
    -- zero-balance captain: only the wallet channel needs the grace window, and
    -- that window is the one place where payment_status really is 'pending'.
    v_broke_status := case v_ch when 'wallet' then 'pending' else v_exp_status end;
    v_broke_grace  := (v_ch = 'wallet');
    v_no := 0;

    -- a clean, funded pair of captains for the whole column
    insert into wallets (user_id, balance) values (v_c1, 1000)
      on conflict (user_id) do update set balance = 1000, updated_at = now();
    insert into wallets (user_id, balance) values (v_c2, 1000)
      on conflict (user_id) do update set balance = 1000, updated_at = now();

    perform set_config('request.jwt.claims',
      json_build_object('sub', v_c1, 'role', 'authenticated')::text, true);

    -- ═══ 1. the booking arrives with the channel's own payment state ═══
    v_sid := pg_temp.pay_shipment(v_rider, v_price, v_ch, 'Matrix ' || v_ch);
    select payment_channel, payment_status, cod_amount into v_row
      from shipments where id = v_sid;
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'created_state',
            case when v_row.payment_channel = v_ch
                  and v_row.payment_status = case v_ch when 'cod' then 'cod_to_carrier'
                                                       when 'prepaid' then 'paid_to_platform'
                                                       else 'pending' end
                  and v_row.cod_amount is not distinct from v_exp_cod
                 then 'PASS' else 'FAIL' end,
            format('channel=%s payment=%s cod_amount=%s',
                   v_row.payment_channel, v_row.payment_status, v_row.cod_amount));

    -- ═══ 2. acceptance succeeds ═══
    select balance into v_b0 from wallets where user_id = v_c1;
    v_res := captain_accept_shipment(v_sid);
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'accept_ok',
            case when (v_res->>'error') is null and (v_res->>'success')::boolean
                 then 'PASS' else 'FAIL' end,
            coalesce('error=' || (v_res->>'error'), 'success=true'));

    -- ═══ 3. assigned to the accepting captain ═══
    select status, carrier_id, assigned_at, payment_status, payment_deadline,
           cod_amount, cancel_reason
      into v_row from shipments where id = v_sid;
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'assigned',
            case when v_row.status = 'assigned' and v_row.carrier_id = v_c1
                  and v_row.assigned_at is not null then 'PASS' else 'FAIL' end,
            format('status=%s carrier=%s', v_row.status, v_row.carrier_id));

    -- ═══ 4. payment_status the channel settles to ═══
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'payment_status',
            case when v_row.payment_status = v_exp_status then 'PASS' else 'FAIL' end,
            format('payment_status=%s expected=%s', v_row.payment_status, v_exp_status));

    -- ═══ 5. wallet delta (only the wallet channel moves money) ═══
    select balance into v_b1 from wallets where user_id = v_c1;
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'wallet_delta',
            case when v_b1 - v_b0 = v_exp_delta then 'PASS' else 'FAIL' end,
            format('before=%s after=%s delta=%s expected=%s',
                   v_b0, v_b1, v_b1 - v_b0, v_exp_delta));

    -- ═══ 6. ledger rows for this shipment ═══
    select count(*) into v_rows from transactions where ref = v_sid::text;
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'ledger_rows',
            case when v_rows = v_exp_ledger
                  and (v_ch <> 'wallet' or exists (
                        select 1 from transactions
                         where ref = v_sid::text and user_id = v_c1
                           and type = 'adjustment' and status = 'completed'
                           and amount = -v_price))
                 then 'PASS' else 'FAIL' end,
            format('rows=%s expected=%s%s', v_rows, v_exp_ledger,
                   case when v_ch = 'wallet' then ' (adjustment/-' || v_price || '/completed)'
                        else ' (no money moved)' end));

    -- ═══ 7. amount_due reported back ═══
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'amount_due',
            case when (v_res->>'amount_due')::numeric = 0 then 'PASS' else 'FAIL' end,
            format('amount_due=%s expected=0', v_res->>'amount_due'));

    -- ═══ 8. no grace deadline on a settled acceptance ═══
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'no_deadline',
            case when v_row.payment_deadline is null then 'PASS' else 'FAIL' end,
            format('deadline=%s expected=null', v_row.payment_deadline));

    -- ═══ 9. cod_amount goes with the cod channel only ═══
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'cod_amount',
            case when v_row.cod_amount is not distinct from v_exp_cod
                 then 'PASS' else 'FAIL' end,
            format('cod_amount=%s expected=%s', v_row.cod_amount, v_exp_cod));

    -- ═══ 10. a stale timeout reason is cleared by the new acceptance ═══
    v_sid_b := pg_temp.pay_shipment(v_rider, v_price, v_ch, 'Matrix stale ' || v_ch,
                                    'payment_timeout');
    v_res2 := captain_accept_shipment(v_sid_b);
    select cancel_reason, payment_status into v_row from shipments where id = v_sid_b;
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'cancel_reason_cleared',
            case when (v_res2->>'error') is null and v_row.cancel_reason is null
                 then 'PASS' else 'FAIL' end,
            format('error=%s cancel_reason=%s', v_res2->>'error', v_row.cancel_reason));

    -- ═══ 11. the sweep leaves settled acceptances alone ═══
    v_swept := check_shipment_payment_deadlines();
    select status, carrier_id, payment_status into v_row from shipments where id = v_sid;
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'sweep_ignores_settled',
            case when v_swept = 0 and v_row.status = 'assigned'
                  and v_row.carrier_id = v_c1 then 'PASS' else 'FAIL' end,
            format('swept=%s status=%s carrier=%s',
                   v_swept, v_row.status, v_row.carrier_id));

    -- ═══ 12. the other captain cannot take it any more ═══
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_c2, 'role', 'authenticated')::text, true);
    v_res2 := captain_accept_shipment(v_sid);
    select carrier_id into v_row from shipments where id = v_sid;
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_c1, 'role', 'authenticated')::text, true);
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'second_captain_refused',
            case when (v_res2->>'error') = 'shipment_not_available'
                  and v_row.carrier_id = v_c1 then 'PASS' else 'FAIL' end,
            format('second=%s carrier=%s',
                   coalesce(v_res2->>'error', 'accepted'), v_row.carrier_id));

    -- ═══ 13. a captain with a zero balance ═══
    --      wallet: accepted into the grace window (no debit, deadline set);
    --      cod/prepaid: settled immediately, the captain owes nothing.
    update wallets set balance = 0, updated_at = now() where user_id = v_c1;
    v_sid_b := pg_temp.pay_shipment(v_rider, v_price, v_ch, 'Matrix broke ' || v_ch);
    v_res2 := captain_accept_shipment(v_sid_b);
    select payment_status, payment_deadline, carrier_id, cod_amount into v_row
      from shipments where id = v_sid_b;
    select count(*) into v_rows from transactions
     where ref = v_sid_b::text and user_id = v_c1;
    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'zero_balance_accept',
            case when (v_res2->>'error') is null
                  and v_row.payment_status = v_broke_status
                  and v_row.carrier_id = v_c1
                  and v_rows = 0
                  and (case when v_broke_grace
                            then v_row.payment_deadline = now() + make_interval(mins => v_grace)
                            else v_row.payment_deadline is null end)
                 then 'PASS' else 'FAIL' end,
            format('error=%s payment=%s deadline=%s ledger=%s expected=%s/deadline_%s',
                   v_res2->>'error', v_row.payment_status, v_row.payment_deadline,
                   v_rows, v_broke_status,
                   case when v_broke_grace then 'set' else 'null' end));

    -- ═══ 14. the timeout loop only ever touches the grace window ═══
    --      For the wallet column the broken acceptance above is pushed past its
    --      deadline and must come back to the auction; cod/prepaid shipments
    --      have no deadline, so the same sweep must leave them assigned.
    if v_broke_grace then
      update shipments set payment_deadline = now() - interval '1 minute'
       where id = v_sid_b;
    end if;

    v_swept := check_shipment_payment_deadlines();
    select status, carrier_id, payment_status, cancel_reason into v_row
      from shipments where id = v_sid_b;
    select count(*) into v_notif from notifications
     where user_id = v_c1 and payload->>'kind' = 'shipment_payment_timeout'
       and payload->>'shipment_id' = v_sid_b::text;

    v_no := v_no + 1;
    insert into matrix_results(channel, case_no, name, verdict, detail)
    values (v_ch, v_no, 'timeout_loop_scope',
            case when (case when v_broke_grace
                             then v_swept = 1 and v_row.status = 'pending'
                                  and v_row.carrier_id is null
                                  and v_row.cancel_reason = 'payment_timeout'
                                  and v_notif = 1
                             else v_swept = 0 and v_row.status = 'assigned'
                                  and v_row.carrier_id = v_c1 and v_notif = 0 end)
                  then 'PASS' else 'FAIL' end,
            format('swept=%s status=%s carrier=%s reason=%s notif=%s (mode=%s)',
                   v_swept, v_row.status, v_row.carrier_id, v_row.cancel_reason,
                   v_notif, case when v_broke_grace then 'grace' else 'settled' end));
  end loop;
end $$;

select channel, case_no, name, verdict, detail
  from matrix_results
union all
select 'TOTAL',
       count(*),
       format('%s pass / %s fail / %s cells',
              count(*) filter (where verdict = 'PASS'),
              count(*) filter (where verdict = 'FAIL'),
              count(*)),
       case when count(*) filter (where verdict = 'FAIL') = 0 then 'PASS' else 'FAIL' end,
       ''
  from matrix_results
 order by 1, 2;

rollback;
