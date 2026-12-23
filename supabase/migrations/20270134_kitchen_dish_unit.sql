-- 20270134_kitchen_dish_unit.sql — a price needs a unit
--
-- kitchen_dishes had price and no unit, so a cook could set a number but not say
-- what it buys: كيلو or طبق. Measured against production before this file:
-- kitchen_dishes?select=unit answered 42703, «column kitchen_dishes.unit does not
-- exist».
--
-- Two traps handled here rather than discovered later:
--   1. `drop view` drops the view's reloptions with it. kitchen_menu is
--      security_invoker since 20270124, so the option is restated — a view that
--      comes back owner-rights ignores RLS on kitchens and anon reads every
--      kitchen, active or not. This is the same trap 20270129 set.
--   2. The drop also drops the grants, and the project's default privileges hand
--      ALL back to anon and authenticated on any new object. 20270130 removed the
--      write grants on this view; without the revoke below they would return with
--      the recreate. So the revoke is repeated here on purpose.

alter table public.kitchen_dishes
  add column if not exists unit text not null default 'كيلو';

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

grant select on public.kitchen_menu to anon, authenticated;
revoke insert, update, delete, truncate, references, trigger
  on public.kitchen_menu from anon, authenticated;
