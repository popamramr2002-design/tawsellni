-- 20270168_courier_stages.sql
--
-- The parcel's journey had two holes in it. `captain_pickup_shipment` moved a
-- parcel from `assigned` to `picked_up`, and `captain_deliver_shipment` closed
-- it — but nothing in between. `in_transit` and `out_for_delivery` existed in
-- the check constraint and in the app's model while **no function could write
-- them**, so a recipient watching the tracking screen saw "picked up" and then
-- nothing until the doorbell. That is the owner's complaint in his own words:
-- «القبول والتسليم مش بيحدّثوا الحالة في كل مرحلة».
--
-- This migration adds the two missing steps, and it takes `at_hub` out.
--
-- **Why `at_hub` goes:** a hub is not a status, it is a change of custody —
-- the parcel passes from a courier to a warehouse and later to a different
-- courier. A status field cannot say who holds it or who handed it to whom, so
-- `at_hub` was never the right shape for it, and nothing could reach it anyway.
-- It comes back in the commit that adds the hub, with a custody record beside
-- it, not as a status value.
--
-- The flow after this migration:
--   pending → assigned → picked_up → in_transit → out_for_delivery → delivered
--
-- `returning` is unchanged and sits outside that line: a parcel on its way back
-- waits for the sender, not for the courier.

begin;

-- Rows written before this migration may carry the state that is about to
-- become illegal. They are parcels the courier is carrying, so `in_transit` is
-- the honest value for them, and moving them first is what lets the constraint
-- below be added at all.
update public.shipments
set status = 'in_transit'
where status = 'at_hub';

-- Checkpoints are history and are left alone: a checkpoint is a timestamped
-- fact ("it was at the hub at 14:20"), and rewriting history to fit a new
-- constraint is how a record stops being trustworthy.

alter table public.shipments drop constraint if exists shipments_status_check;

alter table public.shipments
  add constraint shipments_status_check check (
    status in (
      'pending',
      'assigned',
      'picked_up',
      'in_transit',
      'out_for_delivery',
      'returning',
      'delivered',
      'cancelled'
    )
  );

commit;

-- ---------------------------------------------------------------------------
-- 1. The courier says he is moving: assigned → picked_up → in_transit
-- ---------------------------------------------------------------------------
-- Mirrors captain_pickup_shipment (0067) exactly: same guards in the same
-- order, same error names, same idempotent retry. A second pattern for the same
-- job is the thing the next reader gets wrong.

create or replace function public.captain_mark_in_transit(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  if v_shipment.status = 'in_transit' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'status', 'in_transit'
    );
  end if;

  if v_shipment.status <> 'picked_up' then
    return jsonb_build_object('error', 'not_picked_up');
  end if;

  update public.shipments
  set status = 'in_transit'
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'في الطريق', 'in_transit', now());

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'in_transit'
  );
end $$;

comment on function public.captain_mark_in_transit(uuid) is
  'المندوب بيعلن إنه مشي بالشحنة: picked_up → in_transit.';

revoke all on function public.captain_mark_in_transit(uuid) from public;
revoke all on function public.captain_mark_in_transit(uuid) from anon;
grant execute on function public.captain_mark_in_transit(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. …and that he is nearly there: in_transit → out_for_delivery
-- ---------------------------------------------------------------------------

create or replace function public.captain_mark_out_for_delivery(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  if v_shipment.status = 'out_for_delivery' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'status', 'out_for_delivery'
    );
  end if;

  if v_shipment.status <> 'in_transit' then
    return jsonb_build_object('error', 'not_in_transit');
  end if;

  update public.shipments
  set status = 'out_for_delivery'
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'قربت أوصل', 'out_for_delivery', now());

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'out_for_delivery'
  );
end $$;

comment on function public.captain_mark_out_for_delivery(uuid) is
  'المندوب بيعلن إنه قرب يوصّل: in_transit → out_for_delivery.';

