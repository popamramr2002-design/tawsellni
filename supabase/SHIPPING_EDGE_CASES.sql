-- ═══════════════════════════════════════════════════════════════════════════
-- SHIPPING_EDGE_CASES.sql — PHASE 2 · PART 2.6 (shipping acceptance edge cases)
-- ═══════════════════════════════════════════════════════════════════════════
-- PART 2.1–2.5 covered the three payment channels on their happy paths and on
-- the paths this project chose to support (grace, sweep, auction race). This
-- file covers what a client can send that is *not* one of those paths — the
-- caller, the role and the shipment row itself are wrong in six different ways:
--
--   EC.01 no session at all, and a shipment id that does not exist
--   EC.02 a signed-in rider, and a signed-in admin (role gate)
--   EC.03 a shipment that is not pending (assigned / cancelled)
--   EC.04 a `pending` row that is already claimed, and a delivered parcel
--   EC.05 a captain with no wallet row at all
--   EC.06 degenerate money: price 0, and a cod booking with no cod_amount
--
-- Every rejection must be a clean JSON error — never an exception, never a
-- write. Each check also asserts the shipment row and the ledger are unchanged,
-- so a refusal that half-applied would fail rather than pass.
--
-- Everything runs inside BEGIN … ROLLBACK.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

drop table if exists edge_results;
create temp table edge_results (
  seq serial, step text, kind text, detail text
) on commit drop;

