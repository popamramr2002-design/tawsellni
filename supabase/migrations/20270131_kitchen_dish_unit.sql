-- ═══════════════════════════════════════════════════════════════════════════
-- 20270131_kitchen_dish_unit.sql — a price needs a unit
-- ═══════════════════════════════════════════════════════════════════════════
-- «120 ج.م» alone says nothing when the alternative is 120 for a kilo or 120 for
-- a plate. The reference screen the owner is comparing against prints a unit on
-- every dish; ours had nowhere to keep one.
--
-- Confirmed against the live database before this was written:
--   kitchen_dishes?select=unit → 42703, «column kitchen_dishes.unit does not exist»
-- so this is a missing column, not a missing control.
--
-- The column is NOT NULL with a default because every existing row has to get a
-- value, and 'كيلو' is what the kitchen sells by today (ملوخية, 50.00). The
-- default is a starting point for the form, not a rule: free text is allowed.
--
-- The view is dropped and recreated rather than replaced: `create or replace
-- view` can only append columns, and inserting `unit` in the middle of the list
-- is exactly what it refuses. security_invoker is restated because dropping the
-- view drops its options with it, and losing that flag would quietly turn the
-- customer's menu back into an owner-rights read — the same trap as 20270129.
-- ═══════════════════════════════════════════════════════════════════════════

alter table public.kitchen_dishes
  add column if not exists unit text not null default 'كيلو';

comment on column public.kitchen_dishes.unit is
  'How the dish is sold: كيلو, طبق, صينية. Free text, because a home kitchen sells by whatever it fills.';

drop view if exists public.kitchen_menu;

create view public.kitchen_menu
with (security_invoker = true) as
select
  d.id,
  d.kitchen_id,
  d.name,
  d.description,
  d.section,
  d.price,
  d.unit,
  d.photo_url,
  d.available,
  d.sort_order
from public.kitchen_dishes d
join public.kitchens k on k.id = d.kitchen_id
where k.status = 'active';

comment on view public.kitchen_menu is
  'Public menu of an active kitchen: dish name, description, section, price, unit, photo, availability, sort order. security_invoker, so it obeys the caller''s RLS on kitchens and kitchen_dishes; the select policy on kitchens scoped to status=''active'' (20270124) is what lets a signed-out visitor read it. Unavailable dishes stay in: the screen greys them out rather than hiding them.';

grant select on public.kitchen_menu to anon, authenticated;
revoke all on public.kitchen_menu from public;
