-- What a delivery costs, in one place, for both order paths.
--
-- The owner's rule: inside a region he defines, the region's fixed fee; outside
-- every region, a fee that grows with the distance and the time. He sets فيصل
-- to 25 himself in the panel and that number is what a فيصل order pays; a
-- point nobody drew a region around pays 10 + 5 per km + 0.5 per minute.
--
-- The three numbers are one `app_settings` row, `delivery_pricing`, the same
-- way `service_fees` works, because the panel is where he edits prices:
--
--   {"base":10,"per_km":5,"per_minute":0.5,"avg_kmh":22}
--
-- `avg_kmh` is the fourth number and it is mine, not his: the app already
-- estimates minutes at 22 km/h in Cairo traffic (`GeoMath.estimateMinutes`),
-- and the same estimate has to exist here or the two disagree. It sits in the
-- row so he can change it without a migration.
--
-- A distance measured from a region centre is an approximation, and for طازة it
-- is the only source point there is: there is no store entity to measure from,
-- only the regions. A kitchen order is measured from the kitchen's own pin in
-- `kitchen_pickup`, which is the real door.
--
-- Both orders now store the basis of their fee — which region, or how far and
-- how long — so a fee can be explained after the fact instead of recomputed
-- from a panel that has since changed.

insert into public.app_settings (key, value, value_type, category, label_ar, description_ar, min_value, max_value, is_public)
values (
  'delivery_pricing',
  '{"base":10,"per_km":5,"per_minute":0.5,"avg_kmh":22}'::jsonb,
  'json',
  'pricing',
  'تسعير التوصيل خارج المناطق',
  'الأساس + سعر الكيلومتر + سعر الدقيقة، وخارج كل المناطق فقط. داخل المنطقة يُحسب سعرها الثابت.',
  0,
  100000,
  true
)
on conflict (key) do update set value = excluded.value, updated_at = now();

create or replace function public.delivery_rates()
returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select jsonb_build_object(
       'base',       coalesce(case when value ->> 'base'       ~ '^-?[0-9]+(\.[0-9]+)?$' then (value ->> 'base')::numeric end, 10),
       'per_km',     coalesce(case when value ->> 'per_km'     ~ '^-?[0-9]+(\.[0-9]+)?$' then (value ->> 'per_km')::numeric end, 5),
       'per_minute', coalesce(case when value ->> 'per_minute' ~ '^-?[0-9]+(\.[0-9]+)?$' then (value ->> 'per_minute')::numeric end, 0.5),
       'avg_kmh',    coalesce(case when value ->> 'avg_kmh'    ~ '^-?[0-9]+(\.[0-9]+)?$' then (value ->> 'avg_kmh')::numeric end, 22))
     from public.app_settings where key = 'delivery_pricing'),
    '{"base":10,"per_km":5,"per_minute":0.5,"avg_kmh":22}'::jsonb);
$$;

grant execute on function public.delivery_rates() to authenticated;

create or replace function public.delivery_quote(
  p_lat double precision,
  p_lng double precision,
  p_source_lat double precision default null,
  p_source_lng double precision default null
) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_zones jsonb;
  v_zone_name text;
  v_zone_fee numeric;
  v_src_lat double precision;
  v_src_lng double precision;
  v_km numeric;
  v_min int;
  v_rates jsonb;
