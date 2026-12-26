-- 20270330_grocery_dispatch.sql — a «محلك» order dispatches itself
--
-- Measured 2026-12-26 08:34 UTC: grocery_orders c19280b8-8b25-4bef-896c-1f3795ddf2d8
-- (QA rider 77781b16, لبن طازج + عيش بلدي, subtotal 32, delivery 15, total 47,
-- cash) was written by the deployed app straight into grocery_orders, and the
-- requests table still held exactly one row — the cancelled ride from 01:17.
-- Nothing reached a captain: no request, no scope, no price, no accept path.
--
-- The kitchens had the same hole and 20270136 closed it. This is the same shape
-- for the grocery path. The deployed app writes the order itself (no RPC), so a
-- trigger is the only writer-agnostic place: it covers this client, an admin
-- insert, and any later path.
--
-- Three parts:
--   1. market_pickup — where the bag is collected from. There is no such table
--      today and no coordinates anywhere in grocery_orders, so the pickup point
--      has to come from the panel. Seeded with the point the old
--      place_market_order hardcoded (30.0444, 31.2357), so it is no longer a
--      constant in code. Admin-only writes.
--   2. dispatch_grocery_order_internal(uuid) — mirrors dispatch_kitchen_order_
--      internal: refuses politely when it cannot dispatch, never fails the
--      customer's checkout. The request carries the fee the customer actually
--      paid (v_order.delivery_fee) as both suggested_price and rider_price.
--   3. requests_price_from_catalogue() gets one early return for the market
--      service type, the same way it already has one for kitchen_delivery and
--      for market_order_id. Without it the catalogue fare (base 15 + 6.50/km,
--      min 25) overwrites the fee on the order, and the captain is offered a
--      different number than the customer paid.
--
-- Deliberately NOT done here:
--   * the class is stamped from the scope, not hardcoded in the app: the market
--     scope now carries «موتوسكيل» (added and the bus hidden in the panel,
--     2026-12-26) and the request says موتوسكيل so a captain filtering by class
--     sees it. The fee still comes from the order, never from the class.
--   * no coordinates are invented for the drop. The checkout stores the address
--     as text only (address jsonb: label, phone, details, is_default — no lat/lng),
--     so the request goes out with drop_address and a null pin. The app patch that
--     starts sending the point is separate work.
--   * market_order_id is left null on the request: it is a different order table
--     and the link lives on grocery_orders.request_id.

-- 1. Pickup point, panel-owned -------------------------------------------------

create table if not exists public.market_pickup (
  id             boolean primary key default true check (id),
  lat            double precision not null,
  lng            double precision not null,
  street_address text not null,
  updated_at     timestamptz not null default now()
);

insert into public.market_pickup (id, lat, lng, street_address)
values (true, 30.0444, 31.2357, 'فرع محلك - وسط البلد')
on conflict (id) do nothing;

alter table public.market_pickup enable row level security;

drop policy if exists market_pickup_read on public.market_pickup;
create policy market_pickup_read on public.market_pickup
  for select using (true);

drop policy if exists market_pickup_admin on public.market_pickup;
create policy market_pickup_admin on public.market_pickup
  for all using (public.is_admin()) with check (public.is_admin());

grant select on public.market_pickup to anon, authenticated;

-- 2. Columns the dispatch needs on the order --------------------------------

alter table public.grocery_orders
  add column if not exists request_id    uuid,
  add column if not exists dispatched_at timestamptz,
  add column if not exists escalated_at  timestamptz;

create index if not exists grocery_orders_request_id_idx
  on public.grocery_orders (request_id);

-- 3. The dispatch itself -----------------------------------------------------

