-- ═══════════════════════════════════════════════════════════════════════════
-- 20270218_kitchen_deposit.sql — the عربون: a panel-controlled part paid now
-- ═══════════════════════════════════════════════════════════════════════════
-- «خلى الادمن يتحكم فيها خليها ٢٠٪ مبدئيا.» Three rows in `app_settings`, read
-- the way `service_fee_for` is read: a missing row refuses to price rather than
-- inventing a percentage.
--
--   kitchen_deposit_percent = 20   of the order total
--   kitchen_deposit_min     = 20   never less than this
--   kitchen_deposit_max     = 200  never more than this
--
-- The deposit is **deducted** from the total, not added to it: the customer pays
-- the deposit now and the remainder at the door, and the two must sum to the
-- total exactly. The remainder takes the rounding, never the prepaid part.
--
-- A percent of 0 is how the owner switches the deposit off: `kitchen_deposit_for`
-- returns 0, `paid_amount` is 0, `due_amount` is the whole total, and the app
-- shows no payment step at all rather than a «عربون 0.00» line.
--
-- Cancelling:
--   * before the kitchen accepts — the deposit returns in full;
--   * after the kitchen accepts — it splits, half to the customer and half to the
--     cook, which is the existing rule for a cancellation after acceptance.
--
-- **The split is two ledger entries, never one number that roughly halves.** A 25
-- pound deposit does not halve evenly, so the customer's half is rounded **up** and
-- the cook's is what is left: the rounding always favours the customer, and the
-- two rows still add back to the deposit.
--
-- **The reason goes on the transaction.** A refunded deposit and a forfeited one
-- look identical in a wallet unless the row says why, so the note says «اترجّع
-- لأن المطبخ ما قبلش الطلب» or «نصيبك من عربون اتلغى بعد القبول».
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The three rows the owner controls ───────────────────────────────────
insert into public.app_settings (key, value)
select 'kitchen_deposit_percent', to_jsonb(20)
where not exists (select 1 from public.app_settings where key = 'kitchen_deposit_percent');

insert into public.app_settings (key, value)
select 'kitchen_deposit_min', to_jsonb(20)
where not exists (select 1 from public.app_settings where key = 'kitchen_deposit_min');

insert into public.app_settings (key, value)
select 'kitchen_deposit_max', to_jsonb(200)
where not exists (select 1 from public.app_settings where key = 'kitchen_deposit_max');

-- ── 1b. What a cancellation has to record ──────────────────────────────────
alter table public.kitchen_orders
  add column if not exists cancelled_at timestamptz,
  add column if not exists cancel_reason text;

comment on column public.kitchen_orders.cancel_reason is
  'Why the order was cancelled, in the words the person who cancelled it gave (20270218). The deposit''s refund reason lives on the transaction, where the wallet reads it.';

-- ── 2. The number, from those rows and nothing else ────────────────────────
create or replace function public.kitchen_deposit_for(p_total numeric)
returns numeric
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_percent numeric;
  v_min     numeric;
  v_max     numeric;
  v_amount  numeric;