begin
  select case
           when jsonb_typeof(value) = 'array' then value
           else coalesce(value -> 'zones', '[]'::jsonb)
         end
    into v_zones
    from public.app_settings where key = 'market_zones';
  v_zones := coalesce(v_zones, '[]'::jsonb);

  if p_lat is not null and p_lng is not null then
    -- 1. Inside a region he drew: its own fixed fee. Nothing to measure, and
    --    nothing that changes when fuel does.
    select z ->> 'name', nullif(z ->> 'delivery_fee', '')::numeric
      into v_zone_name, v_zone_fee
      from jsonb_array_elements(v_zones) z
     where coalesce((z ->> 'active')::boolean, true)
       and (z ->> 'lat') ~ '^-?[0-9]+(\.[0-9]+)?$'
       and (z ->> 'lng') ~ '^-?[0-9]+(\.[0-9]+)?$'
       and public.geo_km(p_lat, p_lng,
             (z ->> 'lat')::double precision,
             (z ->> 'lng')::double precision)
           <= coalesce(nullif(z ->> 'radius_km', '')::double precision, 4)
     order by public.geo_km(p_lat, p_lng,
                (z ->> 'lat')::double precision,
                (z ->> 'lng')::double precision)
     limit 1;

    if found and v_zone_fee is not null then
      return jsonb_build_object(
        'priced_by', 'zone', 'zone', v_zone_name, 'fee', v_zone_fee,
        'distance_km', null, 'minutes', null);
    end if;

    -- 2. Outside every region: measured from the kitchen when we know her door,
    --    otherwise from the nearest region centre.
    v_src_lat := p_source_lat;
    v_src_lng := p_source_lng;
    if v_src_lat is null or v_src_lng is null then
      select (z ->> 'lat')::double precision, (z ->> 'lng')::double precision
        into v_src_lat, v_src_lng
        from jsonb_array_elements(v_zones) z
       where coalesce((z ->> 'active')::boolean, true)
         and (z ->> 'lat') ~ '^-?[0-9]+(\.[0-9]+)?$'
         and (z ->> 'lng') ~ '^-?[0-9]+(\.[0-9]+)?$'
       order by public.geo_km(p_lat, p_lng,
                  (z ->> 'lat')::double precision,
                  (z ->> 'lng')::double precision)
       limit 1;
    end if;

    if v_src_lat is not null and v_src_lng is not null then
      v_rates := public.delivery_rates();
      -- Rounded before it prices, so the fee can be reproduced from the two
      -- numbers the order stores.
      v_km := round(public.geo_km(v_src_lat, v_src_lng, p_lat, p_lng)::numeric, 2);
      v_min := round(v_km / nullif((v_rates ->> 'avg_kmh')::numeric, 0) * 60)::int;
      return jsonb_build_object(
        'priced_by', 'distance',
        'zone', null,
        'fee', round((v_rates ->> 'base')::numeric
                     + (v_rates ->> 'per_km')::numeric * v_km
                     + (v_rates ->> 'per_minute')::numeric * v_min, 2),
        'distance_km', v_km,
        'minutes', v_min,
        'source_lat', v_src_lat,
        'source_lng', v_src_lng);
    end if;
  end if;

  -- 3. No point on the address at all: the first active region's fee, which is
  --    what checkout quoted before any of this existed.
  select nullif(z ->> 'delivery_fee', '')::numeric
    into v_zone_fee
    from jsonb_array_elements(v_zones) z
   where coalesce((z ->> 'active')::boolean, true)
   limit 1;
  return jsonb_build_object(
    'priced_by', 'fallback', 'zone', null, 'fee', coalesce(v_zone_fee, 15),
    'distance_km', null, 'minutes', null);
exception when others then
  return jsonb_build_object(
    'priced_by', 'fallback', 'zone', null, 'fee', 15,
    'distance_km', null, 'minutes', null);
end $$;

grant execute on function public.delivery_quote(double precision, double precision, double precision, double precision) to authenticated;

-- The old entry point, now the same rule: it returns the quote's fee and
-- nothing else, so a caller that only wants a number keeps working.
create or replace function public.grocery_delivery_fee(
  p_lat double precision default null,
  p_lng double precision default null
) returns numeric
language sql stable security definer set search_path = public as $$
  select (public.delivery_quote(p_lat, p_lng) ->> 'fee')::numeric;
$$;

grant execute on function public.grocery_delivery_fee(double precision, double precision) to authenticated;

