-- الملف 05 من 07
-- مواعيد شغل المطبخ: الأيام والساعات، والقفل برة المواعيد، وإمتى بيفتح تاني.
--
-- لو ظهر خطأ، وقف هنا وابعتلي الرسالة — متكملش.
-- الملف ده لوحده كامل، ولو شغّلته تاني مش بيعمل حاجة (idempotent).

-- 20270166_kitchen_hours.sql — the days and hours she cooks
--
-- Their own cooks complain that a kitchen cannot set its own opening hours. Ours
-- had one boolean (`kitchens.is_open`) and nothing else, so «open» meant «whatever
-- she remembered to toggle», and a woman who cooks six in the evening to two in
-- the morning had no way to say so.
--
-- The shape:
--
--   kitchen_hours(kitchen_id, weekday, opens_at, closes_at)  one row per day she
--                                                            cooks; 0 = Sunday
--   set_kitchen_hours(...)   the one writer, member or admin
--   kitchen_open_now(...)    the single answer every screen and the order door use
--   kitchen_opens_next_at(...) when she next opens, correct across the week
--
-- Three rules the owner set, and each one is why a line below exists:
--
--   1. **A kitchen with no schedule rows is never told it is closed.** No rows
--      means `is_open` alone decides, exactly as it does tonight, so every
--      kitchen that exists today behaves the same after this file runs. That is
--      also the migration path: she opts into hours by setting them.
--   2. **Overnight windows are normal here.** `closes_at <= opens_at` means the
--      window runs past midnight, and the check looks at yesterday's window as
--      well as today's, or a kitchen open 18:00–02:00 would report closed at
--      00:30 — the busiest half hour of its night.
--   3. **The toggle stays, and it is an AND.** Hours are the frame; the switch is
--      her closing early. Either one shut means shut.
--
-- Verification: syntax check only. Applied by the database owner, after
-- 20270110 (which owns `set_kitchen_open`) and 20270139 (the current
-- `kitchen_cards` definition this file recreates).

-- ── 1. Her week ────────────────────────────────────────────────────────────
create table if not exists public.kitchen_hours (
  kitchen_id uuid not null references public.kitchens(id) on delete cascade,
  -- 0 = Sunday, matching `extract(dow from ...)`.
  weekday smallint not null check (weekday between 0 and 6),
  opens_at time not null,
  closes_at time not null,
  created_at timestamptz not null default now(),
  primary key (kitchen_id, weekday)
);

alter table public.kitchen_hours enable row level security;

drop policy if exists "a cook reads her hours" on public.kitchen_hours;
create policy "a cook reads her hours" on public.kitchen_hours
  for select using (is_kitchen_member(kitchen_id) or is_admin());

-- No write policy on purpose: her schedule moves through the function, so no
-- screen can invent a day the arithmetic below does not handle.

