-- The delivery fee of a طازة order is the fee of the region it is delivered
-- into, not the fee of whichever region happens to sit first in the list.
--
-- Both the app and the server read the first active region
-- (`zones.first.deliveryFee` in `cartTotalsProvider`, `limit 1` here), so every
-- order in the country was charged the fee of the first row — 15 — including
-- the regions the panel prices at 18 and 20. A customer in المعادي was
-- undercharged 5 on every order. The matcher that gets this right already
-- existed in the app (`MarketZones.zoneFor`: the covering region, closest
-- centre wins) and was only ever used to decide whether طازة was available,
-- never to price.
--
-- This is the zone fee, not a distance fee. A per-kilometre price still needs
-- the owner's three numbers and is not decided here.

-- Straight-line kilometres between two points. Haversine, no extension, no
-- paid directions call: a delivery fee does not need road distance, and this
-- costs nothing per order.
create or replace function public.geo_km(
  p_lat1 double precision,
  p_lng1 double precision,
  p_lat2 double precision,
  p_lng2 double precision
) returns double precision
language sql immutable parallel safe as $$
  select 6371.0088 * 2 * asin(sqrt(
    power(sin(radians(p_lat2 - p_lat1) / 2), 2)
    + cos(radians(p_lat1)) * cos(radians(p_lat2))
      * power(sin(radians(p_lng2 - p_lng1) / 2), 2)
  ));
$$;

grant execute on function public.geo_km(double precision, double precision, double precision, double precision) to authenticated;

-- The fee of the region that covers the point, or — when no point was given,
-- or the point falls outside every region — the fee of the first active region,
-- which is what this function returned before it took a point. Keeping that
-- fallback means an order the app already accepted is never refused here for a
-- fee reason; the app refuses points outside the regions at checkout.
--
-- The zero-argument version is dropped rather than overloaded: with defaults on
-- both parameters, `grocery_delivery_fee()` would match two functions and
-- PostgreSQL would refuse the call as ambiguous.
drop function if exists public.grocery_delivery_fee();

create or replace function public.grocery_delivery_fee(
  p_lat double precision default null,
  p_lng double precision default null
) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare
  v_value jsonb;
  v_zones jsonb;
  v_fee numeric;
begin
  select value into v_value from public.app_settings where key = 'market_zones';
  if v_value is null then
    return 15;
  end if;
  v_zones := case
    when jsonb_typeof(v_value) = 'array' then v_value
    else coalesce(v_value -> 'zones', '[]'::jsonb)
  end;

  if p_lat is not null and p_lng is not null then
    select nullif(z ->> 'delivery_fee', '')::numeric into v_fee
      from jsonb_array_elements(v_zones) z
     where coalesce((z ->> 'active')::boolean, true)
       and (z ->> 'lat') ~ '^-?[0-9]+(\.[0-9]+)?$'
       and (z ->> 'lng') ~ '^-?[0-9]+(\.[0-9]+)?$'
       and public.geo_km(
             p_lat, p_lng,
             (z ->> 'lat')::double precision,
             (z ->> 'lng')::double precision
           ) <= coalesce(nullif(z ->> 'radius_km', '')::double precision, 4)
     order by public.geo_km(
                p_lat, p_lng,
                (z ->> 'lat')::double precision,
                (z ->> 'lng')::double precision)
     limit 1;
    if v_fee is not null then
      return v_fee;
    end if;
  end if;

  select nullif(z ->> 'delivery_fee', '')::numeric into v_fee
    from jsonb_array_elements(v_zones) z
   where coalesce((z ->> 'active')::boolean, true)
   limit 1;
  return coalesce(v_fee, 15);
exception when others then
  return 15;
end $$;

grant execute on function public.grocery_delivery_fee(double precision, double precision) to authenticated;

