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

-- Rows written before this file are paid in full, which is what they were.
update public.kitchen_orders
   set paid_percent = 100,
       paid_amount = total,
       due_amount = 0
 where paid_amount = 0 and due_amount = 0 and total > 0;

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

create or replace function public.place_kitchen_order(
  p_kitchen_id      uuid,
  p_items           jsonb,
  p_address         jsonb,
  p_payment_method  text,
  p_delivery_slot   text default null,
  p_coupon_code     text default null,
  p_idempotency_key text default null,
  p_scheduled_at    timestamptz default null,
  p_notes           text default null,
  p_paid_percent    integer default 100
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id     uuid := auth.uid();
  v_kitchen     public.kitchens%rowtype;
  v_subtotal    numeric(10, 2) := 0;
  v_discount    numeric(10, 2) := 0;
  v_total       numeric(10, 2);
  v_commission  numeric(10, 2);
  v_paid        numeric(10, 2);
  v_due         numeric(10, 2);
  v_order_id    uuid;
  v_coupon      jsonb;
  v_wallet      public.wallets%rowtype;
  v_allowed     integer[];
  v_percent     integer := coalesce(p_paid_percent, 100);
begin
  if v_user_id is null then
    return jsonb_build_object('error', 'not_signed_in');
  end if;

  select * into v_kitchen from public.kitchens where id = p_kitchen_id;
  if not found then
    return jsonb_build_object('error', 'kitchen_not_found');
  end if;

  -- The subtotal is computed from the dishes' own prices, never from the client.
  select coalesce(sum((item ->> 'qty')::int * d.price), 0)
    into v_subtotal
    from jsonb_array_elements(p_items) as item
    join public.kitchen_dishes d
      on d.id = (item ->> 'dish_id')::uuid
     and d.kitchen_id = p_kitchen_id
   where coalesce((item ->> 'qty')::int, 0) > 0;

  if v_subtotal <= 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;
  if v_subtotal < v_kitchen.min_order then
    return jsonb_build_object('error', 'below_min_order', 'min_order', v_kitchen.min_order);
  end if;

  if p_coupon_code is not null and p_coupon_code <> '' then
    select to_jsonb(r) into v_coupon from public.validate_promo(p_coupon_code, v_subtotal) r;
    if coalesce((v_coupon ->> 'valid')::boolean, false) is true then
      v_discount := coalesce((v_coupon ->> 'discount')::numeric, 0);
    else
      return v_coupon;
    end if;
  end if;

  v_total := v_subtotal + v_kitchen.delivery_fee + v_kitchen.service_fee - v_discount;
  v_commission := round(v_subtotal * v_kitchen.commission_pct / 100.0, 2);

  -- The percentage has to be one the admin offers. A client that sends 1% is
  -- refused rather than allowed to leave the platform carrying the order.
  v_allowed := public.kitchen_payment_percentages();
  if not (v_percent = any (v_allowed)) then
    return jsonb_build_object(
      'error', 'invalid_paid_percent',
      'allowed', to_jsonb(v_allowed)
    );
  end if;

  -- Rounded to the piastre, and the remainder takes the rounding, so the two
  -- numbers always add back to the total exactly.
  v_paid := round(v_total * v_percent / 100.0, 2);
  v_due  := v_total - v_paid;

  if p_payment_method = 'wallet' and v_paid > 0 then
    select * into v_wallet from public.wallets where user_id = v_user_id for update;
    if not found then
      return jsonb_build_object('error', 'wallet_not_found');
    end if;
    if v_wallet.balance < v_paid then
      return jsonb_build_object('error', 'insufficient_balance',
                                'balance', v_wallet.balance, 'due_now', v_paid);
    end if;
  end if;

  insert into public.kitchen_orders (
    user_id, kitchen_id, items, subtotal, delivery_fee, service_fee, discount, total,
    commission_pct, commission_amount, address, payment_method, status,
    slot_label, scheduled_at, notes, coupon_code,
    paid_percent, paid_amount, due_amount, due_method
  ) values (
    v_user_id, p_kitchen_id, p_items, v_subtotal, v_kitchen.delivery_fee,
    v_kitchen.service_fee, v_discount, v_total,
    v_kitchen.commission_pct, v_commission, p_address, p_payment_method, 'pending',
    p_delivery_slot, p_scheduled_at, p_notes, nullif(trim(p_coupon_code), ''),
    v_percent, v_paid, v_due,
    case when v_due > 0 then 'cash' else p_payment_method end
  ) returning id into v_order_id;

  -- Only the prepaid part leaves the wallet. The remainder is not a debt the
  -- wallet owes; it is money the captain collects at the door.
  if p_payment_method = 'wallet' and v_paid > 0 then
    update public.wallets
       set balance = balance - v_paid, updated_at = now()
     where user_id = v_user_id;
    insert into public.transactions (user_id, type, amount, status, ref, note)
    values (v_user_id, 'adjustment', -v_paid, 'completed',
            'kitchen_order:' || v_order_id::text,
            'دفع أكل بيتي #' || v_order_id::text);
  end if;

  return jsonb_build_object(
    'order_id', v_order_id,
    'total', v_total,
    'paid_percent', v_percent,
    'paid_amount', v_paid,
    'due_amount', v_due
  );
end $$;

revoke all on function public.place_kitchen_order(
  uuid, jsonb, jsonb, text, text, text, text, timestamptz, text, integer
) from public, anon;
grant execute on function public.place_kitchen_order(
  uuid, jsonb, jsonb, text, text, text, text, timestamptz, text, integer
) to authenticated;