create or replace function public.dispatch_grocery_order_internal(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order        public.grocery_orders%rowtype;
  v_pickup       public.market_pickup%rowtype;
  v_service_type uuid;
  v_request_id   uuid;
  v_drop_lat     double precision;
  v_drop_lng     double precision;
begin
  select * into v_order from public.grocery_orders where id = p_order_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;
  if v_order.request_id is not null then
    return jsonb_build_object('error', 'already_dispatched', 'request_id', v_order.request_id);
  end if;
  if v_order.status <> 'pending' then
    return jsonb_build_object('error', 'not_dispatchable', 'status', v_order.status);
  end if;
  if coalesce(v_order.delivery_fee, 0) <= 0 then
    return jsonb_build_object('error', 'missing_delivery_fee');
  end if;

  select * into v_pickup from public.market_pickup where id = true;
  if not found then
    return jsonb_build_object('error', 'missing_pickup_point');
  end if;

  select id into v_service_type
    from public.service_types
   where code = 'market' and active;
  if v_service_type is null then
    return jsonb_build_object('error', 'missing_service_type');
  end if;

  -- Present once the checkout starts sending the point; older rows carry text only.
  begin
    v_drop_lat := nullif(v_order.address ->> 'lat', '')::double precision;
    v_drop_lng := nullif(v_order.address ->> 'lng', '')::double precision;
  exception when others then
    v_drop_lat := null;
    v_drop_lng := null;
  end;

  insert into public.requests (
    rider_id, service_type_id, variant,
    pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address, notes,
    suggested_price, rider_price, status, payment_method
  ) values (
    v_order.user_id, v_service_type, 'موتوسكيل',
    v_pickup.lat, v_pickup.lng, v_pickup.street_address,
    v_drop_lat, v_drop_lng, coalesce(v_order.address ->> 'details', ''), v_order.notes,
    v_order.delivery_fee, v_order.delivery_fee, 'searching',
    coalesce(v_order.payment_method, 'cash')
  ) returning id into v_request_id;

  update public.grocery_orders
     set request_id    = v_request_id,
         dispatched_at = now(),
         escalated_at  = null
   where id = p_order_id;

  return jsonb_build_object(
    'request_id', v_request_id,
    'status',     'searching',
    'price',      v_order.delivery_fee
  );
end
$$;

revoke all on function public.dispatch_grocery_order_internal(uuid) from public, anon, authenticated;

create or replace function public.dispatch_grocery_order(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  return public.dispatch_grocery_order_internal(p_order_id);
end $$;

revoke all on function public.dispatch_grocery_order(uuid) from public, anon;
grant execute on function public.dispatch_grocery_order(uuid) to authenticated;

create or replace function public.trg_grocery_order_dispatch()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  begin
    perform public.dispatch_grocery_order_internal(new.id);
  exception when others then
    -- Leave the order pending rather than fail the customer's checkout. The null
    -- request_id is the signal, and dispatch_grocery_order(id) is the retry.
    null;
  end;
  return new;
end $$;

revoke all on function public.trg_grocery_order_dispatch() from public, anon, authenticated;

drop trigger if exists trg_grocery_order_dispatch on public.grocery_orders;
create trigger trg_grocery_order_dispatch
  after insert on public.grocery_orders
  for each row execute function public.trg_grocery_order_dispatch();

-- 4. Keep the fee the customer paid -----------------------------------------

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

  -- A «محلك» delivery carries the fee the customer paid at checkout, written by
  -- dispatch_grocery_order_internal. The catalogue's market fare (base + per_km,
  -- min_fare) is not that number, and overwriting it would offer the captain a
  -- price the customer never agreed to.
  if exists (
    select 1 from public.service_types st
     where st.id = new.service_type_id and st.code = 'market'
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

-- 5. Rollback (run by hand if this has to come out) --------------------------
-- drop trigger if exists trg_grocery_order_dispatch on public.grocery_orders;
-- drop function if exists public.trg_grocery_order_dispatch();
-- drop function if exists public.dispatch_grocery_order(uuid);
-- drop function if exists public.dispatch_grocery_order_internal(uuid);
-- alter table public.grocery_orders
--   drop column if exists request_id,
--   drop column if exists dispatched_at,
--   drop column if exists escalated_at;
-- drop table if exists public.market_pickup;
-- (requests_price_from_catalogue then reverts to 20270137's body.)
