-- ═══════════════════════════════════════════════════════════════════════════
-- 20270215_dish_sizes_and_addons.sql — a dish has sizes and priced extras
-- ═══════════════════════════════════════════════════════════════════════════
-- Two things the customer asked for that the menu could not express: a dish sold
-- in more than one size, each size with its own price and its own unit, and
-- priced add-ons chosen at order time.
--
-- Both are rows, not words in the dish name. «محشي (كيلو / نص كيلو)» typed into a
-- name is the defect this whole night has been closing: it cannot be priced, it
-- cannot be filtered, and it drifts into three spellings.
--
-- The order line grows to match. Every line now carries `price` (the size's
-- price, or the dish's), `unit` (the size's unit, or the dish's), an optional
-- `size_id`/`size_name`, and `addons` with each add-on's own price frozen beside
-- it. `line_total` is written on the line as well, so the receipt can be printed
-- from the row alone without recomputing anything.
--
-- Add-ons are charged **once per line**, not once per unit: a side of pickles is
-- one side, however many kilos of mahshi are on the line. That is a decision, not
-- an accident, and it is written here so it can be argued with.
--
-- Nothing changes for a dish with no sizes and no add-ons: every new column is
-- nullable, and the loop prices such a line exactly as it did before.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. Sizes: a row per size, with its own price and unit ──────────────────
create table if not exists public.dish_sizes (
  id uuid primary key default gen_random_uuid(),
  dish_id uuid not null references public.kitchen_dishes (id) on delete cascade,
  name text not null,
  -- The unit of this size, from the admin's list: «نص كيلو» and «كيلو» are two
  -- sizes with two prices, not two dishes.
  unit text not null references public.dish_units (name),
  price numeric(10, 2) not null check (price >= 0),
  available boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  unique (dish_id, name)
);

create index if not exists dish_sizes_dish_idx on public.dish_sizes (dish_id);

comment on table public.dish_sizes is
  'The sizes a dish is sold in, each with its own price and unit (20270215). A dish with no rows here is sold by its own price and unit, exactly as before.';

-- ── 2. Add-ons: a row per extra, with its price ────────────────────────────
create table if not exists public.dish_addons (
  id uuid primary key default gen_random_uuid(),
  dish_id uuid not null references public.kitchen_dishes (id) on delete cascade,
  name text not null,
  price numeric(10, 2) not null check (price >= 0),
  available boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  unique (dish_id, name)
);

create index if not exists dish_addons_dish_idx on public.dish_addons (dish_id);

comment on table public.dish_addons is
  'Priced extras a customer can tick on a dish (20270215). Charged once per line, frozen onto the line with their own prices.';

-- ── 3. Who may read and write them ─────────────────────────────────────────
alter table public.dish_sizes enable row level security;
alter table public.dish_addons enable row level security;

-- Anyone may read a size or an extra that is on offer: the customer's dish page
-- needs it before she has an account.
drop policy if exists "anyone reads dish sizes" on public.dish_sizes;
create policy "anyone reads dish sizes" on public.dish_sizes
  for select using (true);

drop policy if exists "anyone reads dish addons" on public.dish_addons;
create policy "anyone reads dish addons" on public.dish_addons
  for select using (true);

-- Her own dish's sizes and extras: the same membership rule the menu already
-- uses, so a cook cannot price another kitchen's food.
drop policy if exists "a cook writes her dish sizes" on public.dish_sizes;
create policy "a cook writes her dish sizes" on public.dish_sizes
  for all using (
    public.is_admin() or exists (
      select 1 from public.kitchen_dishes d
      join public.kitchen_members m on m.kitchen_id = d.kitchen_id
      where d.id = dish_sizes.dish_id and m.user_id = auth.uid()
    )
  ) with check (
    public.is_admin() or exists (
      select 1 from public.kitchen_dishes d
      join public.kitchen_members m on m.kitchen_id = d.kitchen_id
      where d.id = dish_sizes.dish_id and m.user_id = auth.uid()
    )
  );

drop policy if exists "a cook writes her dish addons" on public.dish_addons;
create policy "a cook writes her dish addons" on public.dish_addons
  for all using (
    public.is_admin() or exists (
      select 1 from public.kitchen_dishes d
      join public.kitchen_members m on m.kitchen_id = d.kitchen_id
      where d.id = dish_addons.dish_id and m.user_id = auth.uid()
    )
  ) with check (
    public.is_admin() or exists (
      select 1 from public.kitchen_dishes d
      join public.kitchen_members m on m.kitchen_id = d.kitchen_id
      where d.id = dish_addons.dish_id and m.user_id = auth.uid()
    )
  );

grant select on public.dish_sizes, public.dish_addons to anon, authenticated;
grant insert, update, delete on public.dish_sizes, public.dish_addons to authenticated;

-- ── 4. The order prices what she chose, and freezes it ─────────────────────
-- Same signature as the function in force, so the app calls it unchanged.

-- The ten-argument version below replaces the nine-argument one that main
-- already has. Without this drop, PostgreSQL keeps both and every nine-argument
-- call fails with "function place_kitchen_order(...) is not unique", because the
-- tenth parameter has a default and so matches a nine-argument call as well.
-- Verified on production in a rolled-back transaction before this was written.
drop function if exists public.place_kitchen_order(
  uuid, jsonb, jsonb, text, text, text, text, timestamptz, text
);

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

  -- 20270204: the percentage has to be one the admin offers, and the two parts
  -- are rounded so they add back to the total exactly. The remainder takes the
  -- rounding, never the prepaid part.
  v_allowed := public.kitchen_payment_percentages();
  if not (v_percent = any (v_allowed)) then
    return jsonb_build_object('error', 'invalid_paid_percent', 'allowed', to_jsonb(v_allowed));
  end if;
  v_paid := round(v_total * v_percent / 100.0, 2);
  v_due  := v_total - v_paid;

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

revoke all on function public.place_kitchen_order(
  uuid, jsonb, jsonb, text, text, text, text, timestamptz, text, integer
) from public, anon;
grant execute on function public.place_kitchen_order(
  uuid, jsonb, jsonb, text, text, text, text, timestamptz, text, integer
) to authenticated;
