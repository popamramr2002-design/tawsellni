-- The rider's address book and contact numbers.
--
-- Replaces the three invented addresses the checkout used to offer
-- (lib/features/grocery/data/demo_grocery_repository.dart kept them) with rows
-- the rider owns. Mirrors lib/features/profile/data/address_book_store.dart and
-- lib/features/profile/data/contact_phones_store.dart, which stay local-first:
-- the device copy is the fallback, these tables are what makes the book follow
-- the account across devices.
--
-- Shape is the Egyptian one: a building number is required, a floor can be
-- «أرضي», an apartment can carry a letter, and «علامة مميزة» is a first-class
-- field. There is no postcode column on purpose.

create table if not exists public.user_addresses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  label text not null,
  area text not null,
  street text not null,
  building text not null,
  floor text not null default '',
  apartment text not null default '',
  landmark text not null default '',
  lat double precision,
  lng double precision,
  formatted_address text not null default '',
  phone text not null default '',
  is_default boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  -- The rules the app enforces are the rules the table enforces: a row that
  -- cannot be delivered to is not a row.
  constraint user_addresses_label_not_blank check (btrim(label) <> ''),
  constraint user_addresses_area_not_blank check (btrim(area) <> ''),
  constraint user_addresses_street_not_blank check (btrim(street) <> ''),
  constraint user_addresses_building_not_blank check (btrim(building) <> ''),
  constraint user_addresses_building_has_digit check (building ~ '[0-9]'),
  constraint user_addresses_floor_shape check (floor = '' or floor = 'أرضي' or floor ~ '^[0-9]{1,2}[A-Za-z\u0621-\u064A]?$'),
  constraint user_addresses_apartment_shape check (apartment = '' or apartment ~ '^[0-9]{1,4}[A-Za-z\u0621-\u064A]?$'),
  constraint user_addresses_phone_shape check (phone = '' or phone ~ '^01[0125][0-9]{8}$'),
  constraint user_addresses_pin_pair check ((lat is null) = (lng is null))
);

-- One default per rider, and never two rows on the same label: «البيت» is one
-- card, not two.
create unique index if not exists user_addresses_one_default
  on public.user_addresses (user_id) where is_default;
create unique index if not exists user_addresses_label_unique
  on public.user_addresses (user_id, lower(btrim(label)));
create index if not exists user_addresses_user_idx on public.user_addresses (user_id);

-- Three at most. A client check is a courtesy; this is the rule.
create or replace function public.user_addresses_limit()
returns trigger
language plpgsql
as $$
begin
  if (select count(*) from public.user_addresses where user_id = new.user_id) >= 3 then
    raise exception 'address_book_full' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists user_addresses_limit_trigger on public.user_addresses;
create trigger user_addresses_limit_trigger
  before insert on public.user_addresses
  for each row execute function public.user_addresses_limit();

alter table public.user_addresses enable row level security;

drop policy if exists "user_addresses owner read" on public.user_addresses;
drop policy if exists "user_addresses owner write" on public.user_addresses;

create policy "user_addresses owner read" on public.user_addresses
  for select using (auth.uid() = user_id);

create policy "user_addresses owner write" on public.user_addresses
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

revoke insert, update, delete on public.user_addresses from anon;
grant select on public.user_addresses to anon;
grant select, insert, update, delete on public.user_addresses to authenticated;

-- ---------------------------------------------------------------------------
-- Additional contact numbers.
--
-- The login number is NOT here: it lives on auth.users / public.users and the
-- OTP flow reads it from there. Storing a copy would give the app a second
-- opinion about which number signs a rider in. These rows are numbers a driver
-- may call about an order, nothing else.
-- ---------------------------------------------------------------------------
create table if not exists public.user_contact_numbers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  label text not null,
  number text not null,
  created_at timestamptz not null default now(),

  constraint user_contact_numbers_label_not_blank check (btrim(label) <> ''),
  constraint user_contact_numbers_shape check (number ~ '^01[0125][0-9]{8}$'),
  constraint user_contact_numbers_unique unique (user_id, number)
);

create index if not exists user_contact_numbers_user_idx
  on public.user_contact_numbers (user_id);

alter table public.user_contact_numbers enable row level security;

drop policy if exists "user_contact_numbers owner read" on public.user_contact_numbers;
drop policy if exists "user_contact_numbers owner write" on public.user_contact_numbers;

create policy "user_contact_numbers owner read" on public.user_contact_numbers
  for select using (auth.uid() = user_id);

create policy "user_contact_numbers owner write" on public.user_contact_numbers
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

revoke all on public.user_contact_numbers from anon;
grant select, insert, update, delete on public.user_contact_numbers to authenticated;

comment on table public.user_addresses is
  'The rider''s address book: label, area, street, building, floor, apartment, landmark, map pin and a contact number. Three at most; one default.';
comment on table public.user_contact_numbers is
  'Extra numbers a driver may call. The login number stays on users.phone and is never copied here.';
