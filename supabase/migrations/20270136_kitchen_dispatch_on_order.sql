-- 20270136_kitchen_dispatch_on_order.sql — an order dispatches itself
--
-- place_kitchen_order wrote the order and nothing called dispatch_kitchen_order.
-- Measured 2026-12-23: two orders (b96effc8 168.00 at 01:33 UTC, 55131536 218.00
-- at 03:04 UTC) sat pending with request_id null, invisible to every captain.
-- The cron job only escalates dispatches that already exist, so nothing ever
-- created one.
--
-- Why a trigger and not a call at the end of place_kitchen_order: the public
-- dispatch RPC is gated on is_admin() or is_kitchen_member(kitchen), and the
-- caller here is the customer, who is neither. A call would be refused. The
-- trigger also covers every other writer of kitchen_orders — an admin insert, a
-- future path — instead of only the one function we remember to edit.
--
-- The work moves into dispatch_kitchen_order_internal(uuid): the same body with
-- no caller check. dispatch_kitchen_order keeps its signature and its guard and
-- becomes a thin wrapper, so the admin and cook path behaves exactly as before.
-- The trigger calls the internal one.
--
-- A business refusal (no pickup pin, no kitchen_delivery service type) leaves the
-- order pending and does not abort the insert: an order that cannot be delivered
-- is still an order the customer placed, and failing their checkout would be
-- worse than leaving it for the cook to fix.

create or replace function public.dispatch_kitchen_order_internal(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$

declare
  v_order public.kitchen_orders%rowtype;
  v_pickup public.kitchen_pickup%rowtype;
  v_service_type uuid;
  v_request_id uuid;
begin
  select * into v_order from public.kitchen_orders where id = p_order_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;
  if v_order.request_id is not null then
    return jsonb_build_object('error', 'already_dispatched', 'request_id', v_order.request_id);
  end if;
  if v_order.status not in ('pending', 'accepted', 'preparing') then
    return jsonb_build_object('error', 'not_dispatchable', 'status', v_order.status);
  end if;

  select * into v_pickup from public.kitchen_pickup where kitchen_id = v_order.kitchen_id;
  if not found or v_pickup.lat is null or v_pickup.lng is null then
    return jsonb_build_object('error', 'missing_pickup_point');
  end if;

  select id into v_service_type from public.service_types where code = 'kitchen_delivery';
  if v_service_type is null then
    return jsonb_build_object('error', 'missing_service_type');
  end if;

  insert into public.requests (
    rider_id, service_type_id, variant,
    pickup_lat, pickup_lng, pickup_address,
    drop_address, notes,
    suggested_price, rider_price, status
  ) values (
    v_order.user_id, v_service_type, 'kitchen',
    v_pickup.lat, v_pickup.lng, v_pickup.street_address,
    coalesce(v_order.address->>'details', ''), v_order.notes,
    v_order.delivery_fee, v_order.delivery_fee, 'searching'
  ) returning id into v_request_id;

  update public.kitchen_orders
    set request_id = v_request_id,
        status = 'dispatching',
        dispatched_at = now(),
        escalated_at = null
    where id = p_order_id;

  return jsonb_build_object(
    'request_id', v_request_id,
    'status', 'dispatching',
    'price', v_order.delivery_fee,
    'timeout_minutes', public.kitchen_dispatch_timeout_minutes()
  );
end
$$;

revoke all on function public.dispatch_kitchen_order_internal(uuid) from public, anon, authenticated;

create or replace function public.dispatch_kitchen_order(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_kitchen_id uuid;
begin
  select kitchen_id into v_kitchen_id from public.kitchen_orders where id = p_order_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;
  if not (is_admin() or is_kitchen_member(v_kitchen_id)) then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  return public.dispatch_kitchen_order_internal(p_order_id);
end $$;

create or replace function public.trg_kitchen_order_dispatch()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  begin
    perform public.dispatch_kitchen_order_internal(new.id);
  exception when others then
    -- Leave the order pending rather than fail the customer's checkout. The
    -- missing request_id is the signal, and escalate_stale_kitchen_dispatches
    -- is the place that would notice.
    null;
  end;
  return new;
end $$;

revoke all on function public.trg_kitchen_order_dispatch() from public, anon, authenticated;

drop trigger if exists trg_kitchen_order_dispatch on public.kitchen_orders;
create trigger trg_kitchen_order_dispatch
  after insert on public.kitchen_orders
  for each row execute function public.trg_kitchen_order_dispatch();
