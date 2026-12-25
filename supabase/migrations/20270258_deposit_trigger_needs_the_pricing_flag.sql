-- 20270258_deposit_trigger_needs_the_pricing_flag.sql
--
-- 20270257 narrowed the cash rewrite to rows carrying `due_method` — and that
-- did nothing, because `kitchen_orders.due_method` is `text NOT NULL DEFAULT
-- 'cash'`. Every row carries it, including rows an admin tool or a test writes
-- by hand, so the trigger still rewrote money it could not see the reason for.
--
-- The flag is exact instead. `place_kitchen_order` sets
-- `app.pricing_kitchen_order` for the length of the transaction it prices in,
-- and the trigger rewrites the money columns only when it finds it. A writer
-- that is not the order function leaves it unset and keeps its own numbers.
--
-- `deposit_status` is still derived on every row: it comes from
-- `payment_method` alone and cannot be wrong.
--
-- The property this buys: the trigger may describe a row, but only the function
-- that priced it may change what it costs.
--
-- Both functions below are taken verbatim from the database that serves
-- customers, with the flag added and nothing else changed.

begin;

CREATE OR REPLACE FUNCTION public.kitchen_order_deposit_status()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  new.deposit_status := case new.payment_method
    when 'wallet' then 'paid' when 'instapay' then 'claimed' else 'none' end;

  -- Only the function that priced this row may change what it costs. A row
  -- written by an admin tool, a test or a future path leaves the flag unset and
  -- keeps its own amounts; `place_kitchen_order` sets it for the length of the
  -- transaction it prices in. supabase/tests/behaviour.sql ASSERTION 5 is that
  -- row, and it is what caught the earlier version.
  if new.payment_method = 'cash'
     and current_setting('app.pricing_kitchen_order', true) = 'on' then
    new.paid_amount := 0;
    new.due_amount := new.total;
    new.due_method := 'cash';
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.place_kitchen_order(p_kitchen_id uuid, p_items jsonb, p_address jsonb, p_payment_method text, p_delivery_slot text DEFAULT NULL::text, p_coupon_code text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text, p_scheduled_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_notes text DEFAULT NULL::text, p_paid_percent integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  -- 20270204: what he pays now, and what the captain collects at the door.
  v_paid numeric;
  -- The platform's service fee for a kitchen order, from the panel row that every
  -- other service reads. It used to be `kitchens.service_fee`, a column that
  -- shipped with `default 3` — a number nobody chose, on every kitchen order.
  v_service_fee numeric;
  -- The stored lines: the client's items with the unit frozen from the dish
  -- (20270211). The client cannot set it, and a later edit to the dish cannot
  -- change an old receipt.
  v_items jsonb;
  -- 20270215: the size she chose and the add-ons she ticked, priced here from
  -- the dish's own rows. Nothing the client sends as a price is trusted.
  v_unit text;
  v_dish_name text;
  v_size_id uuid;
  v_size_name text;
  v_size_price numeric;
  v_size_available boolean;
  v_addons jsonb;
  v_addons_total numeric;
  v_addon_id uuid;
  v_addon_name text;
  v_addon_price numeric;
  v_addon_available boolean;
  v_line_total numeric;
  v_due numeric;
  -- Kept in the signature so the app's call does not change; the deposit decides
  -- the split now (20270218), and this is only recorded.
  v_percent integer := coalesce(p_paid_percent, 100);
  v_allowed integer[];
  -- What the delivery costs, priced by the same rule every other order uses.
  -- The kitchen's own flat `kitchens.delivery_fee` was one number for the whole
  -- country, including the woman across the street.
  v_quote jsonb;
  v_delivery_fee numeric;
  v_delivery_zone text;
  v_delivery_km numeric;
  v_delivery_minutes int;
  v_pickup public.kitchen_pickup%rowtype;
  v_lat double precision;
  v_lng double precision;
begin
  -- 20270258: this row is priced here, so the deposit trigger may
  -- rewrite its money columns. Transaction-local: it cannot leak.
  perform set_config('app.pricing_kitchen_order', 'on', true);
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

  -- 1. Re-price every line from this kitchen's own menu, including the size and
  --    the add-ons. The line that gets stored is built here too, so the receipt
  --    and the total can never disagree: `price` is the size's price, `unit` is
  --    the size's unit, and the add-ons are frozen with their own prices.
  v_items := '[]'::jsonb;
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_qty := coalesce((v_item->>'qty')::int, 0);
    if v_qty <= 0 then
      return jsonb_build_object('error', 'invalid_qty');
    end if;

    select d.price, d.available, d.unit, d.name
      into v_price, v_available, v_unit, v_dish_name
      from public.kitchen_dishes d
      where d.id = (v_item->>'dish_id')::uuid and d.kitchen_id = p_kitchen_id;
    if v_price is null then
      return jsonb_build_object('error', 'dish_not_found', 'dish_id', v_item->>'dish_id');
    end if;
    if not v_available then
      return jsonb_build_object('error', 'dish_unavailable', 'dish_id', v_item->>'dish_id');
    end if;

    -- The size, when she chose one. A dish with no sizes behaves exactly as it
    -- did before this migration, which is why every size column is nullable.
    v_size_id := null;
    v_size_name := null;
    if nullif(v_item->>'size_id', '') is not null then
      select s.id, s.name, s.price, s.unit, s.available
        into v_size_id, v_size_name, v_size_price, v_unit, v_size_available
        from public.dish_sizes s
        where s.id = (v_item->>'size_id')::uuid
          and s.dish_id = (v_item->>'dish_id')::uuid;
      if v_size_id is null then
        return jsonb_build_object('error', 'size_not_found', 'dish_id', v_item->>'dish_id');
      end if;
      if not v_size_available then
        return jsonb_build_object('error', 'size_unavailable', 'size_id', v_size_id);
      end if;
      v_price := v_size_price;
    end if;

    -- The add-ons, charged once per line rather than once per unit: a side of
    -- pickles is one side, however many kilos of mahshi are on the line.
    v_addons := '[]'::jsonb;
    v_addons_total := 0;
    for v_addon_id in
      select value::uuid from jsonb_array_elements_text(coalesce(v_item->'addons', '[]'::jsonb))
    loop
      select a.name, a.price, a.available
        into v_addon_name, v_addon_price, v_addon_available
        from public.dish_addons a
        where a.id = v_addon_id and a.dish_id = (v_item->>'dish_id')::uuid;
      if v_addon_name is null then
        return jsonb_build_object('error', 'addon_not_found', 'addon_id', v_addon_id);
      end if;
      if not v_addon_available then
        return jsonb_build_object('error', 'addon_unavailable', 'addon_id', v_addon_id);
      end if;
      v_addons := v_addons || jsonb_build_object(
        'id', v_addon_id, 'name', v_addon_name, 'price', v_addon_price
      );
      v_addons_total := v_addons_total + v_addon_price;
    end loop;

    v_line_total := (v_price * v_qty) + v_addons_total;
    v_subtotal := v_subtotal + v_line_total;

    v_items := v_items || jsonb_build_object(
      'dish_id', v_item->>'dish_id',
      'name', v_dish_name,
      'qty', v_qty,
      'price', v_price,
      'unit', coalesce(v_unit, ''),
      'addons', v_addons,
      'addons_total', v_addons_total,
      'line_total', v_line_total
    ) || case
           when v_size_id is null then '{}'::jsonb
           else jsonb_build_object('size_id', v_size_id, 'size_name', v_size_name)
         end;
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

  -- From `app_settings.service_fees` by service name, like every other service.
  -- Null means the row has no kitchen entry: refuse to price rather than fall
  -- back to another service's number or to a column default nobody set.
  v_service_fee := public.service_fee_for('kitchen', null);
  if v_service_fee is null then
    return jsonb_build_object('error', 'service_fee_missing');
  end if;

  -- The region that covers the customer, or - outside every region - a fee
  -- measured from her own door, the pin in `kitchen_pickup`. The regex guard is
  -- there because a jsonb value can be any type and a bad string must not abort
  -- an order the app already accepted.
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

  v_total := v_subtotal + v_delivery_fee + v_service_fee - v_discount;
  v_commission := round(v_subtotal * v_kitchen.commission_pct / 100.0, 2);

  -- 20270218: what is paid now is the deposit, from the panel's three rows —
  -- clamped between their floor and their ceiling, and never more than the
  -- order itself. Null means a row is missing: refuse to price rather than
  -- invent a percentage, exactly like the service fee.
  v_paid := public.kitchen_deposit_for(v_total);
  if v_paid is null then
    return jsonb_build_object('error', 'deposit_settings_missing');
  end if;
  -- Deducted, never added: the two parts have to sum to the total exactly, and
  -- the remainder takes the rounding.
  v_due := v_total - v_paid;

  -- 20270118: a wallet order must be payable before it exists. Checked here,
  -- after the total is known and before the order is written, so a refusal
  -- leaves no order behind. FOR UPDATE holds the row so a second tap cannot
  -- slip between the check and the debit.
  if p_payment_method = 'wallet' then
    select * into v_wallet from public.wallets where user_id = v_user_id for update;
    if not found then
      return jsonb_build_object('error', 'wallet_not_found');
    end if;
    if v_wallet.balance < v_paid then
      return jsonb_build_object('error', 'insufficient_balance',
                                'balance', v_wallet.balance, 'due_now', v_paid);
    end if;
  end if;


  -- The lines were built in the loop above (20270215), which is where the size,
  -- the unit and the add-ons are frozen and priced. `kitchen_order_items_with_units`
  -- from 20270211 is superseded by that loop and no longer called.

  insert into public.kitchen_orders (
    user_id, kitchen_id, items, subtotal, delivery_fee, service_fee, discount, total,
    commission_pct, commission_amount, address, payment_method, status,
    slot_label, scheduled_at, notes, coupon_code,
    paid_percent, paid_amount, due_amount, due_method,
    delivery_zone, delivery_distance_km, delivery_minutes
  ) values (
    v_user_id, p_kitchen_id, v_items, v_subtotal, v_delivery_fee,
    v_service_fee, v_discount, v_total,
    v_kitchen.commission_pct, v_commission, p_address, p_payment_method, 'pending',
    p_delivery_slot, p_scheduled_at, p_notes, nullif(trim(p_coupon_code), ''),
    v_percent, v_paid, v_due,
    case when v_due > 0 then 'cash' else p_payment_method end,
    v_delivery_zone, v_delivery_km, v_delivery_minutes
  ) returning id into v_order_id;

  -- 20270118: the debit itself, after the order exists so the ledger line can
  -- name it. Same transaction: either both rows land or neither does.
  if p_payment_method = 'wallet' then
    -- 20270204: only the prepaid part. The remainder is not a wallet debt; it is
    -- money collected at the door, and it is the captain's number, not hers.
    update public.wallets
       set balance = balance - v_paid, updated_at = now()
     where user_id = v_user_id;
    insert into public.transactions (user_id, type, amount, status, ref, note)
    values (v_user_id, 'adjustment', -v_paid, 'completed',
            'kitchen_order:' || v_order_id::text,
            'دفع أكل بيتي #' || v_order_id::text);
  end if;


  if p_idempotency_key is not null and p_idempotency_key <> '' then
    insert into public.idempotency_keys (key, user_id, operation, response)
    values (
      p_idempotency_key, v_user_id, 'place_kitchen_order',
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
    'paid_percent', v_percent,
    'paid_amount', v_paid,
    'due_amount', v_due,
    'balance_after', case when p_payment_method = 'wallet'
      then (select balance from public.wallets where user_id = v_user_id) else null end,
    'status', 'pending'
  );
end $function$;

commit;