create function pg_temp.edge_as(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
$$;

-- A booking in whatever state the edge case needs, so the caller can send the
-- function a row that is not the one it is written for.
create function pg_temp.edge_shipment(
  p_rider uuid, p_price numeric, p_channel text, p_status text,
  p_carrier uuid, p_cod numeric, p_label text
) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.shipments (
    rider_id, sender_name, recipient_name,
    pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
    price, payment_channel, payment_method, payment_status, cod_amount,
    status, carrier_id, assigned_at
  ) values (
    p_rider, p_label, 'Edge Recipient',
    30.04, 31.23, p_label || ' pickup', 29.96, 31.26, p_label || ' drop',
    p_price, p_channel, 'wallet',
    case when p_channel = 'cod' then 'cod_to_carrier' else 'pending' end,
    p_cod, p_status, p_carrier,
    case when p_carrier is null then null else now() end
  ) returning id into v_id;
  return v_id;
end $$;

do $$
declare
  v_rider uuid := '95f920d7-e480-0873-46c5-64920fe5a4cb';
  v_c1    uuid := '827840aa-385d-aed3-0954-7e095687ca8e';  -- Test Captain
  v_c2    uuid := '1327a9db-a7a5-4bd5-9394-95b650ae6670';  -- second captain
  v_admin uuid;

  v_sid   uuid;
  v_res   jsonb;
  v_row   record;
  v_rows  int;
  v_bal   numeric(12,2);
  v_count int;

  v_price numeric := 100;
begin
  select id into v_admin from public.users where role = 'admin' order by created_at limit 1;

  update wallets set balance = 1000, updated_at = now() where user_id = v_c1;
  insert into wallets (user_id, balance) values (v_c2, 1000)
    on conflict (user_id) do update set balance = 1000, updated_at = now();

  -- ═══ EC.01 a session that is not a captain session at all ═══
  -- (a) no JWT claims at all
  v_sid := pg_temp.edge_shipment(v_rider, v_price, 'wallet', 'pending', null, null, 'EC01a');
  perform set_config('request.jwt.claims', '', true);
  v_res := captain_accept_shipment(v_sid);
  select status, carrier_id, payment_status into v_row from shipments where id = v_sid;
  select count(*) into v_rows from transactions where ref = v_sid::text;

  insert into edge_results(step, kind, detail)
  values ('EC.01a no session -> unauthenticated',
          case when (v_res->>'error') = 'unauthenticated'
                and v_row.status = 'pending' and v_row.carrier_id is null
                and v_row.payment_status = 'pending' and v_rows = 0
               then 'PASS' else 'FAIL' end,
          format('error=%s status=%s carrier=%s ledger=%s',
                 v_res->>'error', v_row.status, v_row.carrier_id, v_rows));

  -- (b) a real captain asking for a shipment id that does not exist
  perform pg_temp.edge_as(v_c1);
  v_res := captain_accept_shipment(gen_random_uuid());
  insert into edge_results(step, kind, detail)
  values ('EC.01b unknown shipment id -> shipment_not_available',
          case when (v_res->>'error') = 'shipment_not_available'
               then 'PASS' else 'FAIL' end,
          coalesce(v_res->>'error', 'no error'));

  -- ═══ EC.02 the role gate: rider and admin are not captains ═══
  v_sid := pg_temp.edge_shipment(v_rider, v_price, 'wallet', 'pending', null, null, 'EC02r');
  perform pg_temp.edge_as(v_rider);
  v_res := captain_accept_shipment(v_sid);
  select status, carrier_id into v_row from shipments where id = v_sid;
  insert into edge_results(step, kind, detail)
  values ('EC.02a rider session -> not_a_captain',
          case when (v_res->>'error') = 'not_a_captain'
                and v_row.status = 'pending' and v_row.carrier_id is null
               then 'PASS' else 'FAIL' end,
          format('error=%s status=%s carrier=%s',
                 v_res->>'error', v_row.status, v_row.carrier_id));

  perform pg_temp.edge_as(v_admin);
  v_res := captain_accept_shipment(v_sid);
  select status, carrier_id into v_row from shipments where id = v_sid;
  insert into edge_results(step, kind, detail)
  values ('EC.02b admin session -> not_a_captain',
          case when v_admin is not null and (v_res->>'error') = 'not_a_captain'
                and v_row.status = 'pending' and v_row.carrier_id is null
               then 'PASS' else 'FAIL' end,
          format('admin=%s error=%s status=%s',
                 v_admin is not null, coalesce(v_res->>'error', 'none'), v_row.status));

  -- ═══ EC.03 the row is not pending any more ═══
  perform pg_temp.edge_as(v_c1);
  select balance into v_bal from wallets where user_id = v_c1;

  v_sid := pg_temp.edge_shipment(v_rider, v_price, 'wallet', 'assigned', v_c2, null, 'EC03a');
  v_res := captain_accept_shipment(v_sid);
  select status, carrier_id, payment_status into v_row from shipments where id = v_sid;
  select count(*) into v_rows from transactions where ref = v_sid::text;
  insert into edge_results(step, kind, detail)
  values ('EC.03a already assigned -> refused, row kept',
          case when (v_res->>'error') = 'shipment_not_available'
                and v_row.status = 'assigned' and v_row.carrier_id = v_c2
                and v_row.payment_status = 'pending' and v_rows = 0
                and (select balance from wallets where user_id = v_c1) = v_bal
               then 'PASS' else 'FAIL' end,
          format('error=%s status=%s carrier=%s ledger=%s balance=%s',
                 v_res->>'error', v_row.status, v_row.carrier_id, v_rows,
                 (select balance from wallets where user_id = v_c1)));

  v_sid := pg_temp.edge_shipment(v_rider, v_price, 'wallet', 'cancelled', null, null, 'EC03b');
  v_res := captain_accept_shipment(v_sid);
  select status, carrier_id into v_row from shipments where id = v_sid;
  select count(*) into v_rows from transactions where ref = v_sid::text;
  insert into edge_results(step, kind, detail)
  values ('EC.03b cancelled shipment -> refused, never revived',
          case when (v_res->>'error') = 'shipment_not_available'
                and v_row.status = 'cancelled' and v_row.carrier_id is null
                and v_rows = 0 then 'PASS' else 'FAIL' end,
          format('error=%s status=%s carrier=%s ledger=%s',
                 v_res->>'error', v_row.status, v_row.carrier_id, v_rows));

  -- ═══ EC.04 pending but already claimed, and a delivered parcel ═══
  v_sid := pg_temp.edge_shipment(v_rider, v_price, 'wallet', 'pending', v_c2, null, 'EC04a');
  v_res := captain_accept_shipment(v_sid);
  select status, carrier_id into v_row from shipments where id = v_sid;
  select count(*) into v_rows from transactions where ref = v_sid::text;
  insert into edge_results(step, kind, detail)
  values ('EC.04a pending row already claimed -> refused',
          case when (v_res->>'error') = 'shipment_not_available'
                and v_row.carrier_id = v_c2 and v_rows = 0
               then 'PASS' else 'FAIL' end,
          format('error=%s carrier=%s ledger=%s',
                 v_res->>'error', v_row.carrier_id, v_rows));

  v_sid := pg_temp.edge_shipment(v_rider, v_price, 'wallet', 'delivered', v_c2, null, 'EC04b');
  v_res := captain_accept_shipment(v_sid);
  select status, carrier_id into v_row from shipments where id = v_sid;
  insert into edge_results(step, kind, detail)
  values ('EC.04b delivered shipment -> refused',
          case when (v_res->>'error') = 'shipment_not_available'
                and v_row.status = 'delivered' and v_row.carrier_id = v_c2
               then 'PASS' else 'FAIL' end,
          format('error=%s status=%s carrier=%s',
                 v_res->>'error', v_row.status, v_row.carrier_id));

  -- ═══ EC.05 a captain whose wallet row does not exist ═══
  delete from wallets where user_id = v_c2;
  select count(*) into v_count from wallets where user_id = v_c2;
  v_sid := pg_temp.edge_shipment(v_rider, v_price, 'wallet', 'pending', null, null, 'EC05');
  perform pg_temp.edge_as(v_c2);
  v_res := captain_accept_shipment(v_sid);
  select status, carrier_id, payment_status, payment_deadline into v_row
    from shipments where id = v_sid;
  select count(*) into v_rows from wallets where user_id = v_c2;
  insert into edge_results(step, kind, detail)
  values ('EC.05a missing wallet row is created with 0',
          case when v_count = 0 and v_rows = 1
                and (select balance from wallets where user_id = v_c2) = 0
               then 'PASS' else 'FAIL' end,
          format('before=%s after=%s balance=%s', v_count, v_rows,
                 (select balance from wallets where user_id = v_c2)));

  -- 0 > -200, so the acceptance is not blocked: it lands in the grace window.
  insert into edge_results(step, kind, detail)
  values ('EC.05b zero balance is grace, not a crash',
          case when (v_res->>'error') is null
                and v_row.carrier_id = v_c2 and v_row.payment_status = 'pending'
                and v_row.payment_deadline is not null
               then 'PASS' else 'FAIL' end,
          format('error=%s carrier=%s payment=%s deadline=%s',
                 v_res->>'error', v_row.carrier_id, v_row.payment_status,
                 v_row.payment_deadline));

  -- ═══ EC.06 degenerate money ═══
  perform pg_temp.edge_as(v_c1);
  select balance into v_bal from wallets where user_id = v_c1;
  v_sid := pg_temp.edge_shipment(v_rider, 0, 'wallet', 'pending', null, null, 'EC06a');
  v_res := captain_accept_shipment(v_sid);
  select status, carrier_id, payment_status into v_row from shipments where id = v_sid;
  insert into edge_results(step, kind, detail)
  values ('EC.06a price 0 -> accepted, balance untouched',
          case when (v_res->>'error') is null
                and v_row.status = 'assigned' and v_row.carrier_id = v_c1
                and v_row.payment_status = 'paid_to_platform'
                and (select balance from wallets where user_id = v_c1) = v_bal
               then 'PASS' else 'FAIL' end,
          format('error=%s status=%s payment=%s balance=%s (was %s)',
                 v_res->>'error', v_row.status, v_row.payment_status,
                 (select balance from wallets where user_id = v_c1), v_bal));

  -- A COD booking with no amount must never be assigned with a null to collect.
  v_sid := pg_temp.edge_shipment(v_rider, v_price, 'cod', 'pending', null, null, 'EC06b');
  v_res := captain_accept_shipment(v_sid);
  select status, carrier_id, cod_amount, payment_status into v_row
    from shipments where id = v_sid;
  insert into edge_results(step, kind, detail)
  values ('EC.06b cod without cod_amount falls back to price',
          case when (v_res->>'error') is null and v_row.carrier_id = v_c1
                and v_row.cod_amount = v_price
                and v_row.payment_status = 'cod_to_carrier'
               then 'PASS' else 'FAIL' end,
          format('error=%s cod_amount=%s payment=%s',
                 v_res->>'error', v_row.cod_amount, v_row.payment_status));
end $$;

select step, kind, detail
  from edge_results
union all
select format('%s pass / %s fail / %s checks',
              count(*) filter (where kind = 'PASS'),
              count(*) filter (where kind = 'FAIL'), count(*)),
       case when count(*) filter (where kind = 'FAIL') = 0 then 'PASS' else 'FAIL' end,
       ''
  from edge_results
 order by 1;

rollback;
