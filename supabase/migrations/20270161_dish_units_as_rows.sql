-- ═══════════════════════════════════════════════════════════════════════════
-- 20270161_dish_units_as_rows.sql — one dish, several units
-- ═══════════════════════════════════════════════════════════════════════════
-- «تقصد اضافة الصنف بوحدات مختلفة مثلا كيلو بـ١٠٠ ونصف كيلو بـ٦٠ ج وهكذا»
--
-- A dish already carries one unit (`20270134`: `kitchen_dishes.unit`) and one
-- price, and the unit comes from the admin's `dish_units` list (`20270138`).
-- What is missing is a dish sold by the kilo *and* the half *and* the quarter.
--
-- Why rows and not a `kitchen_dish_units` table: `place_kitchen_order`
-- (20270107, «Re-price every line from this kitchen's own menu») prices every
-- line from `kitchen_dishes.price` and ignores the price the client sent. A
-- separate units table would mean rewriting the function that charges people
-- before a unit price could be honoured, and a price on the screen the server
-- will not charge is worse than no units at all. With rows, every line is still
-- a `dish_id` and the server keeps charging exactly what it charges today.
--
-- Orphans, in one line: **deleting a head dish turns its units into standalone
-- dishes** (`on delete set null`) — they keep their own price, unit and
-- availability and appear in the menu on their own. Nothing vanishes, nothing is
-- silently repriced, and a unit can never point at a row that is gone.
-- ═══════════════════════════════════════════════════════════════════════════

alter table public.kitchen_dishes
  add column if not exists parent_id uuid;

comment on column public.kitchen_dishes.parent_id is
  'The head dish this row is one unit of. Null means the dish stands alone and behaves exactly as before. Deleting the head sets this to null rather than deleting the unit.';

alter table public.kitchen_dishes
  drop constraint if exists kitchen_dishes_parent_fk;
alter table public.kitchen_dishes
  add constraint kitchen_dishes_parent_fk
  foreign key (parent_id) references public.kitchen_dishes (id)
  on update cascade on delete set null;

alter table public.kitchen_dishes
  drop constraint if exists kitchen_dishes_parent_not_self;
alter table public.kitchen_dishes
  add constraint kitchen_dishes_parent_not_self
  check (parent_id is null or parent_id <> id);

create index if not exists idx_kitchen_dishes_parent
  on public.kitchen_dishes (parent_id)
  where parent_id is not null;

-- The tree is one level deep, and a unit always belongs to its own kitchen. A
-- unit with no head is impossible to save: the foreign key refuses an id that
-- does not exist, and the guard refuses a head from another kitchen, a head that
-- is itself a unit, and a dish that already has units becoming one.
create or replace function public.kitchen_dishes_parent_guard()
returns trigger
language plpgsql
as $$
declare
  v_parent public.kitchen_dishes;
begin
  if new.parent_id is null then
    return new;
  end if;

  select * into v_parent from public.kitchen_dishes where id = new.parent_id;
  if not found then
    raise exception 'parent_not_found' using errcode = '23503';
  end if;
  if v_parent.kitchen_id <> new.kitchen_id then
    raise exception 'parent_other_kitchen' using errcode = '23514';
  end if;
  if v_parent.parent_id is not null then
    raise exception 'parent_is_a_unit' using errcode = '23514';
  end if;
  if exists (select 1 from public.kitchen_dishes c where c.parent_id = new.id) then
    raise exception 'dish_has_units' using errcode = '23514';
  end if;

  return new;
end;
$$;

drop trigger if exists kitchen_dishes_parent_guard on public.kitchen_dishes;
create trigger kitchen_dishes_parent_guard
  before insert or update of parent_id on public.kitchen_dishes
  for each row execute function public.kitchen_dishes_parent_guard();

-- ── The customer's menu carries the link ───────────────────────────────────
-- Dropped and recreated rather than replaced: `create or replace view` can only
-- append columns. Dropping a view drops its options and grants too, so
-- `security_invoker` and the revoke are restated — losing either is the hole
-- that 20270129 and 20270130 closed.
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
  d.parent_id,
  d.photo_url,
  d.available,
  d.sort_order
from public.kitchen_dishes d
join public.kitchens k on k.id = d.kitchen_id
where k.status = 'active';

comment on view public.kitchen_menu is
  'Public menu of an active kitchen: name, description, section, price, unit, the head dish a unit belongs to, photo, availability, sort order. security_invoker, so it obeys the caller''s RLS. Unavailable dishes stay in: the screen greys them out rather than hiding them.';

grant select on public.kitchen_menu to anon, authenticated;
revoke insert, update, delete, truncate on public.kitchen_menu from anon, authenticated;
revoke all on public.kitchen_menu from public;
