-- ═══════════════════════════════════════════════════════════════════════════
-- 20270176_kitchen_partial_payment.sql — he pays part now, the rest on delivery
-- ═══════════════════════════════════════════════════════════════════════════
-- The owner's rule: on a kitchen order the customer chooses 50%, 75% or 100% of
-- the order value at checkout, the rest is collected on delivery, and the
-- receipt shows what was paid, what is left and the total.
--
-- `20270161` wrote the invariant this file has to satisfy, before the feature
-- existed: «If a split payment is ever introduced, the paid amount has to become
-- a column the app reads, not arithmetic on this screen.» So:
--
--   * `paid_amount` and `due_amount` are stored, and the row refuses to hold
--     numbers that do not add up to `total`;
--   * `due_amount` is its own name, returned explicitly, because the captain now
--     collects a remainder and a field called `total` carrying one is how the
--     wrong amount gets collected;
--   * the percentages are an admin row, not constants in code.
--
-- The refund split is NOT in this file. It is computed on the order value and a
-- shortfall goes to the admin, which needs the arbitration screen; nothing here
-- assumes the money was collected.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The three numbers, on the order ─────────────────────────────────────

alter table public.kitchen_orders
  add column if not exists paid_percent integer not null default 100,
  add column if not exists paid_amount  numeric(10, 2) not null default 0,
  add column if not exists due_amount   numeric(10, 2) not null default 0,
  add column if not exists due_method   text not null default 'cash';

-- ── 1a. The rows that were written before these three columns existed ──────
-- This has to run **before** the constraint below, not after it: on a scratch
-- database there is nothing to backfill, so the order never mattered there, but
-- production already carries orders whose paid and due are both zero and whose
-- total is not. The constraint is the thing that refuses them, so the backfill
-- goes first.
--
-- They are paid in full, which is what they were: the app took the whole amount
-- at the door and had no notion of a deposit.
update public.kitchen_orders
   set paid_percent = 100,
       paid_amount = total,
       due_amount = 0
 where paid_amount = 0 and due_amount = 0 and total > 0;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'kitchen_orders_paid_percent_check'
  ) then
    alter table public.kitchen_orders
      add constraint kitchen_orders_paid_percent_check
      check (paid_percent > 0 and paid_percent <= 100);
  end if;

  if not exists (
    select 1 from pg_constraint where conname = 'kitchen_orders_due_method_check'
  ) then
    alter table public.kitchen_orders
      add constraint kitchen_orders_due_method_check
      check (due_method in ('cash', 'wallet', 'visa', 'instapay'));
  end if;

  -- The one constraint that makes the three numbers one fact. A row whose parts
  -- do not add up is a receipt that lies to somebody.
  if not exists (
    select 1 from pg_constraint where conname = 'kitchen_orders_split_adds_up'
  ) then
    alter table public.kitchen_orders
      add constraint kitchen_orders_split_adds_up
      check (paid_amount >= 0 and due_amount >= 0 and paid_amount + due_amount = total);
  end if;
end $$;


-- ── 2. The percentages are a row an admin can edit ─────────────────────────
-- Same shape as every other v2 setting: `value` jsonb with the metadata beside
-- it, so the admin panel can render it without a code change.

insert into public.app_settings (key, value)
values (
  'kitchen_payment_percentages',
  jsonb_build_object(
    'values', jsonb_build_array(50, 75, 100),
    'value_type', 'number_list',
    'category', 'kitchens',
    'label_ar', 'نسب الدفع المقدّم للمطبخ',
    'min', 1,
    'max', 100
  )
)
on conflict (key) do nothing;

create or replace function public.kitchen_payment_percentages()
returns integer[]
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    (
      select array_agg(v::int order by v::int)
        from public.app_settings s
        cross join lateral jsonb_array_elements_text(s.value -> 'values') as v
       where s.key = 'kitchen_payment_percentages'
         and jsonb_typeof(s.value -> 'values') = 'array'
    ),
    array[50, 75, 100]
  );
$$;

revoke all on function public.kitchen_payment_percentages() from public, anon;
grant execute on function public.kitchen_payment_percentages() to authenticated, anon;

-- ── 3. The order takes the choice ──────────────────────────────────────────
-- A new parameter changes the signature, so the old one is dropped first:
-- `create or replace` would leave two candidates and PostgREST would pick
-- neither.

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
  v_due numeric;
  v_percent integer := coalesce(p_paid_percent, 100);
  v_allowed integer[];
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

  -- From `app_settings.service_fees` by service name, like every other service.
  -- Null means the row has no kitchen entry: refuse to price rather than fall
  -- back to another service's number or to a column default nobody set.
  v_service_fee := public.service_fee_for('kitchen', null);
  if v_service_fee is null then
    return jsonb_build_object('error', 'service_fee_missing');
  end if;

  v_total := v_subtotal + v_kitchen.delivery_fee + v_service_fee - v_discount;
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


  v_items := public.kitchen_order_items_with_units(p_kitchen_id, p_items);

  insert into public.kitchen_orders (
    user_id, kitchen_id, items, subtotal, delivery_fee, service_fee, discount, total,
    commission_pct, commission_amount, address, payment_method, status,
    slot_label, scheduled_at, notes, coupon_code,
    paid_percent, paid_amount, due_amount, due_method
  ) values (
    v_user_id, p_kitchen_id, v_items, v_subtotal, v_kitchen.delivery_fee,
    v_service_fee, v_discount, v_total,
    v_kitchen.commission_pct, v_commission, p_address, p_payment_method, 'pending',
    p_delivery_slot, p_scheduled_at, p_notes, nullif(trim(p_coupon_code), ''),
    v_percent, v_paid, v_due,
    case when v_due > 0 then 'cash' else p_payment_method end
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
        'delivery_fee', v_kitchen.delivery_fee, 'service_fee', v_service_fee,
        'discount', v_discount, 'total', v_total, 'status', 'pending'
      )
    )
    on conflict (key) do nothing;
  end if;

  return jsonb_build_object(
    'order_id', v_order_id,
    'subtotal', v_subtotal,
    'delivery_fee', v_kitchen.delivery_fee,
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

-- ── 5. What the captain collects is the remainder, not the total ───────────
-- `20270161` wrote the invariant: a split payment turns the paid amount into a
-- column the app reads. It is a column now, so his own view returns it — he has
-- no policy on `kitchen_orders` and cannot read the row himself.



-- ── 5. What the captain collects, for the screen that shows it ─────────────
-- `kitchen_delivery_view` returns the order's money; this returns the one number
-- that changed meaning. A separate read rather than a restatement of a long
-- function: the same guard (the assigned captain, or an admin), the same
-- `security definer`, and a null when the delivery is not his to see.

create or replace function public.kitchen_delivery_due(p_request_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_order   public.kitchen_orders%rowtype;
  v_captain uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('error', 'not_signed_in');
  end if;

  select t.captain_id into v_captain
    from public.trips t
   where t.request_id = p_request_id
   limit 1;

  if not public.is_admin() and (v_captain is null or v_captain <> auth.uid()) then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_order
    from public.kitchen_orders o
   where o.request_id = p_request_id
   limit 1;

  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;

  return jsonb_build_object(
    'total', v_order.total,
    'paid_amount', v_order.paid_amount,
    -- The money in his hand. Never `total`.
    'due_amount', v_order.due_amount,
    'due_method', v_order.due_method
  );
end $$;

revoke all on function public.kitchen_delivery_due(uuid) from public, anon;
grant execute on function public.kitchen_delivery_due(uuid) to authenticated;
