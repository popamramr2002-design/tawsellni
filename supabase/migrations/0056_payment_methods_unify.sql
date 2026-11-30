-- 0056_payment_methods_unify.sql
--
-- Migration 0055 opened the payment catalogue to `requests` and
-- `school_subscriptions` (and to the grocery RPC). Three writers were
-- still outside it, so the dashboard could enable a method the backend refused:
--
--   * `grocery_orders.payment_method` (0035) — plain `text not null default 'cash'`,
--     guarded only inside `place_grocery_order`. Any direct insert stored any string.
--   * `shipments.payment_method` (0033) — plain `text not null default 'cash'`, no
--     constraint at all. (`payment_channel` — who settles the freight — is a
--     separate three-value enum and stays untouched: a parcel paid on delivery can
--     still have been booked with «فيزا».)
--   * `school_invoices.payment_method` (0027) — plain `text`, stamped by
--     `pay_school_invoice` (0036) with whatever the client sent.
--
-- `market_orders` (0001) is **not** on this list because it has no
-- `payment_method` column: a طازة order pays through the `requests` row it points
-- at, and that row has been constrained since 0055. (The first draft of 0055
-- assumed the column existed and aborted on 42703; see DEBT-076.)
--
-- This file closes all three, and gives `pay_school_invoice` the same guard the
-- grocery RPC already has: the code must exist in `payment_methods` AND be
-- `active`. There is no `place_school_subscription` function in this schema — the
-- school writers are `school_subscriptions` (a table, constrained by 0055) and
-- `pay_school_invoice` (rewritten below).
--
-- Canonical codes are the fifteen seeded in 0028:
--   vodafone, orange, etisalat, we, instapay, fawry, visa, mastercard, meeza,
--   apple, google, cash, wallet, valu, points
--
-- Legacy spellings (`card`, `vodafone_cash`, `loyalty_points`, …) are rewritten by
-- `normalize_payment_method` (0055) before the constraints are added, and are
-- accepted at runtime by both RPCs, so an older build keeps working.
--
-- Everything here is idempotent and additive: no column, row or table is dropped.
-- Verify with supabase/verify_0056.sql; exercise the RPCs with
-- supabase/test_0056_payment_rpc.sql (transactional, rolled back).

-- =============================================================================
-- ONE TRANSACTION. Everything below runs between `begin` and `commit`: if one
-- constraint fails (a legacy row 0055 did not normalise, a lock, a typo), the
-- whole file rolls back and the database stays on the pre-0056 state instead of
-- carrying some constraints and not others. Keep both lines when pasting —
-- PostgreSQL DDL is transactional, nothing here needs to run outside a block.
-- =============================================================================
begin;

-- =============================================================================
-- 1. Legacy spellings first, so the constraints can be created on a live row set.
--    (0055 already ran this for the same five tables; repeating it here keeps the
--    file correct on its own and costs one indexed pass per table. `market_orders`
--    is not among them — it has no `payment_method` column, see the header.)
-- =============================================================================
do $$
declare
  t text;
begin
  -- Resolved from the catalogue, not hardcoded: `market_orders` has no
  -- `payment_method` column, and an `execute` on it aborts the migration (42703).
  for t in
    select c.table_name
      from information_schema.columns c
     where c.table_schema = 'public'
       and c.column_name = 'payment_method'
       and c.table_name = any (array['grocery_orders', 'shipments', 'school_invoices',
                                     'requests', 'school_subscriptions'])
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

-- =============================================================================
-- 2. Grocery orders — the table, not only the RPC.
--    `not null default 'cash'`, so no null branch is needed.
-- =============================================================================
alter table public.grocery_orders
  drop constraint if exists grocery_orders_payment_method_check;
alter table public.grocery_orders
  add constraint grocery_orders_payment_method_check
  check (
    payment_method in (
      'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
      'visa', 'mastercard', 'meeza', 'apple', 'google',
      'cash', 'wallet', 'valu', 'points'
    )
  );

comment on constraint grocery_orders_payment_method_check on public.grocery_orders is
  'The fifteen codes from payment_methods (0028). The RPC additionally requires '
  'the code to be active; this check stops a direct insert of an unknown string.';

-- =============================================================================
-- 3. Shipments — the rider's chosen method (not the settlement channel).
--    `not null default 'cash'`; the null branch is defensive only.
-- =============================================================================
alter table public.shipments
  drop constraint if exists shipments_payment_method_check;
alter table public.shipments
  add constraint shipments_payment_method_check
  check (
    payment_method is null
    or payment_method in (
      'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
      'visa', 'mastercard', 'meeza', 'apple', 'google',
      'cash', 'wallet', 'valu', 'points'
    )
  );

comment on constraint shipments_payment_method_check on public.shipments is
  'How the sender pays for the parcel. `payment_channel` (wallet / cod / prepaid) '
  'answers the different question of who settles the freight.';

-- =============================================================================
-- 4. School invoices — the table `pay_school_invoice` stamps.
-- =============================================================================
alter table public.school_invoices
  drop constraint if exists school_invoices_payment_method_check;
alter table public.school_invoices
  add constraint school_invoices_payment_method_check
  check (
    payment_method in (
      'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
      'visa', 'mastercard', 'meeza', 'apple', 'google',
      'cash', 'wallet', 'valu', 'points'
    )
  );

comment on constraint school_invoices_payment_method_check on public.school_invoices is
  'The fifteen codes from payment_methods (0028).';

-- =============================================================================
-- 5. `pay_school_invoice` — validate the method the way the grocery RPC does.
--
--    Two changes only (everything else is 0036 line for line):
--      * the method is normalised and must be active in `payment_methods`, so a
--        code the dashboard disabled cannot be forced through a direct call;
--      * the guard runs before the update, so an invalid method raises
--        `invalid_payment_method` instead of a misleading `invoice_not_payable`.
--    The invoice is still fetched only by its owner, and the amount is still the
--    server-stored one — the caller never sends money.
-- =============================================================================
create or replace function public.pay_school_invoice(p_invoice uuid, p_method text)
returns public.school_invoices
language plpgsql
security definer
set search_path = public
as $$
declare
  v_method text := coalesce(public.normalize_payment_method(p_method), 'cash');
  paid public.school_invoices;
begin
  if not public.payment_method_enabled(v_method) then
    raise exception 'invalid_payment_method'
      using errcode = 'P0001',
            hint = 'طريقة الدفع غير مدعومة أو معطّلة من الإدارة: ' || v_method;
  end if;

  update public.school_invoices
     set status = 'paid',
         paid_at = now(),
         payment_method = v_method
   where id = p_invoice
     and guardian_id = auth.uid()
     and status <> 'paid'
  returning * into paid;

  if paid.id is null then
    raise exception 'invoice_not_payable' using errcode = 'P0001';
  end if;

  return paid;
end;
$$;

revoke all on function public.pay_school_invoice(uuid, text) from public;
grant execute on function public.pay_school_invoice(uuid, text) to authenticated;

-- =============================================================================
-- 6. Receipt.
-- =============================================================================
do $$
begin
  raise notice
    '0056 applied: grocery_orders, shipments and school_invoices now accept the fifteen catalogue codes; pay_school_invoice checks payment_methods.active';
end $$;

-- All or nothing: everything above is committed here, or none of it is.
commit;
