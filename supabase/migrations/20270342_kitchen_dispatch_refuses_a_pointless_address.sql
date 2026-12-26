-- A kitchen order without a pin is not a delivery, and the dispatch says so.
--
-- `20270210` reads the customer's pin out of the order's address snapshot and
-- writes it onto the request — and answers null, deliberately, when the address
-- carries no pin (a hand-typed address must not raise there). Nothing then
-- stopped the insert: the request went out with `drop_address` filled,
-- `drop_lat`/`drop_lng` null and `distance_km` at its default, which is what
-- four of four kitchen requests in production looked like. The captain's card
-- read «بدون وجهة», the distance was 0.0 km, and the destination — the whole
-- point of the order — was missing.
--
-- Two changes, both inside the function that already refuses a missing order, a
-- missing pickup point and a zero delivery fee:
--
--   1. **No pin, no dispatch.** Refused as `{"error": "missing_drop_point"}`, the
--      shape the app already turns into a sentence for the cook, and the order is
--      left untouched in a state she can retry from once the customer adds the
--      pin.
--   2. **The distance is written.** The insert never carried `distance_km`, so it
--      sat at 0.00 even when a pin was present. It is computed here from the two
--      points with the app's 1.3 road factor, so a food kilometre means the same
--      as a ride kilometre.
--
-- `20270293`'s trigger enforces the same rule for any other writer and fills the
-- distance when it is missing; this is the dispatch's own refusal, because a
-- refusal that returns a reason is worth more to the cook than an exception.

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
  v_drop_lat double precision;
  v_drop_lng double precision;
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

  if v_order.delivery_fee is null or v_order.delivery_fee <= 0 then
    return jsonb_build_object('error', 'zero_delivery_fee',
      'hint', 'this order has no delivery fee; set one on the kitchen before dispatching',
      'order_id', p_order_id);
  end if;

  select * into v_pickup from public.kitchen_pickup where kitchen_id = v_order.kitchen_id;
  if not found or v_pickup.lat is null or v_pickup.lng is null then
    return jsonb_build_object('error', 'missing_pickup_point');
  end if;

  select id into v_service_type from public.service_types where code = 'kitchen_delivery';
  if v_service_type is null then
    return jsonb_build_object('error', 'missing_service_type');
  end if;

  -- The customer's pin, when they dropped one. A JSON null, a missing key and a
  -- non-numeric string all answer null — this must never raise on an address
  -- somebody typed by hand.
  begin
    v_drop_lat := nullif(v_order.address->>'lat', '')::double precision;
    v_drop_lng := nullif(v_order.address->>'lng', '')::double precision;
  exception when others then
    v_drop_lat := null;
    v_drop_lng := null;
  end;

  -- A kitchen order is a delivery: the destination is the whole job. An address
  -- snapshot without a pin used to dispatch a request with a null drop point and
  -- a distance of zero, so the captain's card read «بدون وجهة» and 0.0 km on a
  -- real Faisal address. Refused here, in the same shape as the guards above, so
  -- she reads a reason instead of watching a card that goes nowhere — and the
  -- order stays exactly where it was, `pending`/`accepted`/`preparing` with no
  -- `request_id`, so the customer can add the pin and she can press «جاهز — ابعت
  -- كابتن» again. Nothing is stuck and nothing has to be undone.
  if v_drop_lat is null or v_drop_lng is null then
    return jsonb_build_object(
      'error', 'missing_drop_point',
      'order_id', p_order_id,
      'hint', 'the customer''s address carries no map pin; add one and dispatch again'
    );
  end if;

  insert into public.requests (
    rider_id, service_type_id, variant,
    pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address, notes,
    distance_km, suggested_price, rider_price, status
  ) values (
    v_order.user_id, v_service_type, 'kitchen',
    v_pickup.lat, v_pickup.lng, v_pickup.street_address,
    v_drop_lat, v_drop_lng, coalesce(v_order.address->>'details', ''), v_order.notes,
    -- The app's own road factor (GeoMath.roadKm): a food kilometre and a ride
    -- kilometre are the same kind of kilometre. The insert had no distance at
    -- all, so every kitchen request carried 0.00 and the captain's card, his ETA
    -- and any distance-based pay read a zero.
    round((6371 * 2 * asin(sqrt(
      power(sin(radians(v_drop_lat - v_pickup.lat) / 2), 2)
      + cos(radians(v_pickup.lat)) * cos(radians(v_drop_lat))
        * power(sin(radians(v_drop_lng - v_pickup.lng) / 2), 2)
    )) * 1.3)::numeric, 2),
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
end $$;
