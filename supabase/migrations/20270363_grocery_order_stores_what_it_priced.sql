-- 20270363_grocery_order_stores_what_it_priced.sql — the order records the
-- prices it was charged at, not the prices the client claimed.
--
-- `place_grocery_order` (0050) re-prices every line from `grocery_products`
-- before it computes the subtotal — the client's prices are never trusted — but
-- it then stored `p_items` exactly as the client sent it. So an order could
-- carry one set of line prices and a total computed from another, and the two
-- only agreed while the catalogue happened to match what the customer's screen
-- still showed. That is the same defect the owner names everywhere else: one
-- fact in two places, where the place you can see is not the place the app obeys.
--
-- This replaces the function with one that builds the stored lines from the
-- catalogue rows it priced, so the receipt's lines and the receipt's total are
-- the same numbers by construction.
--
-- Additive for new orders only: no existing row is rewritten, and the shape of
-- each stored line is unchanged — `product_id`, `name`, `qty`, `unit_price` —
-- which is what `GroceryOrderItem.fromMap` and the panel already read.
--
-- The name is taken from the catalogue when the product still exists, and from
-- the client's line when it does not, so a receipt never loses the words the
-- customer ordered.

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
  v_delivery_fee numeric := 15;
  v_service_fee numeric := 3;
  v_discount numeric := 0;
  v_total numeric;
  v_order_id uuid;
  v_item jsonb;
  v_product_price numeric;
  v_product_name text;
  v_items jsonb := '[]'::jsonb;
  v_coupon_result jsonb;
  v_existing jsonb;
  v_items_count int := 0;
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

  if p_payment_method is null or p_payment_method not in ('cash', 'wallet', 'visa', 'instapay') then
    return jsonb_build_object('error', 'invalid_payment_method');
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

  -- 1. Re-price every line from the catalogue, and store what was priced.
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    select price, name into v_product_price, v_product_name
      from public.grocery_products
      where id = (v_item->>'product_id')::uuid and active = true;
    if v_product_price is null then
      return jsonb_build_object('error', 'product_not_found',
        'product_id', v_item->>'product_id');
    end if;

    v_subtotal := v_subtotal + (v_product_price * coalesce((v_item->>'qty')::int, 0));
    v_items_count := v_items_count + 1;

    -- The line the customer will read on the receipt, at the price he is
    -- charged for it. Same keys the app and the panel already parse.
    v_items := v_items || jsonb_build_object(
      'product_id', v_item->>'product_id',
      'name', coalesce(nullif(v_product_name, ''), v_item->>'name'),
      'qty', coalesce((v_item->>'qty')::int, 0),
      'unit_price', v_product_price
    );
  end loop;

  if v_subtotal <= 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;

  -- 2. Apply the coupon through the single source of truth.
  if p_coupon_code is not null and p_coupon_code <> '' then
    select to_jsonb(r) into v_coupon_result
      from public.validate_promo(p_coupon_code, v_subtotal) r;
    if coalesce((v_coupon_result->>'valid')::boolean, false) is true then
      v_discount := coalesce((v_coupon_result->>'discount')::numeric, 0);
    else
      return v_coupon_result;
    end if;
  end if;

  -- 3. Total is computed here, not by the client.
  v_total := v_subtotal + v_delivery_fee + v_service_fee - v_discount;

  -- 4. Insert the row with the server-computed receipt and the server-priced
  --    lines.
  insert into public.grocery_orders (
    user_id, items, subtotal, delivery_fee, service_fee, discount, total,
    address, payment_method, slot_label, scheduled_at, notes, coupon_code, status
  ) values (
    v_user_id, v_items, v_subtotal, v_delivery_fee, v_service_fee, v_discount, v_total,
    p_address, p_payment_method, p_delivery_slot, p_scheduled_at, p_notes,
    nullif(trim(p_coupon_code), ''), 'pending'
  ) returning id into v_order_id;

  -- 5. Cache the receipt for idempotent retries.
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
) from public, anon;
