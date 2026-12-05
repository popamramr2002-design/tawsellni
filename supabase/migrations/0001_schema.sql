-- Tawsellni (توصّلني) — core schema
-- Postgres 15 / Supabase. All tables use UUID primary keys and audit timestamps.

create extension if not exists "pgcrypto";

-- ---------- enums ----------
do $$ begin
  create type user_role as enum ('rider', 'captain', 'admin');
exception when duplicate_object then null; end $$;

do $$ begin
  create type request_status as enum (
    'draft', 'searching', 'offered', 'accepted', 'in_progress',
    'completed', 'cancelled', 'expired'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type offer_status as enum ('pending', 'accepted', 'rejected', 'withdrawn', 'expired');
exception when duplicate_object then null; end $$;

do $$ begin
  create type trip_status as enum (
    'accepted', 'arriving', 'arrived', 'started', 'delivered', 'completed', 'cancelled'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type doc_status as enum ('missing', 'pending', 'approved', 'rejected');
exception when duplicate_object then null; end $$;

do $$ begin
  create type doc_kind as enum (
    'selfie', 'national_id', 'passport', 'police_record',
    'driving_license', 'vehicle_license', 'vehicle_photo'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type doc_side as enum ('front', 'back', 'single');
exception when duplicate_object then null; end $$;

do $$ begin
  create type trip_mode as enum ('one_way', 'round_trip', 'multi_stop');
exception when duplicate_object then null; end $$;

do $$ begin
  create type tx_type as enum ('topup', 'withdraw', 'trip_earning', 'commission', 'refund', 'adjustment');
exception when duplicate_object then null; end $$;

do $$ begin
  create type tx_status as enum ('pending', 'completed', 'failed', 'reversed');
exception when duplicate_object then null; end $$;

do $$ begin
  create type complaint_status as enum ('open', 'under_review', 'resolved', 'rejected');
exception when duplicate_object then null; end $$;

do $$ begin
  create type market_order_status as enum (
    'pending', 'confirmed', 'preparing', 'on_the_way', 'delivered', 'cancelled'
  );
exception when duplicate_object then null; end $$;

-- ---------- cities / service types / levels ----------
create table if not exists cities (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  currency text not null default 'EGP',
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists service_types (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  icon text not null default 'directions_car',
  base_fare numeric(10,2) not null default 10,
  per_km numeric(10,2) not null default 6,
  per_min numeric(10,2) not null default 1,
  min_fare numeric(10,2) not null default 20,
  -- scope: inside_city | intercity | freight | parcel | market | scooter | premium | sedan
  scope text not null default 'inside_city',
  -- some services expose sub-variants (تروسيكل / ربع نقل / نص نقل / فان)
  variants text[] not null default '{}',
  sort_order int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists levels (
  id uuid primary key default gen_random_uuid(),
  city_id uuid references cities(id) on delete set null,
  name text not null,
  min_trips int not null default 0,
  max_complaints int not null default 1000,
  -- percentage points discounted from the company commission
  commission_discount numeric(5,2) not null default 0,
  sort int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------- users ----------
create table if not exists users (
  id uuid primary key references auth.users(id) on delete cascade,
  phone text not null unique,
  role user_role not null default 'rider',
  name text,
  photo_url text,
  nationality text,
  birth_date date,
  rating numeric(3,2) not null default 5.0,
  ratings_count int not null default 0,
  status text not null default 'active', -- active | suspended | deleted
  last_otp_channel text,              -- whatsapp | sms
  role_selected boolean not null default false,
  push_token text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists users_role_idx on users (role, status);

create table if not exists captain_profiles (
  user_id uuid primary key references users(id) on delete cascade,
  level_id uuid references levels(id) on delete set null,
  trips_count int not null default 0,
  complaints_count int not null default 0,
  experience_years int not null default 0,
  active boolean not null default false,
  docs_verified boolean not null default false,
  blocked_until timestamptz,
  level_renewed_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists captain_active_idx on captain_profiles (active, docs_verified);

create table if not exists vehicles (
  id uuid primary key default gen_random_uuid(),
  captain_id uuid not null references users(id) on delete cascade,
  type text not null,      -- private | van | fine | scooter | tricycle | quarter_ton | half_ton
  brand text,
  model text,
  plate text,
  color text,
  year int,
  chassis text,
  motor text,
  verified boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists vehicles_captain_idx on vehicles (captain_id);

create table if not exists documents (
  id uuid primary key default gen_random_uuid(),
  captain_id uuid not null references users(id) on delete cascade,
  type doc_kind not null,
  side doc_side not null default 'single',
  file_url text,
  number text,
  status doc_status not null default 'missing',
  reject_reason text,
  expires_at date,
  reviewed_by uuid references users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (captain_id, type, side)
);
create index if not exists documents_status_idx on documents (status);
create index if not exists documents_expiry_idx on documents (expires_at);

-- ---------- requests / offers / trips ----------
create table if not exists requests (
  id uuid primary key default gen_random_uuid(),
  rider_id uuid not null references users(id) on delete cascade,
  service_type_id uuid not null references service_types(id),
  variant text,
  pickup_lat double precision not null,
  pickup_lng double precision not null,
  pickup_address text not null,
  drop_lat double precision,
  drop_lng double precision,
  drop_address text,
  stops_json jsonb not null default '[]'::jsonb,
  trip_mode trip_mode not null default 'one_way',
  notes text,
  distance_km numeric(8,2) not null default 0,
  duration_min numeric(8,2) not null default 0,
  suggested_price numeric(10,2) not null default 0,
  rider_price numeric(10,2) not null default 0,
  scheduled_at timestamptz,
  status request_status not null default 'searching',
  market_order_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists requests_status_idx on requests (status, scheduled_at);
create index if not exists requests_rider_idx on requests (rider_id, created_at desc);

create table if not exists offers (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references requests(id) on delete cascade,
  captain_id uuid not null references users(id) on delete cascade,
  price numeric(10,2) not null,
  eta_minutes int not null default 10,
  status offer_status not null default 'pending',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (request_id, captain_id)
);
create index if not exists offers_request_idx on offers (request_id, status);
create index if not exists offers_captain_idx on offers (captain_id, created_at desc);

create table if not exists trips (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null unique references requests(id) on delete cascade,
  captain_id uuid not null references users(id) on delete restrict,
  accepted_at timestamptz not null default now(),
  arrived_at timestamptz,
  started_at timestamptz,
  completed_at timestamptz,
  final_price numeric(10,2),
  commission_rate numeric(5,2) not null default 10,
  commission_amount numeric(10,2) not null default 0,
  distance_km numeric(8,2) not null default 0,
  duration_min numeric(8,2) not null default 0,
  captain_rating int,
  rider_rating int,
  cancel_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists trips_captain_idx on trips (captain_id, created_at desc);

-- live captain location (one row per active trip)
create table if not exists trip_locations (
  trip_id uuid primary key references trips(id) on delete cascade,
  lat double precision not null,
  lng double precision not null,
  heading double precision,
  updated_at timestamptz not null default now()
);

-- ---------- market ----------
create table if not exists market_categories (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  icon text not null default 'shopping_basket',
  sort_order int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists market_products (
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references market_categories(id) on delete cascade,
  name text not null,
  image_url text,
  price numeric(10,2) not null,
  unit text not null default 'كيلو',
  discount numeric(5,2) not null default 0,
  stock int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists products_category_idx on market_products (category_id, active);
create index if not exists products_name_idx on market_products using gin (to_tsvector('simple', name));

create table if not exists market_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references users(id) on delete cascade,
  request_id uuid references requests(id) on delete set null,
  subtotal numeric(10,2) not null default 0,
  delivery_fee numeric(10,2) not null default 0,
  discount_amount numeric(10,2) not null default 0,
  total numeric(10,2) not null default 0,
  promo_code text,
  status market_order_status not null default 'pending',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists market_orders_user_idx on market_orders (user_id, created_at desc);

create table if not exists market_order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references market_orders(id) on delete cascade,
  product_id uuid not null references market_products(id) on delete restrict,
  name_snapshot text not null,
  qty numeric(8,2) not null default 1,
  unit_price numeric(10,2) not null,
  created_at timestamptz not null default now()
);
create index if not exists market_order_items_order_idx on market_order_items (order_id);

alter table requests drop constraint if exists requests_market_order_fk;
alter table requests
  add constraint requests_market_order_fk
  foreign key (market_order_id) references market_orders(id) on delete set null;

create table if not exists promo_codes (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  percent_off numeric(5,2) not null default 0,
  amount_off numeric(10,2) not null default 0,
  min_order numeric(10,2) not null default 0,
  active boolean not null default true,
  expires_at timestamptz,
  created_at timestamptz not null default now()
);

-- ---------- wallet / finance ----------
create table if not exists wallets (
  user_id uuid primary key references users(id) on delete cascade,
  balance numeric(12,2) not null default 0,
  currency text not null default 'EGP',
  updated_at timestamptz not null default now()
);

create table if not exists transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references users(id) on delete cascade,
  trip_id uuid references trips(id) on delete set null,
  type tx_type not null,
  amount numeric(12,2) not null,
  status tx_status not null default 'pending',
  ref text,
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists transactions_user_idx on transactions (user_id, created_at desc);
create index if not exists transactions_trip_idx on transactions (trip_id);

-- ---------- ratings / complaints / violations / notifications ----------
create table if not exists ratings (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references trips(id) on delete cascade,
  from_user uuid not null references users(id) on delete cascade,
  to_user uuid not null references users(id) on delete cascade,
  stars int not null check (stars between 1 and 5),
  comment text,
  created_at timestamptz not null default now(),
  unique (trip_id, from_user)
);

create table if not exists complaints (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid references trips(id) on delete set null,
  from_user uuid not null references users(id) on delete cascade,
  subject text not null,
  body text not null,
  status complaint_status not null default 'open',
  admin_reply text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists complaints_status_idx on complaints (status, created_at desc);

create table if not exists violations (
  id uuid primary key default gen_random_uuid(),
  captain_id uuid not null references users(id) on delete cascade,
  type text not null,
  note text,
  penalty_amount numeric(10,2) not null default 0,
  block_days int not null default 0,
  created_by uuid references users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists violations_captain_idx on violations (captain_id, created_at desc);

create table if not exists notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references users(id) on delete cascade,
  title text not null,
  body text not null,
  payload jsonb not null default '{}'::jsonb,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists notifications_user_idx on notifications (user_id, created_at desc);

-- ---------- OTP (custom WhatsApp / SMS delivery) ----------
create table if not exists otp_requests (
  id uuid primary key default gen_random_uuid(),
  phone text not null,
  channel text not null default 'whatsapp', -- whatsapp | sms
  code_hash text not null,
  attempts int not null default 0,
  consumed_at timestamptz,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
create index if not exists otp_phone_idx on otp_requests (phone, created_at desc);

-- ---------- helpers ----------
create or replace function set_updated_at() returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array[
    'cities','service_types','levels','users','captain_profiles','vehicles','documents',
    'requests','offers','trips','market_categories','market_products','market_orders',
    'transactions','complaints'
  ] loop
    execute format('drop trigger if exists %I_updated_at on %I', t, t);
    execute format('create trigger %I_updated_at before update on %I for each row execute function set_updated_at()', t, t);
  end loop;
end $$;

create or replace function current_role_of(uid uuid) returns user_role
language sql stable security definer set search_path = public as $$
  select role from users where id = uid;
$$;

create or replace function is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select role = 'admin' from users where id = auth.uid()), false);
$$;

create or replace function my_captain_verified() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select docs_verified from captain_profiles where user_id = auth.uid()), false);
$$;

-- Captain commission discount (in percentage points) for the current month level.
create or replace function captain_level_discount(uid uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(l.commission_discount, 0)
  from captain_profiles cp
  left join levels l on l.id = cp.level_id
  where cp.user_id = uid;
$$;

-- Core pricing helper mirrored in the Flutter app (domain/pricing/pricing_engine.dart).
create or replace function suggest_price(
  p_service uuid, p_distance_km numeric, p_duration_min numeric
) returns numeric language sql stable as $$
  select greatest(
    st.min_fare,
    st.base_fare + (st.per_km * p_distance_km) + (st.per_min * p_duration_min)
  )::numeric(10,2)
  from service_types st where st.id = p_service;
$$;
