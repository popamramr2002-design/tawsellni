-- Phase B — Step 7: the rating columns Step 6 could not write, and the freight
-- tables the shipping screens need (shipments + shipment_checkpoints).
--
-- Everything is `if not exists` / guarded: 0025 only touched `public.shipments`
-- when it already existed, so on this project neither table is present yet.

-- ---------- 1. ratings: tags, tip, comment ----------
alter table public.ratings
  add column if not exists tags text[] not null default '{}';

alter table public.ratings
  add column if not exists tip_amount numeric(10,2) not null default 0
  check (tip_amount >= 0);

-- `comment` already exists in 0001; repeated so the migration is self-contained
-- on a database that only got part of the schema.
alter table public.ratings
  add column if not exists comment text;

create index if not exists ratings_trip_idx on public.ratings (trip_id);

comment on column public.ratings.tags is
  'Quick tags chosen on the rating screen (نظيفة، سريع، أخلاق، آمن، موسيقى).';
comment on column public.ratings.tip_amount is
  'Optional tip in جنيه, charged with the trip fare.';

-- ---------- 2. shipments ----------
create table if not exists public.shipments (
  id uuid primary key default gen_random_uuid(),
  rider_id uuid not null references public.users (id) on delete cascade,
  carrier_id uuid references public.users (id) on delete set null,
  -- intra | inter | travel — same values as requests.tier (0025)
  tier text not null default 'intra'
    check (tier in ('intra', 'inter', 'travel')),
  -- document | small | medium | large
  package_size text not null default 'medium'
    check (package_size in ('document', 'small', 'medium', 'large')),
  package_description text,
  -- bike | tuk_tuk | quarter_ton | half_ton | dyna | trailer
  vehicle_type text,
  pickup_lat double precision not null,
  pickup_lng double precision not null,
  pickup_address text not null,
  drop_lat double precision,
  drop_lng double precision,
  drop_address text,
  distance_km numeric(8,2) not null default 0,
  price numeric(10,2) not null default 0,
  payment_method text not null default 'cash',
  add_ons text[] not null default '{}',
  -- pending | picked_up | in_transit | at_hub | out_for_delivery | delivered | cancelled
  status text not null default 'pending'
    check (status in (
      'pending', 'picked_up', 'in_transit', 'at_hub',
      'out_for_delivery', 'delivered', 'cancelled'
    )),
  scheduled_at timestamptz,
  proof_photo_url text,
  proof_signature_url text,
  cancel_reason text,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists shipments_rider_idx
  on public.shipments (rider_id, created_at desc);
create index if not exists shipments_status_idx
  on public.shipments (status, scheduled_at);
create index if not exists shipments_carrier_idx
  on public.shipments (carrier_id, status);

comment on table public.shipments is
  'Freight/parcel bookings (Step 7). Ride bookings stay in requests/trips.';

-- `status` is text with a check instead of an enum so adding a checkpoint does
-- not need `alter type … add value` (which cannot run inside a transaction on
-- older Postgres).

-- ---------- 3. shipment_checkpoints ----------
create table if not exists public.shipment_checkpoints (
  id uuid primary key default gen_random_uuid(),
  shipment_id uuid not null references public.shipments (id) on delete cascade,
  name text not null,
  status text not null,
  timestamp timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create unique index if not exists shipment_checkpoints_status_key
  on public.shipment_checkpoints (shipment_id, status);
create index if not exists shipment_checkpoints_shipment_idx
  on public.shipment_checkpoints (shipment_id, timestamp);

comment on table public.shipment_checkpoints is
  'One row per reached shipping step; the tracking timeline reads these in timestamp order.';

-- ---------- 4. updated_at ----------
drop trigger if exists shipments_updated_at on public.shipments;
create trigger shipments_updated_at
  before update on public.shipments
  for each row execute function set_updated_at();

-- ---------- 5. RLS ----------
alter table public.shipments enable row level security;
alter table public.shipment_checkpoints enable row level security;

drop policy if exists "shipments rider read" on public.shipments;
create policy "shipments rider read" on public.shipments
  for select using (
    rider_id = auth.uid() or carrier_id = auth.uid() or is_admin()
  );

drop policy if exists "shipments rider insert" on public.shipments;
create policy "shipments rider insert" on public.shipments
  for insert with check (rider_id = auth.uid());

drop policy if exists "shipments rider update" on public.shipments;
create policy "shipments rider update" on public.shipments
  for update using (
    rider_id = auth.uid() or carrier_id = auth.uid() or is_admin()
  );

drop policy if exists "shipments admin delete" on public.shipments;
create policy "shipments admin delete" on public.shipments
  for delete using (is_admin());

drop policy if exists "shipment checkpoints readable" on public.shipment_checkpoints;
create policy "shipment checkpoints readable" on public.shipment_checkpoints
  for select using (
    exists (
      select 1 from public.shipments s
      where s.id = shipment_id
        and (s.rider_id = auth.uid() or s.carrier_id = auth.uid() or is_admin())
    )
  );

drop policy if exists "carrier or admin writes checkpoints" on public.shipment_checkpoints;
create policy "carrier or admin writes checkpoints" on public.shipment_checkpoints
  for all using (
    is_admin()
    or exists (
      select 1 from public.shipments s
      where s.id = shipment_id and s.carrier_id = auth.uid()
    )
  ) with check (
    is_admin()
    or exists (
      select 1 from public.shipments s
      where s.id = shipment_id
        and (s.carrier_id = auth.uid() or s.rider_id = auth.uid())
    )
  );

-- ---------- 6. realtime ----------
-- The tracking screen prefers `.stream()`; without these rows the client would
-- silently fall back to polling (DEBT-013).
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'shipments'
    ) then
      execute 'alter publication supabase_realtime add table public.shipments';
    end if;
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'shipment_checkpoints'
    ) then
      execute 'alter publication supabase_realtime add table public.shipment_checkpoints';
    end if;
  end if;
end $$;