-- The basis of the fee, stored with the order, so the receipt can be explained
-- long after the panel has moved on. Null means the region answered, and there
-- was nothing to measure.
alter table public.grocery_orders
  add column if not exists delivery_zone text,
  add column if not exists delivery_distance_km numeric,
  add column if not exists delivery_minutes int;

alter table public.kitchen_orders
  add column if not exists delivery_zone text,
  add column if not exists delivery_distance_km numeric,
  add column if not exists delivery_minutes int;

comment on column public.grocery_orders.delivery_zone is
  'The region whose fixed fee was charged. Null when the fee was computed from distance.';
comment on column public.grocery_orders.delivery_distance_km is
  'Straight-line km from the region centre, for a طازة order outside every region.';
comment on column public.grocery_orders.delivery_minutes is
  'Minutes at delivery_pricing.avg_kmh, for a طازة order outside every region.';
comment on column public.kitchen_orders.delivery_zone is
  'The region whose fixed fee was charged. Null when the fee was computed from distance.';
comment on column public.kitchen_orders.delivery_distance_km is
  'Straight-line km from the kitchen pin, for a kitchen order outside every region.';
comment on column public.kitchen_orders.delivery_minutes is
  'Minutes at delivery_pricing.avg_kmh, for a kitchen order outside every region.';

-- ---------- طازة ----------
-- The body is the one from 20270200 with the quote and its basis added.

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
  v_quote jsonb;
  v_delivery_zone text;
  v_delivery_km numeric;
  v_delivery_minutes int;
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
  v_quote := public.delivery_quote(v_lat, v_lng);
  v_delivery_fee := (v_quote ->> 'fee')::numeric;
  v_delivery_zone := nullif(v_quote ->> 'zone', '');
  v_delivery_km := nullif(v_quote ->> 'distance_km', '')::numeric;
  v_delivery_minutes := nullif(v_quote ->> 'minutes', '')::int;
  v_service_fee := public.service_fee_for('grocery', 0);

  -- 4. Total is computed here, not by the client.
  v_total := v_subtotal + v_delivery_fee + v_service_fee - v_discount;

  -- 5. Insert the row with the server-computed receipt.
  insert into public.grocery_orders (
    user_id, items, subtotal, delivery_fee, service_fee, discount, total,
    address, payment_method, slot_label, scheduled_at, notes, coupon_code, status,
    delivery_zone, delivery_distance_km, delivery_minutes
  ) values (
    v_user_id, p_items, v_subtotal, v_delivery_fee, v_service_fee, v_discount, v_total,
    p_address, p_payment_method, p_delivery_slot, p_scheduled_at, p_notes,
    nullif(trim(p_coupon_code), ''), 'pending',
    v_delivery_zone, v_delivery_km, v_delivery_minutes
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
    'delivery_zone', v_delivery_zone,
    'delivery_distance_km', v_delivery_km,
    'delivery_minutes', v_delivery_minutes,
    'status', 'pending'
  );
end $$;

grant execute on function public.place_grocery_order(
  jsonb, jsonb, text, text, text, text, timestamptz, text
) to authenticated;
revoke execute on function public.place_grocery_order(
  jsonb, jsonb, text, text, text, text, timestamptz, text
) from anon;

-- ---------- مطبخ ----------
-- Production's own body, with the flat `kitchens.delivery_fee` replaced by the
-- same quote, measured from the kitchen's pin.