begin
  select (value #>> '{}')::numeric into v_percent
    from public.app_settings where key = 'kitchen_deposit_percent';
  select (value #>> '{}')::numeric into v_min
    from public.app_settings where key = 'kitchen_deposit_min';
  select (value #>> '{}')::numeric into v_max
    from public.app_settings where key = 'kitchen_deposit_max';

  -- A missing row is not a zero: it is a shop whose deposit cannot be priced, and
  -- pricing it at a made-up number is how a customer is charged something nobody
  -- chose.
  if v_percent is null or v_min is null or v_max is null then
    return null;
  end if;

  -- Switched off: no deposit, and the app draws no payment step at all.
  if v_percent <= 0 then
    return 0;
  end if;

  v_amount := round(coalesce(p_total, 0) * v_percent / 100.0, 2);
  v_amount := greatest(v_amount, coalesce(v_min, 0));
  v_amount := least(v_amount, coalesce(v_max, v_amount));
  -- Never more than the order: a deposit larger than the food is not a deposit.
  v_amount := least(v_amount, coalesce(p_total, 0));
  return greatest(v_amount, 0);
end $$;

revoke all on function public.kitchen_deposit_for(numeric) from public, anon;
grant execute on function public.kitchen_deposit_for(numeric) to authenticated;

comment on function public.kitchen_deposit_for(numeric) is
  'The deposit on an order of this total, clamped to the panel floor and ceiling, or null when a panel row is missing (20270218).';

-- ── 3. Cancelling an order, and what happens to the deposit ────────────────
create or replace function public.kitchen_cancel_order(
  p_order_id uuid,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid        uuid := auth.uid();
  v_order      public.kitchen_orders%rowtype;
  v_paid       numeric(10, 2);
  v_customer   numeric(10, 2);
  v_cook       numeric(10, 2);
  v_cook_id    uuid;
  v_accepted   boolean;
begin
  if v_uid is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_order from public.kitchen_orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;

  -- The customer whose order it is, or the operator. The cook cancels through the
  -- operator's tools, not through the customer's button.
  if v_order.user_id <> v_uid and not public.is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  if v_order.status in ('delivered', 'cancelled', 'rejected') then
    return jsonb_build_object('error', 'invalid_transition', 'status', v_order.status);
  end if;

  v_paid := coalesce(v_order.paid_amount, 0);
  v_accepted := v_order.status <> 'pending';

  if v_accepted then
    -- Half and half, and the customer's half takes the rounding: a 25 pound
    -- deposit pays 12.50 back and leaves 12.50 to the cook, never 12.49.
    v_customer := round(v_paid / 2.0, 2);
    v_cook := v_paid - v_customer;
  else
    v_customer := v_paid;
    v_cook := 0;
  end if;

  if v_customer > 0 then
    insert into public.wallets (user_id, balance) values (v_order.user_id, 0)
    on conflict (user_id) do nothing;
    update public.wallets set balance = balance + v_customer, updated_at = now()
     where user_id = v_order.user_id;

    insert into public.transactions (user_id, type, amount, status, note)
    values (
      v_order.user_id,
      'refund',
      v_customer,
      'completed',
      case when v_accepted
        then 'نصيبك من عربون اتلغى بعد قبول المطبخ'
        else 'اترجّع لأن المطبخ ما قبلش الطلب'
      end
    );
  end if;

  if v_cook > 0 then
    -- The cook's share goes to the kitchen's owner, and only when there is one:
    -- a kitchen with no member linked yet keeps the money on the platform rather
    -- than crediting nobody.
    select m.user_id into v_cook_id
      from public.kitchen_members m
     where m.kitchen_id = v_order.kitchen_id
     order by m.created_at
     limit 1;

    if v_cook_id is not null then
      insert into public.wallets (user_id, balance) values (v_cook_id, 0)
      on conflict (user_id) do nothing;
      update public.wallets set balance = balance + v_cook, updated_at = now()
       where user_id = v_cook_id;

      insert into public.transactions (user_id, type, amount, status, note)
      values (v_cook_id, 'kitchen_deposit_share', v_cook, 'completed',
              'نصيبك من عربون اتلغى بعد القبول');
    end if;
  end if;

  update public.kitchen_orders
     set status = 'cancelled',
         cancelled_at = now(),
         cancel_reason = nullif(btrim(coalesce(p_reason, '')), '')
   where id = p_order_id;

  return jsonb_build_object(
    'order_id', p_order_id,
    'status', 'cancelled',
    'deposit', v_paid,
    'refunded_to_customer', v_customer,
    'paid_to_cook', v_cook,
    'reason_recorded', coalesce(nullif(btrim(coalesce(p_reason, '')), ''), '')
  );
end $$;

revoke all on function public.kitchen_cancel_order(uuid, text) from public, anon;
grant execute on function public.kitchen_cancel_order(uuid, text) to authenticated;

-- ── 4. The order pays the deposit, not a percentage it was handed ──────────
-- Re-derived from the function in force (20270215), patched in one place: the
-- split. Everything else — the re-priced lines, the sizes and extras, the
-- idempotency, the wallet debit — is that function's own text.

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

revoke all on function public.place_kitchen_order(
  uuid, jsonb, jsonb, text, text, text, text, timestamptz, text, integer
) from public, anon;
grant execute on function public.place_kitchen_order(
  uuid, jsonb, jsonb, text, text, text, text, timestamptz, text, integer
) to authenticated;
