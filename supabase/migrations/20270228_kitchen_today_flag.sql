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
-- The customer's browse needs the flag too. It gets a view of its own rather than
-- a column on `kitchen_menu`: production's menu view has columns this fork never
-- saw, and `create or replace view` cannot rename one, so touching it here would
-- either fail (as the replay showed) or take those columns away from the screens
-- that read them.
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

-- The customer's browse needs the flag, but `kitchen_menu` is **not** rebuilt
-- here. Production's view has columns this fork never saw (the replay found
-- `parent_id` where this file wanted `photo_url`), and `create or replace view`
-- cannot rename a column — dropping it to recreate it would take those columns
-- away from screens that read them. So the flag gets its own view, small and
-- additive, and the app joins it onto the menu it already has.
create or replace view public.kitchen_dish_today
with (security_invoker = true) as
select
  d.id,
  d.kitchen_id,
  d.is_today
from public.kitchen_dishes d
join public.kitchens k on k.id = d.kitchen_id
where k.status = 'active';

comment on view public.kitchen_dish_today is
  'Which dishes are cooked today, per kitchen (20270216). A view of its own rather than a column on kitchen_menu, because that view is not this branch''s to rebuild.';

grant select on public.kitchen_dish_today to anon, authenticated;
revoke insert, update, delete, truncate on public.kitchen_dish_today from anon, authenticated;
revoke all on public.kitchen_dish_today from public;
