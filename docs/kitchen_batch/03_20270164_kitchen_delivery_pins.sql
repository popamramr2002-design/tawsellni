-- الملف 03 من 07
-- إحداثيات المطبخ والعميل على شاشة الكابتن، والمسافة المحسوبة.
--
-- لو ظهر خطأ، وقف هنا وابعتلي الرسالة — متكملش.
-- الملف ده لوحده كامل، ولو شغّلته تاني مش بيعمل حاجة (idempotent).

-- 20270164_kitchen_delivery_pins.sql — the captain's two doors get coordinates
--
-- 20270161 split the order by who is asking and gave the captain two addresses
-- and two numbers. It did not give him the two map pins, so the only thing his
-- screen could do with an address was print it. A captain decides whether to
-- take a run by looking at it, and the two questions he asks looking at it are
-- "how far is the kitchen from me" and "how far is the customer from the
-- kitchen". Neither can be answered from a street name in a city where the
-- landmark is the address.
--
-- This file replaces `kitchen_delivery_view` and adds five keys. Nothing else
-- changes: same caller check, same refusal shape, same fields, same money rule.
--
--   pickup_lat / pickup_lng   from `kitchen_pickup`, the pin the cook dropped
--                             when she applied. Null when she never dropped one.
--   drop_lat / drop_lng       from the address snapshot the customer wrote at
--                             checkout (`kitchen_orders.address`), where the
--                             address book stores its pin. Null when the customer
--                             typed an address without dropping one — which is
--                             allowed, and the screen must not invent a point.
--   distance_km               `requests.distance_km`, the road distance the
--                             delivery was priced on, and only when the
--                             dispatcher actually computed one. `dispatch_kitchen_order`
--                             writes the kitchen's own flat fee and leaves this
--                             column at its default 0, so 0 here means "not
--                             measured", not "zero kilometres". Sending 0 as a
--                             measurement would put «0 كم» on a screen.
--
-- Why the pins belong in this function rather than in the app: the captain can
-- read neither `kitchen_pickup` (no policy for him) nor `kitchens` beyond the
-- card columns (20270159), and `requests` stops being readable by him the moment
-- the request leaves `searching`/`offered`. The function he is already calling
-- is the only place these two pins can be joined for him, and it answers only
-- the captain that delivery is assigned to.
--
-- Verification: this is a syntax check, not an execution. No database is touched
-- by this repository, and a migration here is committed as a file and applied by
-- the database owner.

create or replace function public.kitchen_delivery_view(p_request_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_trip    public.trips%rowtype;
  v_order   public.kitchen_orders%rowtype;
  v_kitchen public.kitchens%rowtype;
  v_pickup  public.kitchen_pickup%rowtype;
  v_request public.requests%rowtype;
  v_stage   text;
  v_pickup_address text;
  v_drop_address   text;
  v_drop_lat       double precision;
  v_drop_lng       double precision;
  v_distance_km    numeric;
begin
  select * into v_trip from public.trips where request_id = p_request_id;
  if not found then
    -- Not assigned yet, or not his: either way there is nothing to show him.
    return jsonb_build_object('error', 'not_assigned');
  end if;

  if not (v_trip.captain_id = auth.uid() or public.is_admin()) then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_order from public.kitchen_orders where request_id = p_request_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;

  select * into v_kitchen from public.kitchens where id = v_order.kitchen_id;
  select * into v_pickup from public.kitchen_pickup where kitchen_id = v_order.kitchen_id;
  select * into v_request from public.requests where id = p_request_id;

  -- Street and landmark together: a home kitchen is found by the landmark, and
  -- `requests.pickup_address` (written at dispatch) carries the street alone.
  v_pickup_address := nullif(
    btrim(concat_ws('، ',
      nullif(btrim(coalesce(v_pickup.street_address, '')), ''),
      nullif(btrim(coalesce(v_pickup.landmark, '')), '')
    )),
    ''
  );

  -- What the customer wrote under the address label, then the label itself.
  v_drop_address := nullif(btrim(coalesce(v_order.address->>'details', '')), '');
  if v_drop_address is null then
    v_drop_address := nullif(btrim(coalesce(v_order.address->>'label', '')), '');
  end if;

  -- The pin, when the address snapshot carries one. A JSON null and a missing
  -- key both answer null, and a string that is not a number answers null too —
  -- this must never raise on an address a customer typed by hand.
  begin
    v_drop_lat := nullif(v_order.address->>'lat', '')::double precision;
    v_drop_lng := nullif(v_order.address->>'lng', '')::double precision;
  exception when others then
    v_drop_lat := null;
    v_drop_lng := null;
  end;

  -- A priced distance, or nothing. See the header: 0 is the column's default,
  -- not a measurement.
  v_distance_km := case
    when coalesce(v_request.distance_km, 0) > 0 then v_request.distance_km
    else null
  end;

  v_stage := case
    when v_order.status = 'cancelled' then 'cancelled'
    when v_trip.completed_at is not null then 'delivered'
    when v_trip.started_at is not null then 'to_customer'
    when v_trip.arrived_at is not null then 'at_kitchen'
    else 'to_kitchen'
  end;

  return jsonb_build_object(
    'order_id', v_order.id,
    'request_id', p_request_id,
    'kitchen_name', v_kitchen.name,
    'pickup_address', coalesce(v_pickup_address, ''),
    -- The cook's number, and the only function that hands it to anyone outside
    -- her kitchen: the man standing at her door is the one person who needs it.
    'kitchen_phone', v_kitchen.phone,
    'customer_name', v_order.customer_name,
    -- The number the customer gave at checkout, in the address snapshot. It is
    -- the number the captain rings at the door; it is not the customer's account
    -- phone, which he has no business holding after the delivery.
    'customer_phone', v_order.address->>'phone',
    'drop_address', coalesce(v_drop_address, ''),
    -- What he collects on a cash order. Not `delivery_fee`, which is only his
    -- fare, and not a subtotal: the customer owes the whole order at the door.
    'total', v_order.total,
    'delivery_fee', v_order.delivery_fee,
    'payment_method', v_order.payment_method,
    'stage', v_stage,
    -- The two doors as points, for the map app and for the two distances.
    'pickup_lat', v_pickup.lat,
    'pickup_lng', v_pickup.lng,
    'drop_lat', v_drop_lat,
    'drop_lng', v_drop_lng,
    'distance_km', v_distance_km
  );
end $$;

revoke all on function public.kitchen_delivery_view(uuid) from public, anon;
grant execute on function public.kitchen_delivery_view(uuid) to authenticated;
