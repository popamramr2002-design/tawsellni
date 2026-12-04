-- ═══════════════════════════════════════════════════════════════════════════
-- SHIPPING_WALLET_E2E.sql — PHASE 2 · PART 2.1 (wallet payment channel)
-- ═══════════════════════════════════════════════════════════════════════════
-- Runs entirely inside BEGIN … ROLLBACK: the seeded captain balance, the
-- shipment, the wallet debit and the ledger row are all discarded.
--
-- Prereqs: migrations through 0059 applied (shipments + the four shipping RPCs).
-- The captain balance is seeded to 1000 inside the transaction because the DB
-- currently holds 0.00 and captain_accept_shipment grants a grace window (rather
-- than debiting) when balance < price.
--
-- Run: Supabase Dashboard → SQL Editor, or POST the file to the Management API.
-- Read: every row kind must be PASS; WARN rows are informational, not failures.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

drop table if exists ship_results;
create temp table ship_results (
  seq    serial,
  step   text,
  kind   text,   -- PASS | FAIL | WARN
  detail text
) on commit drop;

do $$
declare
  v_rider   uuid := '95f920d7-e480-0873-46c5-64920fe5a4cb';
  v_captain uuid := '827840aa-385d-aed3-0954-7e095687ca8e';

  v_captain_before numeric;
  v_captain_after  numeric;
  v_shipment_id    uuid;
  v_result         jsonb;

  v_price             numeric := 100;
  v_platform_fee_pct  numeric;
  v_commission_expected numeric;
  v_debit             numeric;
begin
  -- ═══ SETUP: seed captain wallet inside the rollback ═══
  update wallets set balance = 1000, updated_at = now() where user_id = v_captain;

  select (value #>> '{}')::numeric into v_platform_fee_pct
    from app_settings where key = 'shipment_platform_fee_percent';
  v_commission_expected := round(v_price * v_platform_fee_pct / 100, 2);

  select balance into v_captain_before from wallets where user_id = v_captain;
  insert into ship_results(step, kind, detail)
  values ('setup.seed', 'PASS',
          format('captain seeded: %s EGP; platform fee %s%% = %s EGP',
                 v_captain_before, v_platform_fee_pct, v_commission_expected));

  -- ═══ 1. Rider creates a wallet-channel shipment ═══
  insert into shipments (
    rider_id, sender_name, sender_phone,
    recipient_name, recipient_phone,
    pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address,
    price, status, payment_channel, payment_method, payment_status
  ) values (
    v_rider, 'Sender Wallet', '+20100000010',
    'Recipient Wallet', '+20100000020',
    30.04, 31.23, 'wallet test pickup',
    29.96, 31.26, 'wallet test drop',
    v_price, 'pending', 'wallet', 'wallet', 'pending'
  ) returning id into v_shipment_id;

  insert into ship_results(step, kind, detail)
  values ('1.create_shipment', 'PASS', 'shipment ' || v_shipment_id);

  -- ═══ 2. Captain accepts ═══
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_captain, 'role', 'authenticated')::text, true);

  v_result := captain_accept_shipment(v_shipment_id);

  if (v_result->>'error') is not null then
    insert into ship_results(step, kind, detail)
    values ('2.accept', 'FAIL', 'error=' || (v_result->>'error'));
  else
    insert into ship_results(step, kind, detail)
    values ('2.accept', 'PASS', 'result=' || v_result::text);
  end if;

  -- ═══ 3. Wallet debit ═══
  select balance into v_captain_after from wallets where user_id = v_captain;
  v_debit := v_captain_before - v_captain_after;

  if v_captain_after < v_captain_before and v_debit = v_price then
    insert into ship_results(step, kind, detail)
    values ('3.wallet_debit', 'PASS',
            format('before=%s after=%s debit=%s (expected %s)',
                   v_captain_before, v_captain_after, v_debit, v_price));
  else
    insert into ship_results(step, kind, detail)
    values ('3.wallet_debit', 'FAIL',
            format('before=%s after=%s debit=%s (expected %s)',
                   v_captain_before, v_captain_after, v_debit, v_price));
  end if;

  -- ═══ 4. Status ═══
  if (select status from shipments where id = v_shipment_id) = 'assigned' then
    insert into ship_results(step, kind, detail) values ('4.status', 'PASS', 'assigned');
  else
    insert into ship_results(step, kind, detail)
    values ('4.status', 'FAIL', coalesce((select status from shipments where id = v_shipment_id), 'NULL'));
  end if;

  -- ═══ 5. payment_status ═══
  if (select payment_status from shipments where id = v_shipment_id) = 'paid_to_platform' then
    insert into ship_results(step, kind, detail) values ('5.payment_status', 'PASS', 'paid_to_platform');
  else
    insert into ship_results(step, kind, detail)
    values ('5.payment_status', 'FAIL', coalesce((select payment_status from shipments where id = v_shipment_id), 'NULL'));
  end if;

  -- ═══ 6. Transaction ledger row ═══
  if exists (
    select 1 from transactions
     where user_id = v_captain
       and type = 'adjustment'
       and ref = v_shipment_id::text
       and amount = -v_price
  ) then
    insert into ship_results(step, kind, detail)
    values ('6.transaction', 'PASS', 'adjustment ' || (-v_price) || ' ref=' || v_shipment_id::text);
  else
    insert into ship_results(step, kind, detail)
    values ('6.transaction', 'FAIL', 'missing adjustment/' || (-v_price) || ' for shipment');
  end if;

  -- ═══ 7. Initial checkpoint (informational — accept does not write one) ═══
  if exists (
    select 1 from shipment_checkpoints
     where shipment_id = v_shipment_id and name = 'pending'
  ) then
    insert into ship_results(step, kind, detail) values ('7.checkpoint', 'PASS', 'pending checkpoint created');
  else
    insert into ship_results(step, kind, detail)
    values ('7.checkpoint', 'WARN', 'no initial checkpoint written by captain_accept_shipment');
  end if;
end $$;

select seq, step, kind, detail from ship_results order by seq;

rollback;