-- ── 2. The one writer ──────────────────────────────────────────────────────
create or replace function public.set_kitchen_hours(p_kitchen_id uuid, p_days jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_day jsonb;
  v_weekday integer;
  v_opens time;
  v_closes time;
  v_count integer := 0;
begin
  if not (is_admin() or is_kitchen_member(p_kitchen_id)) then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  if not exists (select 1 from public.kitchens where id = p_kitchen_id) then
    return jsonb_build_object('error', 'kitchen_not_found');
  end if;
  if p_days is null or jsonb_typeof(p_days) <> 'array' then
    return jsonb_build_object('error', 'invalid_days');
  end if;

  -- Validate everything before deleting anything: a half-applied week is a
  -- kitchen that is closed on a day she cooks.
  for v_day in select * from jsonb_array_elements(p_days) loop
    begin
      v_weekday := (v_day->>'weekday')::integer;
      v_opens := (v_day->>'opens_at')::time;
      v_closes := (v_day->>'closes_at')::time;
    exception when others then
      return jsonb_build_object('error', 'invalid_day', 'day', v_day);
    end;
    if v_weekday is null or v_weekday < 0 or v_weekday > 6 then
      return jsonb_build_object('error', 'invalid_weekday', 'day', v_day);
    end if;
    if v_opens is null or v_closes is null then
      return jsonb_build_object('error', 'invalid_hours', 'day', v_day);
    end if;
    if v_opens = v_closes then
      -- A zero-length window is a day she does not cook, and the way to say that
      -- is to leave the day out.
      return jsonb_build_object('error', 'empty_window', 'day', v_day);
    end if;
  end loop;

  delete from public.kitchen_hours where kitchen_id = p_kitchen_id;

  for v_day in select * from jsonb_array_elements(p_days) loop
    insert into public.kitchen_hours (kitchen_id, weekday, opens_at, closes_at)
    values (
      p_kitchen_id,
      (v_day->>'weekday')::integer,
      (v_day->>'opens_at')::time,
      (v_day->>'closes_at')::time
    )
    on conflict (kitchen_id, weekday) do update
      set opens_at = excluded.opens_at,
          closes_at = excluded.closes_at;
    v_count := v_count + 1;
  end loop;

  return jsonb_build_object('kitchen_id', p_kitchen_id, 'days', v_count);
end $$;

revoke all on function public.set_kitchen_hours(uuid, jsonb) from public, anon;
grant execute on function public.set_kitchen_hours(uuid, jsonb) to authenticated;

-- ── 3. Is she cooking right now? ───────────────────────────────────────────
-- The one answer. Every screen that needs it calls this rather than repeating
-- the arithmetic, and `place_kitchen_order` refuses with the same function, so
-- the storefront and the order door can never disagree.
create or replace function public.kitchen_open_now(p_kitchen_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with t as (
    select (now() at time zone 'Africa/Cairo') as local_now
  )
  select case
    -- No kitchen row: nothing is open.
    when not exists (select 1 from public.kitchens where id = p_kitchen_id and is_open)
      then false
    -- Rule 1: no schedule means the switch decides, exactly as before.
    when not exists (select 1 from public.kitchen_hours where kitchen_id = p_kitchen_id)
      then true
    else exists (
      select 1
        from public.kitchen_hours h
        cross join t
       where h.kitchen_id = p_kitchen_id
         and (
           -- Today's window that ends today.
           (
             h.weekday = extract(dow from t.local_now)::smallint
             and h.closes_at > h.opens_at
             and t.local_now::time >= h.opens_at
             and t.local_now::time < h.closes_at
           )
           -- Today's window that runs past midnight, after it opened.
           or (
             h.weekday = extract(dow from t.local_now)::smallint
             and h.closes_at <= h.opens_at
             and t.local_now::time >= h.opens_at
           )
           -- Yesterday's window that runs past midnight, before it closed.
           -- Rule 2: without this a 18:00-02:00 kitchen is closed at 00:30.
           or (
             h.weekday = ((extract(dow from t.local_now)::smallint + 6) % 7)
             and h.closes_at <= h.opens_at
             and t.local_now::time < h.closes_at
           )
         )
    )
  end;
$$;

revoke all on function public.kitchen_open_now(uuid) from public, anon;
grant execute on function public.kitchen_open_now(uuid) to authenticated, anon;

-- ── 4. When does she open next? ────────────────────────────────────────────
-- Correct across the week, which is the one place this feature can be wrong in a
-- way nobody notices: if she does not cook tomorrow, the answer is Thursday, not
-- tomorrow at midnight. A day with no row is simply not a candidate.
create or replace function public.kitchen_opens_next_at(p_kitchen_id uuid)
returns timestamptz
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with t as (
    select now() as ts, (now() at time zone 'Africa/Cairo') as local_now
  ),
  horizon as (
    select generate_series(0, 7) as offset
  ),
  candidate as (
    select ((t.local_now::date + h.offset) + kh.opens_at) as opens_local
      from horizon h
      join t on true
      join public.kitchen_hours kh
        on kh.kitchen_id = p_kitchen_id
       and kh.weekday = extract(dow from (t.local_now::date + h.offset))::smallint
  )
  select min((c.opens_local at time zone 'Africa/Cairo'))
    from candidate c
   cross join t
   where (c.opens_local at time zone 'Africa/Cairo') > t.ts;
$$;

revoke all on function public.kitchen_opens_next_at(uuid) from public, anon;
grant execute on function public.kitchen_opens_next_at(uuid) to authenticated, anon;

-- ── 5. What the customer sees ──────────────────────────────────────────────
-- `kitchen_cards` is the only customer-facing projection of `kitchens`, so the
-- two new answers have to travel through it. A closed kitchen keeps its card and
-- says when it opens: it never disappears because of a clock.
drop view if exists public.kitchen_cards;

create view public.kitchen_cards
with (security_invoker = true) as
select
  k.id,
  k.name,
  k.area,
  k.city,
  k.description,
  k.cover_url,
  k.cook_portrait_url,
  k.photo_urls,
  k.is_open,
  public.kitchen_open_now(k.id) as is_open_now,
  public.kitchen_opens_next_at(k.id) as opens_next_at,
  k.min_order,
  k.delivery_fee,
  k.service_fee,
  k.prep_minutes,
  k.sort_order,
  k.created_at
from public.kitchens k
where k.status = 'active';

-- Same posture as 20270130 and 20270139: read only, and nothing for the public
-- role. A recreated view inherits the schema default ACL, so the revoke is `all`
-- and the single grant puts SELECT back.
revoke all on public.kitchen_cards from public;
revoke all on public.kitchen_cards from anon, authenticated;
grant select on public.kitchen_cards to anon, authenticated;

-- ── 6. The order door ──────────────────────────────────────────────────────
-- `place_kitchen_order`, restated so its closed check is the same function the
-- storefront reads. Nothing else in the body changes.
CREATE OR REPLACE FUNCTION public.place_kitchen_order(p_kitchen_id uuid, p_items jsonb, p_address jsonb, p_payment_method text, p_delivery_slot text DEFAULT NULL::text, p_coupon_code text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text, p_scheduled_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_notes text DEFAULT NULL::text)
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

  v_total := v_subtotal + v_kitchen.delivery_fee + v_kitchen.service_fee - v_discount;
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
    slot_label, scheduled_at, notes, coupon_code
  ) values (
    v_user_id, p_kitchen_id, p_items, v_subtotal, v_kitchen.delivery_fee,
    v_kitchen.service_fee, v_discount, v_total,
    v_kitchen.commission_pct, v_commission, p_address, p_payment_method, 'pending',
    p_delivery_slot, p_scheduled_at, p_notes, nullif(trim(p_coupon_code), '')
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
        'delivery_fee', v_kitchen.delivery_fee, 'service_fee', v_kitchen.service_fee,
        'discount', v_discount, 'total', v_total, 'status', 'pending'
      )
    )
    on conflict (key) do nothing;
  end if;

  return jsonb_build_object(
    'order_id', v_order_id,
    'subtotal', v_subtotal,
    'delivery_fee', v_kitchen.delivery_fee,
    'service_fee', v_kitchen.service_fee,
    'discount', v_discount,
    'total', v_total,
    'balance_after', case when p_payment_method = 'wallet'
      then (select balance from public.wallets where user_id = v_user_id) else null end,
    'status', 'pending'
  );
end $function$
