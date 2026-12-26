-- 20270332_kitchen_menu_prep_minutes.sql — the customer menu view gets back the
-- column it never selected.
--
-- The customer menu view dropped `prep_minutes`.
--
-- `kitchen_dishes.prep_minutes` exists (nullable) and the app asks for it on the
-- public menu read: `supabase_kitchen_repository.dart` builds `_dishColumns` with
-- it and reads the view, not the table. The view never selected it, so every
-- PostgREST call came back 42703 ("column kitchen_menu.prep_minutes does not
-- exist") and the customer's kitchen screen rendered «تعذّر التحميل — خطأ في
-- الخادم» for every kitchen — the shop was shut while the data was fine.
--
-- The fix belongs here and not in Dart: the column is a dish fact, the table has
-- it, and the view is what the app is allowed to read. The app keeps asking.
--
-- `create or replace view` may only append, so `prep_minutes` goes last and the
-- existing column order (20270161) is unchanged.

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
  d.parent_id,
  d.photo_url,
  d.available,
  d.sort_order,
  d.prep_minutes
from public.kitchen_dishes d
join public.kitchens k on k.id = d.kitchen_id
where k.status = 'active';

comment on view public.kitchen_menu is
  'Public menu of an active kitchen: name, description, section, price, unit, the head dish a unit belongs to, photo, availability, sort order, and how long the dish takes to cook. security_invoker, so it obeys the caller''s RLS. Unavailable dishes stay in: the screen greys them out rather than hiding them.';

grant select on public.kitchen_menu to anon, authenticated;
revoke insert, update, delete, truncate on public.kitchen_menu from anon, authenticated;
revoke all on public.kitchen_menu from public;