CREATE OR REPLACE FUNCTION public.place_kitchen_order(p_kitchen_id uuid, p_items jsonb, p_address jsonb, p_payment_method text, p_delivery_slot text DEFAULT NULL::text, p_coupon_code text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text, p_scheduled_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_notes text DEFAULT NULL::text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
v_user_id uuid := auth.uid();
v_kitchen public.kitchens%rowtype;
v_subtotal numeric := 0;
v_discount numeric := 0;
v_total numeric;
v_commission numeric;
v_order_id uuid;
v_item jsonb;
v_price numeric;
v_available boolean;
v_coupon jsonb;
v_existing jsonb;
v_wallet public.wallets%rowtype;
v_qty int;
v_quote jsonb;
v_delivery_fee numeric;
v_delivery_zone text;
v_delivery_km numeric;
v_delivery_minutes int;
v_pickup public.kitchen_pickup%rowtype;
v_lat double precision;
v_lng double precision;
begin
  if v_user_id is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_kitchen from public.kitchens
  where id = p_kitchen_id and status = 'active';
  if not found then
    return jsonb_build_object('error', 'kitchen_not_found');
  end if;
  -- Open means both: her schedule allows it now, and her own switch is on.
  -- The switch lets her close early on a bad day; the hours are the frame she
  -- set in advance. Either one shut means shut, so a woman who forgot she set a
  -- schedule is not taking orders at three in the morning.
  if not public.kitchen_open_now(v_kitchen.id) then
    -- Information, not a refusal: the customer is told when she opens, so a
    -- closed kitchen is a reason to come back rather than a dead end.
    return jsonb_build_object(
    'error', 'kitchen_closed',
    'opens_next_at', public.kitchen_opens_next_at(v_kitchen.id)
    );
  end if;

  -- A cook may order from any kitchen but her own (2026-12-23). The same
  -- helper the policies use answers it, so there is one definition of member.
  -- A distinct code, so the client prints a sentence instead of a generic failure.
  if public.is_kitchen_member(p_kitchen_id) then
    return jsonb_build_object('error', 'own_kitchen',
    'hint', 'مش ممكن تطلبي من مطبخك');
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;
  if p_address is null or jsonb_typeof(p_address) <> 'object' then
    return jsonb_build_object('error', 'missing_address');
  end if;
  if p_payment_method is null or p_payment_method not in ('cash', 'wallet', 'visa', 'instapay') then
    return jsonb_build_object('error', 'invalid_payment_method');
  end if;

  if p_idempotency_key is not null and p_idempotency_key <> '' then
    select response into v_existing
    from public.idempotency_keys
    where key = p_idempotency_key and user_id = v_user_id;
    if found then
      return v_existing;
    end if;
  end if;

  -- 1. Re-price every line from this kitchen's own menu.
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_qty := coalesce((v_item->>'qty')::int, 0);
    if v_qty <= 0 then
      return jsonb_build_object('error', 'invalid_qty');
    end if;
    select price, available into v_price, v_available
    from public.kitchen_dishes
    where id = (v_item->>'dish_id')::uuid and kitchen_id = p_kitchen_id;
    if v_price is null then
      return jsonb_build_object('error', 'dish_not_found', 'dish_id', v_item->>'dish_id');
    end if;
    if not v_available then
      return jsonb_build_object('error', 'dish_unavailable', 'dish_id', v_item->>'dish_id');
    end if;
    v_subtotal := v_subtotal + (v_price * v_qty);
  end loop;

  if v_subtotal <= 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;
  if v_subtotal < v_kitchen.min_order then
    return jsonb_build_object('error', 'below_min_order', 'min_order', v_kitchen.min_order);
  end if;

  -- 2. The coupon is judged by the one promo function, exactly like grocery.
  if p_coupon_code is not null and p_coupon_code <> '' then
    select to_jsonb(r) into v_coupon from public.validate_promo(p_coupon_code, v_subtotal) r;
    if coalesce((v_coupon->>'valid')::boolean, false) is true then
      v_discount := coalesce((v_coupon->>'discount')::numeric, 0);
    else
      return v_coupon;
    end if;
  end if;

  -- Where this order is going, priced by the same rule طازة uses: the region
  -- that covers the customer, and outside every region a distance and a time
  -- measured from her own door. The flat `kitchens.delivery_fee` charged one
  -- number to the whole country, including the woman across the street.
  if (p_address ->> 'lat') ~ '^-?[0-9]+(\.[0-9]+)?$' then
    v_lat := (p_address ->> 'lat')::double precision;
  end if;
  if (p_address ->> 'lng') ~ '^-?[0-9]+(\.[0-9]+)?$' then
    v_lng := (p_address ->> 'lng')::double precision;
  end if;
  select * into v_pickup from public.kitchen_pickup where kitchen_id = v_kitchen.id;
  v_quote := public.delivery_quote(v_lat, v_lng, v_pickup.lat, v_pickup.lng);
  v_delivery_fee := (v_quote ->> 'fee')::numeric;
  v_delivery_zone := nullif(v_quote ->> 'zone', '');
  v_delivery_km := nullif(v_quote ->> 'distance_km', '')::numeric;
  v_delivery_minutes := nullif(v_quote ->> 'minutes', '')::int;

  v_total := v_subtotal + v_delivery_fee + v_kitchen.service_fee - v_discount;
  v_commission := round(v_subtotal * v_kitchen.commission_pct / 100.0, 2);

  -- 20270118: a wallet order must be payable before it exists. Checked here,
  -- after the total is known and before the order is written, so a refusal
  -- leaves no order behind. FOR UPDATE holds the row so a second tap cannot
  -- slip between the check and the debit.
  if p_payment_method = 'wallet' then
    select * into v_wallet from public.wallets where user_id = v_user_id for update;
    if not found then
      return jsonb_build_object('error', 'wallet_not_found');
    end if;
    if v_wallet.balance < v_total then
      return jsonb_build_object('error', 'insufficient_balance',
      'balance', v_wallet.balance, 'total', v_total);
    end if;
  end if;

  insert into public.kitchen_orders (
  user_id, kitchen_id, items, subtotal, delivery_fee, service_fee, discount, total,
  commission_pct, commission_amount, address, payment_method, status,
  slot_label, scheduled_at, notes, coupon_code,
  delivery_zone, delivery_distance_km, delivery_minutes
  ) values (
  v_user_id, p_kitchen_id, p_items, v_subtotal, v_delivery_fee,
  v_kitchen.service_fee, v_discount, v_total,
  v_kitchen.commission_pct, v_commission, p_address, p_payment_method, 'pending',
  p_delivery_slot, p_scheduled_at, p_notes, nullif(trim(p_coupon_code), ''),
  v_delivery_zone, v_delivery_km, v_delivery_minutes
  ) returning id into v_order_id;

  -- 20270118: the debit itself, after the order exists so the ledger line can
  -- name it. Same transaction: either both rows land or neither does.
  if p_payment_method = 'wallet' then
    update public.wallets
    set balance = balance - v_total, updated_at = now()
    where user_id = v_user_id;
    insert into public.transactions (user_id, type, amount, status, ref, note)
    values (v_user_id, 'adjustment', -v_total, 'completed',
    'kitchen_order:' || v_order_id::text,
    'دفع أكل بيتي #' || v_order_id::text);
  end if;

  if p_idempotency_key is not null and p_idempotency_key <> '' then
    insert into public.idempotency_keys (key, user_id, operation, response)
    values (
    p_idempotency_key, v_user_id, 'place_kitchen_order',
    jsonb_build_object(
    'order_id', v_order_id, 'subtotal', v_subtotal,
    'delivery_fee', v_delivery_fee, 'service_fee', v_kitchen.service_fee,
    'discount', v_discount, 'total', v_total, 'status', 'pending'
    )
    )
    on conflict (key) do nothing;
  end if;

  return jsonb_build_object(
  'order_id', v_order_id,
  'subtotal', v_subtotal,
  'delivery_fee', v_delivery_fee,
  'service_fee', v_kitchen.service_fee,
  'discount', v_discount,
  'total', v_total,
  'balance_after', case when p_payment_method = 'wallet'
  then (select balance from public.wallets where user_id = v_user_id) else null end,
  'status', 'pending'
  );
end $$;

grant execute on function public.place_kitchen_order(
  uuid, jsonb, jsonb, text, text, text, text, timestamptz, text
) to authenticated;
