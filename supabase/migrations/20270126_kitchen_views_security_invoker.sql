-- ═══════════════════════════════════════════════════════════════════════════
-- 20270126_kitchen_views_security_invoker.sql — the views obey the caller
-- ═══════════════════════════════════════════════════════════════════════════
-- `kitchen_cards` and `kitchen_menu` were both owned by postgres and neither
-- carried `security_invoker`, so both ran as their owner: a select from the
-- view read `kitchens` and `kitchen_dishes` with the owner's rights and ignored
-- the RLS on those tables entirely. Tonight that was harmless — the only
-- customer-visible fields are the ones the views expose — but it is the wrong
-- shape, and it is the shape that turns into a leak the day someone adds a
-- column.
--
-- THE ORDER MATTERS AND IS THE WHOLE POINT OF THIS FILE.
-- Flipping the views first would empty the storefront for every signed-out
-- visitor, because anon has no select policy on `kitchens` at all. So the
-- policy comes first, scoped to exactly what a customer may see — active
-- kitchens — and only then are both views flipped together. They move as one:
-- flipping one alone leaves the storefront or the menu dark while the other
-- keeps working.
--
-- After this, anon reads a card only for a kitchen whose status is 'active',
-- enforced by the database rather than by the view's WHERE clause.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. What a customer may read about a kitchen: the active ones ───────────
drop policy if exists "active kitchens are public" on public.kitchens;
create policy "active kitchens are public" on public.kitchens
  for select
  to anon, authenticated
  using (status = 'active');

-- ── 2. Now the views may obey the caller ───────────────────────────────────
alter view public.kitchen_cards set (security_invoker = true);
alter view public.kitchen_menu set (security_invoker = true);
