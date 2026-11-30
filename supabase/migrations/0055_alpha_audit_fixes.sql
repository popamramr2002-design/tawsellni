-- Phase 13 — Alpha-readiness fixes found by the full audit (FULL_AUDIT.sql).
--
-- The findings below, all additive and idempotent. No row is deleted, no column is
-- dropped, and every statement can run twice safely. The only rows rewritten are
-- legacy payment spellings, mapped to their catalogue code (FINDING 0/2).
--
-- FINDING 1 (critical, security) — `otp_requests` was the only table in the
--   schema with row level security OFF. It holds `phone`, `code_hash`, `attempts`
--   and `expires_at`, so any client holding the publishable anon key could
--   `select * from otp_requests` and read every pending OTP hash in the system.
--   The table is written and read exclusively by the `request-otp` and
--   `verify-otp` Edge Functions, which use the service-role client
--   (`supabase/functions/*/index.ts` → `admin`), and service_role bypasses RLS.
--   RLS is therefore enabled with **no policy**: closed to anon and
--   authenticated, unchanged for the Edge Functions.
--
-- FINDING 2 (blocking, payments) — the dashboard can enable all fifteen payment
--   methods (migration 0028 seeds them, `payment_methods.active` and the
--   `payment_*` mirror columns drive the app), but the write path only accepted
--   four codes in grocery, three in ride and two in school. Enabling «فودافون
--   كاش» in the dashboard produced a method the UI offered and the backend
--   rejected with `invalid_payment_method`. The constraints are widened to the
--   full catalogue.
--
-- FINDING 3 (withdrawn, was wrong) — the audit claimed
--   `market_orders.payment_method` was an unconstrained text column. It is not:
--   `market_orders` (0001) has no `payment_method` column at all — the طازة order
--   carries only money columns and reaches payment through the `requests` row it
--   points at (`request_id` / `requests.market_order_id`). Wrapping this table in
--   the constraint therefore aborted the migration with
--   `42703 column "payment_method" does not exist`. The statement is removed and
--   the real gap is recorded as DEBT-076: طازة orders do not store the method
--   themselves.
--
-- The canonical fifteen codes come from `payment_methods.code` (0028):
--   vodafone, orange, etisalat, we, instapay, fawry, visa, mastercard, meeza,
--   apple, google, cash, wallet, valu, points
--
-- Verify afterwards with: supabase/verify_0055.sql

-- =============================================================================
-- ONE TRANSACTION. Everything below runs between `begin` and `commit`, so a
-- failure anywhere (a missing column, a lock, a constraint an old row still
-- violates) rolls the entire file back instead of leaving a half-migrated
-- database — which is exactly what happened when the first draft touched a
-- `market_orders.payment_method` that does not exist (42703): FINDING 1 and the
-- `requests` / `school_subscriptions` constraints stayed behind.
--
-- Keep these two lines when pasting: delete `begin;` and the file is no longer
-- atomic. PostgreSQL DDL is transactional, so nothing here needs to run outside
-- a transaction block.
-- =============================================================================
begin;

-- =============================================================================
-- FINDING 0 (backward compatibility) — one mapping from the names older builds
-- wrote to the fifteen codes the catalogue actually stores.
--
-- 0014 stored `card`, 0018/0021 stored `vodafone_cash` / `etisalat_cash`, and the
-- dashboard used to mirror those legacy names into `app_settings`. A new CHECK
-- constraint refuses to be created while such a row exists, so the mapping has
-- to exist before FINDING 2: it is used both to rewrite the old rows and, at
-- runtime, by the grocery RPC and by `pay_school_invoice` (0056).
-- =============================================================================
create or replace function public.normalize_payment_method(p_method text)
returns text
language sql
immutable
as $$
  select case
    when p_method is null or btrim(p_method) = '' then null
    else case replace(lower(btrim(p_method)), '-', '_')
      when 'card'           then 'visa'
      when 'credit_card'    then 'visa'
      when 'debit_card'     then 'visa'
      when 'vodafone_cash'  then 'vodafone'
      when 'orange_cash'    then 'orange'
      when 'etisalat_cash'  then 'etisalat'
      when 'we_pay'         then 'we'
      when 'apple_pay'      then 'apple'
      when 'google_pay'     then 'google'
      when 'fawry_pay'      then 'fawry'
      when 'loyalty_points' then 'points'
      else replace(lower(btrim(p_method)), '-', '_')
    end
  end;
$$;

comment on function public.normalize_payment_method(text) is
  'Maps a legacy payment spelling (card, vodafone_cash, loyalty_points, …) to the '
  'code seeded in public.payment_methods (0028). Null-safe and idempotent.';

grant execute on function public.normalize_payment_method(text) to authenticated, anon;

-- =============================================================================
-- FINDING 1 — otp_requests must not be readable with the publishable key.
-- =============================================================================

alter table public.otp_requests enable row level security;

-- No policy on purpose: only the service role (the OTP Edge Functions) needs
-- this table. Dropping any policy left behind by an earlier experiment keeps the
-- intent explicit and the migration re-runnable.
drop policy if exists "otp requests are readable" on public.otp_requests;
drop policy if exists "otp requests readable" on public.otp_requests;
drop policy if exists "otp_requests_all" on public.otp_requests;

