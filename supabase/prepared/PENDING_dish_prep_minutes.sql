-- ═══════════════════════════════════════════════════════════════════════════
-- PENDING_dish_prep_minutes.sql — how long a dish takes, on the dish
-- ═══════════════════════════════════════════════════════════════════════════
-- «اختيار صنفين صنف مدتة ٤٠ دقيقة وصنف مدة ٥٠ دقيقة اذن مدة تحضير الاوردر ٥٠
-- دقيقة» — the order takes as long as its slowest dish, not the sum and not the
-- average. That needs a time per dish, which does not exist yet: the kitchen has
-- one `kitchens.prep_minutes`, and it is the cook's own estimate for the kitchen
-- as a whole, not for a dish.
--
-- The number is **null when nobody set it**, never 0. A zero would make the
-- order's estimate the minimum of everything else, which is a promise the kitchen
-- cannot keep. The dish screen refuses a dish with no time for the same reason it
-- refuses a dish with no unit; the column only makes sure the value that reaches
-- it is a real one.
--
-- Nothing is snapshotted onto the order: the estimate is computed from the dishes
-- every time it is read, so changing one dish moves every open order's estimate
-- and no second editable copy of the same duration exists anywhere.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The column ──────────────────────────────────────────────────────────
alter table public.kitchen_dishes
  add column if not exists prep_minutes integer;

comment on column public.kitchen_dishes.prep_minutes is
  'How long this dish takes to make, in minutes. Null means nobody set it — never 0, which would read as "instant" and pull the order estimate down.';

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'kitchen_dishes_prep_minutes_range'
  ) then
    alter table public.kitchen_dishes
      add constraint kitchen_dishes_prep_minutes_range
      check (prep_minutes is null or (prep_minutes >= 1 and prep_minutes <= 240));
  end if;
end $$;

-- ── 2. The customer's menu carries it ──────────────────────────────────────
-- Appended at the end: `create or replace view` can only add columns, and the
-- order of the existing ones is what every caller reads.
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
  'Public menu of an active kitchen: name, description, section, price, unit, the head dish a unit belongs to, photo, availability, sort order, and how long the dish takes. security_invoker, so it obeys the caller''s RLS. Unavailable dishes stay in: the screen greys them out rather than hiding them.';

grant select on public.kitchen_menu to anon, authenticated;
revoke insert, update, delete, truncate on public.kitchen_menu from anon, authenticated;
revoke all on public.kitchen_menu from public;
