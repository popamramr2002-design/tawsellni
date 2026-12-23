-- 20270137_kitchen_delivery_price.sql — a kitchen delivery is priced by its kitchen
--
-- After 20270136 the dispatch creates a request, but the request arrived at 0.00:
-- the BEFORE INSERT trigger on requests, trg_requests_price, overwrites
-- suggested_price and rider_price from request_fare(), and request_fare has no
-- fare for service_type kitchen_delivery, so it returned 0 over the fee the
-- dispatch had written.
--
-- Two changes, both in the database:
--   1. requests_price_from_catalogue() returns early for kitchen_delivery, the
--      same way it already does for a market order. The fee lives on the kitchen's
--      own row and on the order; a catalogue rule would be a second place for the
--      same number, and the two would disagree the first time a cook changed hers.
--   2. dispatch_kitchen_order_internal refuses to create a request when the
--      order's delivery_fee is null or zero, and says why. A free delivery to the
--      customer still costs a captain's time; the honest answer is to stop.
--
-- Full function bodies from production, with those two changes.

CREATE OR REPLACE FUNCTION public.requests_price_from_catalogue()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_stops     integer := 0;
  v_catalogue numeric;
  v_min       numeric;
  v_max       numeric;
  v_negotiate boolean;
begin
  -- A market order carries the grocery delivery fee written by place_market_order.
  if new.market_order_id is not null then
    return new;
  end if;

  -- A kitchen delivery carries the fee the kitchen set on its own row, written by
  -- dispatch_kitchen_order. The catalogue has no fare for it: request_fare
  -- returns 0, and computing it here would overwrite the real fee with zero and
  -- offer a captain a delivery for nothing. Same reason as the market order above.
  if exists (
    select 1 from public.service_types st
     where st.id = new.service_type_id and st.code = 'kitchen_delivery'
  ) then
    return new;
  end if;

  if jsonb_typeof(new.stops_json) = 'array' then
    v_stops := jsonb_array_length(new.stops_json);
  end if;

  v_catalogue := public.request_fare(
    p_service      => new.service_type_id,
    p_distance_km  => new.distance_km,
    p_duration_min => new.duration_min,
    p_trip_mode    => new.trip_mode,
    p_extra_stops  => v_stops,
    p_variant      => new.variant,
    p_surge        => 0
  );
  new.suggested_price := v_catalogue;

  v_negotiate := public.negotiation_enabled();
  select b.min_price, b.max_price into v_min, v_max
    from public.negotiation_bounds(v_catalogue) b;

  if v_catalogue <= 0 then
    -- A service row with no fare at all: leave whatever the client sent rather
    -- than zeroing a real price.
    null;
  elsif not v_negotiate or coalesce(new.rider_price, 0) <= 0 then
    new.rider_price := v_catalogue;
  else
    new.rider_price := least(greatest(new.rider_price, v_min), v_max);
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.dispatch_kitchen_order_internal(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$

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

  -- A delivery with no fee is not a job. Stop before the request exists rather
  -- than publish a 0.00 delivery a captain would see and refuse.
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
$function$