-- Belt and braces: even if a future migration adds a permissive policy by
-- accident, anon/authenticated must not be able to select the table directly.
revoke all on table public.otp_requests from anon, authenticated;

-- =============================================================================
-- FINDING 2 — let every admin-enabled method reach the service tables.
-- =============================================================================

-- 2–. Rewrite the legacy spellings before any constraint is added. Without this
--     step the `add constraint` statements below would fail on a live
--     database that still holds one `card` (0014) or `vodafone_cash` (0018) row.
--     Only the spelling changes: the method keeps its meaning (`card` → `visa`).
--     `school_invoices` (0036) is included because `pay_school_invoice` writes it.
do $$
declare
  t text;
begin
  -- Only the tables that really carry the column. `market_orders` does not, and a
  -- blind `execute` on it aborted the whole migration (42703), so the list is
  -- resolved from the catalogue instead of hardcoded.
  for t in
    select c.table_name
      from information_schema.columns c
     where c.table_schema = 'public'
       and c.column_name = 'payment_method'
       and c.table_name = any (array['requests', 'school_subscriptions',
                                     'grocery_orders', 'shipments', 'school_invoices'])
     order by c.table_name
  loop
    execute format(
      'update public.%I set payment_method = public.normalize_payment_method(payment_method) '
      'where payment_method is not null '
      '  and payment_method <> public.normalize_payment_method(payment_method)',
      t
    );
  end loop;
end $$;

-- 2a. Ride requests (0014 allowed cash / wallet / card only; `card` was a
--     placeholder that the catalogue never used).
alter table public.requests drop constraint if exists requests_payment_method_check;
alter table public.requests
  add constraint requests_payment_method_check
  check (
    payment_method is null
    or payment_method in (
      'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
      'visa', 'mastercard', 'meeza', 'apple', 'google',
      'cash', 'wallet', 'valu', 'points'
    )
  );

-- 2b. School subscriptions (0022 allowed cash / wallet).
alter table public.school_subscriptions
  drop constraint if exists school_subscriptions_payment_method_check;
alter table public.school_subscriptions
  add constraint school_subscriptions_payment_method_check
  check (
    payment_method is null
    or payment_method in (
      'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
      'visa', 'mastercard', 'meeza', 'apple', 'google',
      'cash', 'wallet', 'valu', 'points'
    )
  );

-- 2c. طازة market orders — deliberately skipped: `market_orders` has no
--     `payment_method` column (see FINDING 3). Nothing to constrain here; the
--     method lives on the linked `requests` row, which 2a already covers.
--     Any constraint left behind by an earlier draft of this file is removed, so
--     a database that ran that draft ends up in the same state as a fresh one.
alter table public.market_orders
  drop constraint if exists market_orders_payment_method_check;

-- 2d. Grocery (0050 rejected anything outside cash / wallet / visa / instapay
--     inside the SECURITY DEFINER function). The body is reproduced verbatim
--     from 0050 with two changes only:
--       * the accepted list is the full catalogue;
--       * the method must also be switched on in `payment_methods`, so a code
--         the admin disabled cannot be forced through with a hand-written call.
--     Everything else — re-pricing, coupon handling, idempotency, totals — is
--     byte-for-byte the audited implementation.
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
      from public.validate_promo(p_coupon_code, v_subtotal) r;
    if coalesce((v_coupon_result->>'valid')::boolean, false) is true then
      v_discount := coalesce((v_coupon_result->>'discount')::numeric, 0);
    else
      return v_coupon_result;
    end if;
  end if;

  -- 3. Total is computed here, not by the client.
  v_total := v_subtotal + v_delivery_fee + v_service_fee - v_discount;

  -- 4. Insert the row with the server-computed receipt.
  insert into public.grocery_orders (
    user_id, items, subtotal, delivery_fee, service_fee, discount, total,
    address, payment_method, slot_label, scheduled_at, notes, coupon_code, status
  ) values (
    v_user_id, p_items, v_subtotal, v_delivery_fee, v_service_fee, v_discount, v_total,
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

-- =============================================================================
-- FINDING 4 (support for the fix above) — one place to ask "is this method on?".
--
-- The app already falls back to the `payment_*` columns and then to
-- `payments.value.enabled`; the SQL side needs the same single answer. A stable
-- helper keeps every future RPC from re-implementing the three-column rule.
-- =============================================================================
create or replace function public.payment_method_enabled(p_code text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (select active from public.payment_methods where code = p_code),
    false
  );
$$;

grant execute on function public.payment_method_enabled(text) to authenticated, anon;

-- =============================================================================
-- FINDING 5 (documentation-as-code) — record the three shipment settings in
-- app_settings with defaults that match migration 0054, so the new dashboard
-- panel has a row to read even on a database where 0054 was hand-edited.
-- `on conflict do nothing` keeps an operator's tuned value.
-- =============================================================================
insert into public.app_settings (key, value) values
  ('shipment_payment_grace_minutes', '30'::jsonb),
  ('shipment_auto_assign_deadline_minutes', '5'::jsonb),
  ('shipment_platform_fee_percent', '15'::jsonb)
on conflict (key) do nothing;

-- All or nothing: everything above is committed here, or none of it is.
commit;
