-- ═══════════════════════════════════════════════════════════════════════════
-- 20270114_kitchen_menu_view.sql — the public face of a kitchen's menu
-- ═══════════════════════════════════════════════════════════════════════════
-- Why a view: `kitchen_dishes` cannot be read by a signed-out visitor. Its one
-- public-facing policy asks `exists (select 1 from kitchens where status =
-- 'active')`, and that subquery runs as the caller, so for anon it is filtered
-- by the RLS on `kitchens`, which gives anon nothing. A visitor therefore sees
-- an empty menu, and the screen would look like a data problem.
--
-- This view is DELIBERATELY NOT `security_invoker`, exactly like `kitchen_cards`
-- next door: it runs as its owner, so it can read `kitchens` and
-- `kitchen_dishes` on the visitor's behalf and expose only the columns listed
-- below. That is the same trade the storefront already makes, and the same
-- two-step fix follows both views:
--
--   1. add a select policy on `kitchens` scoped to status = 'active';
--   2. flip `kitchen_menu` AND `kitchen_cards` to security_invoker in ONE
--      change, because they move together — flipping one alone empties the
--      storefront or the menu while the other keeps working.
--
-- The columns are the whole contract: dish name, price, photo, availability,
-- section, ordering. No phone, no address, no cook identity, nothing from
-- `kitchen_pickup`. If a column is not on this list it does not belong here.
--
-- `available = false` rows stay IN the view on purpose: the screen greys them
-- out as «خلص دلوقتي», and that is a real state a customer should see. A
-- kitchen that is out of one dish must not look like a kitchen that is closed.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace view public.kitchen_menu as
select
  d.id,
  d.kitchen_id,
  d.name,
  d.description,
  d.section,
  d.price,
  d.photo_url,
  d.available,
  d.sort_order
from public.kitchen_dishes d
join public.kitchens k on k.id = d.kitchen_id
where k.status = 'active';

comment on view public.kitchen_menu is
  'Public menu of an active kitchen: dish name, description, section, price, photo, availability, sort order. Deliberately not security_invoker (reads kitchens and kitchen_dishes as its owner) so a signed-out visitor can see a menu; the two-step fix is a select policy on kitchens scoped to status=''active'', then flipping this view and kitchen_cards together. Unavailable dishes stay in: the screen greys them out rather than hiding them.';

grant select on public.kitchen_menu to anon, authenticated;
revoke all on public.kitchen_menu from public;