-- `place_grocery_order`, now pricing from the covering region. The body is the
-- one decided from 20270124 with one line changed; nothing else about the
-- receipt moves.
create or replace function public.place_grocery_order(
  p_items jsonb,
  p_address jsonb,
  p_payment_method text,
  p_delivery_slot text default null,
  p_coupon_code text default null,
  p_idempotency_key text default null,
  p_scheduled_at timestamptz default null,
  p_notes text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_subtotal numeric := 0;
  v_delivery_fee numeric;
  v_service_fee numeric;
  v_lat double precision;
  v_lng double precision;
  v_discount numeric := 0;
  v_total numeric;
  v_order_id uuid;
  v_item jsonb;
  v_product_price numeric;
  v_coupon_result jsonb;
  v_existing jsonb;
  v_items_count int := 0;
  v_method_active boolean;
begin
  if v_user_id is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;

  if p_address is null or jsonb_typeof(p_address) <> 'object' then
    return jsonb_build_object('error', 'missing_address');
  end if;

  -- Where this order is going. The address carries the pin the rider picked
  -- (`GroceryAddress.toMap` writes `lat`/`lng` when there is one); an address
  -- saved without a pin leaves both null and the fee falls back below. The
  -- regex guard is there because a jsonb value can be any type, and a bad
  -- string must not abort an order the app already accepted.
  if (p_address ->> 'lat') ~ '^-?[0-9]+(\.[0-9]+)?$' then
    v_lat := (p_address ->> 'lat')::double precision;
  end if;
  if (p_address ->> 'lng') ~ '^-?[0-9]+(\.[0-9]+)?$' then
    v_lng := (p_address ->> 'lng')::double precision;
  end if;

  -- Legacy spellings reach the same catalogue row: 0014 wrote `card`, the
  -- pre-0028 wallet card wrote `vodafone_cash` / `etisalat_cash`.
  p_payment_method := public.normalize_payment_method(p_payment_method);

  -- The catalogue is `payment_methods` (0028); the admin owns `active`.
  if p_payment_method is null then
    return jsonb_build_object('error', 'invalid_payment_method');
  end if;

  select active into v_method_active
    from public.payment_methods
   where code = p_payment_method;

  if v_method_active is null or v_method_active is false then
    return jsonb_build_object('error', 'invalid_payment_method',
                              'payment_method', p_payment_method);
  end if;

  -- Idempotency check (cached for 24h by 0045).
  if p_idempotency_key is not null and p_idempotency_key <> '' then
    select response into v_existing
      from public.idempotency_keys
      where key = p_idempotency_key and user_id = v_user_id;
    if found then
      return v_existing;
    end if;
  end if;

  -- 1. Re-price every line from the catalogue; never trust client prices.
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    select price into v_product_price
      from public.grocery_products
      where id = (v_item->>'product_id')::uuid and active = true;
    if v_product_price is null then
      return jsonb_build_object('error', 'product_not_found',
        'product_id', v_item->>'product_id');
    end if;
    v_subtotal := v_subtotal + (v_product_price * coalesce((v_item->>'qty')::int, 0));
    v_items_count := v_items_count + 1;
  end loop;

  if v_subtotal <= 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;

  -- 2. Apply the coupon through the single source of truth.
  if p_coupon_code is not null and p_coupon_code <> '' then
    select to_jsonb(r) into v_coupon_result
      from public.validate_promo(p_coupon_code, v_subtotal, 'grocery') r;
    if coalesce((v_coupon_result->>'valid')::boolean, false) is true then
      v_discount := coalesce((v_coupon_result->>'discount')::numeric, 0);
    else
      return v_coupon_result;
    end if;
  end if;

  -- 3. Fees come from the admin panel, the same rows the cart reads:
  --    the طازة regions (`app_settings.market_zones`) and the platform fee
  --    (`app_settings.service_fee`). The old literals 15 and 3 lived here *and*
  --    in the app, so an admin change reached neither.
  v_delivery_fee := public.grocery_delivery_fee(v_lat, v_lng);
  v_service_fee := public.service_fee_for('grocery', 0);

  -- 4. Total is computed here, not by the client.
  v_total := v_subtotal + v_delivery_fee + v_service_fee - v_discount;

  -- 5. Insert the row with the server-computed receipt.
  insert into public.grocery_orders (
    user_id, items, subtotal, delivery_fee, service_fee, discount, total,
    address, payment_method, slot_label, scheduled_at, notes, coupon_code, status
  ) values (
    v_user_id, p_items, v_subtotal, v_delivery_fee, v_service_fee, v_discount, v_total,
    p_address, p_payment_method, p_delivery_slot, p_scheduled_at, p_notes,
    nullif(trim(p_coupon_code), ''), 'pending'
  ) returning id into v_order_id;

  -- 6. Cache the receipt for idempotent retries.
  if p_idempotency_key is not null and p_idempotency_key <> '' then
    insert into public.idempotency_keys (key, user_id, operation, response)
    values (
      p_idempotency_key, v_user_id, 'place_grocery_order',
      jsonb_build_object(
        'order_id', v_order_id, 'subtotal', v_subtotal,
        'delivery_fee', v_delivery_fee, 'service_fee', v_service_fee,
        'discount', v_discount, 'total', v_total, 'status', 'pending'
      )
    )
    on conflict (key) do nothing;
  end if;

  return jsonb_build_object(
    'order_id', v_order_id,
    'subtotal', v_subtotal,
    'delivery_fee', v_delivery_fee,
    'service_fee', v_service_fee,
    'discount', v_discount,
    'total', v_total,
    'status', 'pending'
  );
end $$;

grant execute on function public.place_grocery_order(
  jsonb, jsonb, text, text, text, text, timestamptz, text
) to authenticated;
revoke execute on function public.place_grocery_order(
  jsonb, jsonb, text, text, text, text, timestamptz, text
) from anon;
