-- ═══════════════════════════════════════════════════════════════════════════
-- 20270136_dish_sections_and_units.sql — sections and units are the admin's
-- ═══════════════════════════════════════════════════════════════════════════
-- «اى شئ يتم الفلترة بية يكون فى كومبو بوكس ويتحكم بية الادمن»
--
-- Two things were missing from a dish: the unit it is sold by, and a controlled
-- list for both the unit and the section. Free text in either place splits the
-- customer's filter into two spellings of the same thing («محاشى» and «محاشي»),
-- and leaves a value in the app that the owner cannot change without a deploy.
--
-- The unit column itself is already live: the database owner applied
-- 20270134_kitchen_dish_unit.sql, which added
-- `kitchen_dishes.unit text not null default 'كيلو'` and put it on the view. This
-- file is the part that turns both the unit and the section into lists he owns.
-- It converts what is there rather than assuming a clean slate: the live dish is
-- ملوخية, 50.00, section «اكل بيتى», unit «كيلو», and both of those names become
-- options before anything points at them.
--
-- The columns stay text and gain a foreign key to the option's name, instead of
-- becoming ids: every screen already prints the word, and a rename in the admin
-- panel should not need a client change to keep printing it.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The two option tables the admin owns ────────────────────────────────
create table if not exists public.dish_sections (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  sort_order integer not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.dish_units (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  sort_order integer not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

comment on table public.dish_sections is
  'The sections a cook may file a dish under, and the chips the customer filters by. The admin owns this list: adding a row here adds a filter with no deploy.';
comment on table public.dish_units is
  'How a dish is sold: كيلو, طبق, صينية. The admin owns this list; the cook picks from it and cannot invent a unit.';

alter table public.dish_sections enable row level security;
alter table public.dish_units enable row level security;

-- Everyone reads the lists: the customer's chips and the cook's dropdowns are
-- the same rows. Only an admin writes.
drop policy if exists "anyone reads dish sections" on public.dish_sections;
create policy "anyone reads dish sections" on public.dish_sections
  for select using (true);
drop policy if exists "an admin writes dish sections" on public.dish_sections;
create policy "an admin writes dish sections" on public.dish_sections
  for all using (is_admin()) with check (is_admin());

drop policy if exists "anyone reads dish units" on public.dish_units;
create policy "anyone reads dish units" on public.dish_units
  for select using (true);
drop policy if exists "an admin writes dish units" on public.dish_units;
create policy "an admin writes dish units" on public.dish_units
  for all using (is_admin()) with check (is_admin());

grant select on public.dish_sections, public.dish_units to anon, authenticated;
grant insert, update, delete on public.dish_sections, public.dish_units to authenticated;

-- ── 2. Seed, without overwriting anything the admin has already changed ────
insert into public.dish_units (name, sort_order)
values ('كيلو', 1), ('نص كيلو', 2), ('طبق', 3), ('قطعة', 4), ('صينية', 5)
on conflict (name) do nothing;

-- Whatever unit a dish already carries becomes an option, so the foreign key
-- below cannot fail on a value the list does not contain.
insert into public.dish_units (name, sort_order)
select distinct btrim(d.unit), 100
from public.kitchen_dishes d
where d.unit is not null and btrim(d.unit) <> ''
on conflict (name) do nothing;

insert into public.dish_sections (name, sort_order)
values ('أكل بيتي', 1), ('محاشي', 2), ('طيور', 3), ('مشويات', 4), ('كاتشنج', 5), ('حلويات', 6)
on conflict (name) do nothing;

-- The one live dish carries «اكل بيتى» — two ى, no hamza, one space — which is not
-- the same string as «أكل بيتي». Seeding that spelling as well would put two
-- sections on screen that look identical and never merge, so the dish is moved to
-- the canonical row instead. The old spelling is recorded here and nowhere else:
--   section was 'اكل بيتى' (ملوخية, 50.00) before this file.
update public.kitchen_dishes
   set section = 'أكل بيتي'
 where btrim(section) = 'اكل بيتى';

-- Every section already in use becomes an option, so no dish is left pointing at
-- a name the list does not contain.
insert into public.dish_sections (name, sort_order)
select distinct btrim(d.section), 100
from public.kitchen_dishes d
where d.section is not null and btrim(d.section) <> ''
on conflict (name) do nothing;

-- ── 3. The dish carries a unit, and both columns point at the lists ────────
alter table public.kitchen_dishes
  add column if not exists unit text not null default 'كيلو';

comment on column public.kitchen_dishes.unit is
  'How the dish is sold, from dish_units. A price without a unit is not a price.';

-- A dish with no section gets the default one, so the foreign key below cannot
-- fail on an empty string.
update public.kitchen_dishes
   set section = 'أكل بيتي'
 where section is null or btrim(section) = '';

alter table public.kitchen_dishes
  drop constraint if exists kitchen_dishes_section_fk;
alter table public.kitchen_dishes
  add constraint kitchen_dishes_section_fk
  foreign key (section) references public.dish_sections (name)
  on update cascade on delete restrict;

alter table public.kitchen_dishes
  drop constraint if exists kitchen_dishes_unit_fk;
alter table public.kitchen_dishes
  add constraint kitchen_dishes_unit_fk
  foreign key (unit) references public.dish_units (name)
  on update cascade on delete restrict;

-- ── 4. The customer's menu shows the unit ──────────────────────────────────
-- Dropped and recreated rather than replaced: `create or replace view` can only
-- append columns, and `unit` belongs between price and photo_url. Dropping a view
-- drops its options too, so security_invoker is restated — losing it would
-- quietly turn the customer's menu into an owner-rights read, as in 20270129.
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
  'Public menu of an active kitchen: name, description, section, price, unit, photo, availability, sort order. security_invoker, so it obeys the caller''s RLS; the select policy on kitchens scoped to status=''active'' (20270124) is what lets a signed-out visitor read it. Unavailable dishes stay in: the screen greys them out rather than hiding them.';

-- Default privileges hand ALL back to every new object, so the write grants are
-- revoked explicitly as well as from PUBLIC. Recreating a view without this
-- re-opens the hole that 20270130 closed.
grant select on public.kitchen_menu to anon, authenticated;
revoke insert, update, delete, truncate on public.kitchen_menu from anon, authenticated;
revoke all on public.kitchen_menu from public;