revoke all on function public.captain_mark_out_for_delivery(uuid) from public;
revoke all on function public.captain_mark_out_for_delivery(uuid) from anon;
grant execute on function public.captain_mark_out_for_delivery(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. The two closing functions lose the state that no longer exists.
-- Bodies are 0068's, unchanged except the precondition's status list:
-- 'at_hub' came out of it with the constraint. Nothing else moved.
-- ---------------------------------------------------------------------------

create or replace function public.captain_deliver_shipment(
  p_shipment_id uuid,
  p_proof_photo_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  -- Idempotent retry: an already-delivered wallet shipment is a success.
  if v_shipment.status = 'delivered' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'status', 'delivered',
      'idempotent', true
    );
  end if;

  if v_shipment.status in ('cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  -- Pickup must happen before delivery; blocks skipping the picked-up state.
  if v_shipment.status not in ('picked_up', 'in_transit', 'out_for_delivery') then
    return jsonb_build_object('error', 'not_picked_up');
  end if;

  if v_shipment.payment_status = 'cod_to_carrier' then
    return jsonb_build_object('error', 'use_cod_collect');
  end if;

  if v_shipment.payment_status <> 'paid_to_platform' then
    return jsonb_build_object('error', 'not_paid');
  end if;

  update public.shipments set
    status = 'delivered',
    proof_photo_url = coalesce(p_proof_photo_url, proof_photo_url)
  where id = v_shipment.id;

  if not exists (
    select 1 from public.shipment_checkpoints
    where shipment_id = v_shipment.id and status = 'delivered'
  ) then
    insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
    values (v_shipment.id, 'تم التسليم', 'delivered', now());
  end if;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'delivered'
  );
end $$;
create or replace function public.captain_collect_cod(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_shipment public.shipments%rowtype;
  v_fee_percent numeric(5,2);
  v_fee numeric(10,2);
  v_balance numeric(12,2);
  v_cod numeric(10,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_cod_or_not_yours');
  end if;

  -- Idempotent retry: an already-collected COD shipment is a success.
  if v_shipment.status = 'delivered' and v_shipment.payment_status = 'cod_collected' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'cod_collected',
      'cod_amount', v_shipment.cod_amount,
      'platform_fee', v_shipment.platform_fee,
      'idempotent', true
    );
  end if;

  if v_shipment.payment_status <> 'cod_to_carrier' then
    return jsonb_build_object('error', 'not_cod_or_not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  -- Pickup must happen before delivery.
  if v_shipment.status not in ('picked_up', 'in_transit', 'out_for_delivery') then
    return jsonb_build_object('error', 'not_picked_up');
  end if;

  select coalesce((value #>> '{}')::numeric, 15) into v_fee_percent
  from public.app_settings where key = 'shipment_platform_fee_percent';
  v_fee_percent := coalesce(v_fee_percent, 15);

  v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
  v_fee := round(v_cod * v_fee_percent / 100, 2);

  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  update public.wallets
  set balance = balance - v_fee, updated_at = now()
  where user_id = v_captain_id
  returning balance into v_balance;

  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_captain_id,
    'commission',
    -v_fee,
    'completed',
    v_shipment.id::text,
    'عمولة منصة على شحنة COD #' || left(v_shipment.id::text, 8)
  );

  update public.shipments set
    status = 'delivered',
    payment_status = 'cod_collected',
    platform_fee = v_fee,
    cod_amount = v_cod,
    cod_collected_at = now()
  where id = v_shipment.id;

  if not exists (
    select 1 from public.shipment_checkpoints
    where shipment_id = v_shipment.id and status = 'delivered'
  ) then
    insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
    values (v_shipment.id, 'تم التسليم', 'delivered', now());
  end if;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'cod_collected',
    'cod_amount', v_cod,
    'platform_fee', v_fee,
    'wallet_balance', v_balance
  );
end $$;
-- ---------------------------------------------------------------------------
-- 4. Pickup takes a parcel that is his, not one that is nobody's.
-- The guard used to accept 'pending' as well as 'assigned'; 'pending' means
-- no carrier yet, so a row in that state is not his to pick up whatever its
-- carrier_id column happens to say. 'assigned' only, and the error name is
-- the same one the function already returned.
-- ---------------------------------------------------------------------------

create or replace function public.captain_pickup_shipment(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  if v_shipment.status = 'picked_up' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'status', 'picked_up'
    );
  end if;

  if v_shipment.status <> 'assigned' then
    return jsonb_build_object('error', 'invalid_status');
  end if;

  update public.shipments
  set status = 'picked_up'
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'تم استلام الشحنة', 'picked_up', now());

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'picked_up'
  );
end $$;