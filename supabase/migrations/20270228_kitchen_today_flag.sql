-- ═══════════════════════════════════════════════════════════════════════════
-- 20270216_kitchen_today_flag.sql — «أصناف النهارده», separate from availability
-- ═══════════════════════════════════════════════════════════════════════════
-- Two different things a cook needs to say about a dish, and the app could only
-- say one of them:
--
--   * `available` — she is cooking it at all. Off means out of stock today.
--   * `is_today`  — she cooked it **today**, and it is what the customer should
--                   see first.
--
-- A dish can be on the menu, available, and not cooked today; it can also be
-- today's and sold out by noon. One flag cannot hold both, which is why this is a
-- second column rather than a reinterpretation of the first.
--
-- The customer's filter reads it, so it has to be on `kitchen_menu` as well. The
-- view is replaced, not dropped: `create or replace view` can append a column at
-- the end, and this one is appended. Recreating it would need the security_invoker
-- option restated, and a view that loses it silently becomes an owner-rights read.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

alter table public.kitchen_dishes
  add column if not exists is_today boolean not null default false;

comment on column public.kitchen_dishes.is_today is
  'She cooked it today. Separate from `available`: a dish can be on the menu and not today, or today and sold out (20270216).';

-- The customer's filter is `is_today = true` for one kitchen at a time, so the
-- index is partial: it only ever holds today's dishes.
create index if not exists kitchen_dishes_today_idx
  on public.kitchen_dishes (kitchen_id)
  where is_today;

create or replace view public.kitchen_menu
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
  d.sort_order,
  d.is_today
from public.kitchen_dishes d
join public.kitchens k on k.id = d.kitchen_id
where k.status = 'active';

comment on view public.kitchen_menu is
  'Public menu of an active kitchen: name, description, section, price, unit, photo, availability, sort order, today (20270216). security_invoker, so it obeys the caller''s RLS. Unavailable dishes stay in: the screen greys them out rather than hiding them.';

grant select on public.kitchen_menu to anon, authenticated;
revoke insert, update, delete, truncate on public.kitchen_menu from anon, authenticated;
revoke all on public.kitchen_menu from public;
