-- Phase A — Step 3: ride tiers, shared safety snapshot on the request, and the
-- governorate/neighbourhood lookup used when two areas belong to one city.
--
-- tiers: intra (داخل المدينة) | inter (بين المدن) | travel (سفر)
-- The request keeps a *snapshot* of the safety settings at booking time so a
-- later toggle change cannot rewrite what was promised on that trip.

-- ---------- governorates / neighbourhoods ----------
create table if not exists public.governorates (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name_ar text not null,
  name_en text not null,
  lat double precision,
  lng double precision,
  sort_order int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.neighborhoods (
  id uuid primary key default gen_random_uuid(),
  governorate_id uuid not null references public.governorates (id) on delete cascade,
  name_ar text not null,
  name_en text not null,
  lat double precision,
  lng double precision,
  sort_order int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create unique index if not exists neighborhoods_governorate_name_key
  on public.neighborhoods (governorate_id, lower(name_ar));
create index if not exists neighborhoods_governorate_idx
  on public.neighborhoods (governorate_id, active);

-- Two neighbourhoods that count as the same city for pricing and matching.
create table if not exists public.linked_areas (
  id uuid primary key default gen_random_uuid(),
  area_a uuid not null references public.neighborhoods (id) on delete cascade,
  area_b uuid not null references public.neighborhoods (id) on delete cascade,
  same_city boolean not null default true,
  note text,
  created_at timestamptz not null default now(),
  constraint linked_areas_distinct_check check (area_a <> area_b),
  constraint linked_areas_pair_key unique (area_a, area_b)
);

-- ---------- request columns ----------
alter table public.requests
  add column if not exists tier text not null default 'intra'
  check (tier in ('intra', 'inter', 'travel'));

alter table public.requests
  add column if not exists safety_snapshot jsonb not null default '{}'::jsonb;
alter table public.requests
  add column if not exists ride_pin text;
alter table public.requests
  add column if not exists audio_recording_url text;
alter table public.requests
  add column if not exists shared_with text[] not null default '{}';
alter table public.requests
  add column if not exists sos_triggered_at timestamptz;

create index if not exists requests_tier_idx on public.requests (tier, status);

-- ---------- shipments ----------
-- This repository has no `shipments` table yet: freight and parcels travel
-- through service_types/requests (see 0001_schema.sql and 0004_seed.sql).
-- The block is guarded so the migration stays valid both now and after a
-- dedicated shipments table is introduced.
do $$
begin
  if to_regclass('public.shipments') is not null then
    alter table public.shipments
      add column if not exists tier text not null default 'intra'
      check (tier in ('intra', 'inter', 'travel'));
    alter table public.shipments
      add column if not exists safety_snapshot jsonb not null default '{}'::jsonb;
    alter table public.shipments
      add column if not exists ride_pin text;
    alter table public.shipments
      add column if not exists audio_recording_url text;
    alter table public.shipments
      add column if not exists shared_with text[] not null default '{}';
    alter table public.shipments
      add column if not exists sos_triggered_at timestamptz;
  end if;
end $$;

-- ---------- RLS ----------
alter table public.governorates enable row level security;
alter table public.neighborhoods enable row level security;
alter table public.linked_areas enable row level security;

drop policy if exists "locations readable" on public.governorates;
create policy "locations readable" on public.governorates
  for select using (true);

drop policy if exists "admins manage governorates" on public.governorates;
create policy "admins manage governorates" on public.governorates
  for all using (is_admin()) with check (is_admin());

drop policy if exists "neighborhoods readable" on public.neighborhoods;
create policy "neighborhoods readable" on public.neighborhoods
  for select using (true);

drop policy if exists "admins manage neighborhoods" on public.neighborhoods;
create policy "admins manage neighborhoods" on public.neighborhoods
  for all using (is_admin()) with check (is_admin());

drop policy if exists "linked areas readable" on public.linked_areas;
create policy "linked areas readable" on public.linked_areas
  for select using (true);

drop policy if exists "admins manage linked areas" on public.linked_areas;
create policy "admins manage linked areas" on public.linked_areas
  for all using (is_admin()) with check (is_admin());
