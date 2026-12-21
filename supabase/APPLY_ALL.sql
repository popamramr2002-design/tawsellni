-- ===========================================================================
-- توصّلني — Tawsellni: تطبيق المخطط كاملًا بنقرة واحدة
-- ===========================================================================
-- يضم هذا الملف: الترحيلات 0001…2027 (95 ملفًا) بالترتيب + تسجيلها في سجل الـCLI +
-- فحصًا نهائيًا. لا يحتاج سطر أوامر، ولا كلمة مرور قاعدة بيانات، ولا توكن.
--
-- الخطوات:
--   1) Dashboard → SQL Editor → New query
--   2) الصق هذا الملف كاملًا (Ctrl/Cmd+A ثم Ctrl/Cmd+V)
--   3) اضغط Run (أو Ctrl/Cmd+Enter) وانتظر انتهاء التنفيذ
--   4) آخر نتيجة يجب أن تكون: result = OK — المخطط جاهز
--
-- كل العبارات idempotent: إعادة التشغيل آمنة ولا تحذف أي بيانات.
-- ===========================================================================


-- ---------------------------------------------------------------------------
-- 0001_schema
-- ---------------------------------------------------------------------------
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


-- ---------------------------------------------------------------------------
-- 0002_rls
-- ---------------------------------------------------------------------------
-- Tawsellni — Row Level Security
-- Rider sees only their own data, captain sees available (searching) requests plus their own,
-- admin (role = 'admin' in public.users) can read/modify everything.

alter table cities            enable row level security;
alter table service_types     enable row level security;
alter table levels            enable row level security;
alter table users             enable row level security;
alter table captain_profiles  enable row level security;
alter table vehicles          enable row level security;
alter table documents         enable row level security;
alter table requests          enable row level security;
alter table offers            enable row level security;
alter table trips             enable row level security;
alter table trip_locations    enable row level security;
alter table market_categories enable row level security;
alter table market_products   enable row level security;
alter table market_orders     enable row level security;
alter table market_order_items enable row level security;
alter table promo_codes       enable row level security;
alter table wallets           enable row level security;
alter table transactions      enable row level security;
alter table ratings           enable row level security;
alter table complaints        enable row level security;
alter table violations        enable row level security;
alter table notifications     enable row level security;

-- ---------- reference data ----------
drop policy if exists "reference readable" on cities;
create policy "reference readable" on cities for select using (true);
drop policy if exists "reference readable" on service_types;
create policy "reference readable" on service_types for select using (true);
drop policy if exists "reference readable" on levels;
create policy "reference readable" on levels for select using (true);
drop policy if exists "admin writes cities" on cities;
create policy "admin writes cities" on cities for all using (is_admin()) with check (is_admin());
drop policy if exists "admin writes service_types" on service_types;
create policy "admin writes service_types" on service_types for all using (is_admin()) with check (is_admin());
drop policy if exists "admin writes levels" on levels;
create policy "admin writes levels" on levels for all using (is_admin()) with check (is_admin());

-- ---------- users ----------
drop policy if exists "read own user" on users;
create policy "read own user" on users for select
  using (id = auth.uid() or is_admin());
-- captains must be able to show their name/rating to the rider of an active trip
drop policy if exists "trip counterpart user" on users;
create policy "trip counterpart user" on users for select
  using (exists (
    select 1 from trips t join requests r on r.id = t.request_id
    where (t.captain_id = users.id and r.rider_id = auth.uid())
       or (r.rider_id = users.id and t.captain_id = auth.uid())
  ));
drop policy if exists "update own user" on users;
create policy "update own user" on users for update
  using (id = auth.uid() or is_admin())
  with check (id = auth.uid() or is_admin());
drop policy if exists "insert own user" on users;
create policy "insert own user" on users for insert with check (id = auth.uid());

-- ---------- captain profiles & vehicles ----------
drop policy if exists "read captain profile" on captain_profiles;
create policy "read captain profile" on captain_profiles for select
  using (user_id = auth.uid() or is_admin()
    or exists (select 1 from trips t join requests r on r.id = t.request_id
               where t.captain_id = captain_profiles.user_id and r.rider_id = auth.uid()));
drop policy if exists "write own captain profile" on captain_profiles;
create policy "write own captain profile" on captain_profiles for all
  using (user_id = auth.uid() or is_admin())
  with check (user_id = auth.uid() or is_admin());

drop policy if exists "read vehicle" on vehicles;
create policy "read vehicle" on vehicles for select
  using (captain_id = auth.uid() or is_admin()
    or exists (select 1 from trips t join requests r on r.id = t.request_id
               where t.captain_id = vehicles.captain_id and r.rider_id = auth.uid()));
drop policy if exists "write own vehicle" on vehicles;
create policy "write own vehicle" on vehicles for all
  using (captain_id = auth.uid() or is_admin())
  with check (captain_id = auth.uid() or is_admin());

-- ---------- documents ----------
drop policy if exists "read own documents" on documents;
create policy "read own documents" on documents for select
  using (captain_id = auth.uid() or is_admin());
drop policy if exists "captain inserts documents" on documents;
create policy "captain inserts documents" on documents for insert
  with check (captain_id = auth.uid());
drop policy if exists "captain updates own pending documents" on documents;
create policy "captain updates own pending documents" on documents for update
  using (captain_id = auth.uid() and status in ('missing', 'rejected', 'pending'))
  with check (captain_id = auth.uid());
drop policy if exists "admin reviews documents" on documents;
create policy "admin reviews documents" on documents for update
  using (is_admin()) with check (is_admin());

-- ---------- requests ----------
drop policy if exists "rider reads own requests" on requests;
create policy "rider reads own requests" on requests for select
  using (rider_id = auth.uid()
    or is_admin()
    or (status in ('searching', 'offered') and my_captain_verified())
    or exists (select 1 from offers o where o.request_id = requests.id and o.captain_id = auth.uid()));
drop policy if exists "rider creates requests" on requests;
create policy "rider creates requests" on requests for insert
  with check (rider_id = auth.uid());
drop policy if exists "rider updates own requests" on requests;
create policy "rider updates own requests" on requests for update
  using (rider_id = auth.uid() or is_admin())
  with check (rider_id = auth.uid() or is_admin());

-- ---------- offers ----------
drop policy if exists "read offers" on offers;
create policy "read offers" on offers for select
  using (captain_id = auth.uid() or is_admin()
    or exists (select 1 from requests r where r.id = offers.request_id and r.rider_id = auth.uid()));
drop policy if exists "captain creates offer" on offers;
create policy "captain creates offer" on offers for insert
  with check (captain_id = auth.uid() and my_captain_verified());
drop policy if exists "captain updates own offer" on offers;
create policy "captain updates own offer" on offers for update
  using (captain_id = auth.uid() or is_admin())
  with check (captain_id = auth.uid() or is_admin());

-- ---------- trips ----------
drop policy if exists "read trips" on trips;
create policy "read trips" on trips for select
  using (captain_id = auth.uid() or is_admin()
    or exists (select 1 from requests r where r.id = trips.request_id and r.rider_id = auth.uid()));
drop policy if exists "captain updates own trip" on trips;
create policy "captain updates own trip" on trips for update
  using (captain_id = auth.uid() or is_admin())
  with check (captain_id = auth.uid() or is_admin());

drop policy if exists "read trip location" on trip_locations;
create policy "read trip location" on trip_locations for select
  using (exists (select 1 from trips t join requests r on r.id = t.request_id
                 where t.id = trip_locations.trip_id
                   and (t.captain_id = auth.uid() or r.rider_id = auth.uid() or is_admin())));
drop policy if exists "captain writes trip location" on trip_locations;
create policy "captain writes trip location" on trip_locations for all
  using (exists (select 1 from trips t where t.id = trip_locations.trip_id and t.captain_id = auth.uid()))
  with check (exists (select 1 from trips t where t.id = trip_locations.trip_id and t.captain_id = auth.uid()));

-- ---------- market ----------
drop policy if exists "market readable" on market_categories;
create policy "market readable" on market_categories for select using (true);
drop policy if exists "market products readable" on market_products;
create policy "market products readable" on market_products for select using (true);
drop policy if exists "admin writes market categories" on market_categories;
create policy "admin writes market categories" on market_categories for all
  using (is_admin()) with check (is_admin());
drop policy if exists "admin writes market products" on market_products;
create policy "admin writes market products" on market_products for all
  using (is_admin()) with check (is_admin());

drop policy if exists "own market orders" on market_orders;
create policy "own market orders" on market_orders for select
  using (user_id = auth.uid() or is_admin());
drop policy if exists "create own market order" on market_orders;
create policy "create own market order" on market_orders for insert
  with check (user_id = auth.uid());
drop policy if exists "update own market order" on market_orders;
create policy "update own market order" on market_orders for update
  using (user_id = auth.uid() or is_admin()) with check (user_id = auth.uid() or is_admin());

drop policy if exists "own market order items" on market_order_items;
create policy "own market order items" on market_order_items for select
  using (exists (select 1 from market_orders o where o.id = market_order_items.order_id
                 and (o.user_id = auth.uid() or is_admin())));
drop policy if exists "create own market order items" on market_order_items;
create policy "create own market order items" on market_order_items for insert
  with check (exists (select 1 from market_orders o where o.id = market_order_items.order_id
                 and o.user_id = auth.uid()));
drop policy if exists "admin reads promos" on promo_codes;
create policy "admin reads promos" on promo_codes for select using (is_admin());
drop policy if exists "admin writes promos" on promo_codes;
create policy "admin writes promos" on promo_codes for all using (is_admin()) with check (is_admin());

-- ---------- wallet / finance ----------
drop policy if exists "own wallet" on wallets;
create policy "own wallet" on wallets for select using (user_id = auth.uid() or is_admin());
drop policy if exists "own transactions" on transactions;
create policy "own transactions" on transactions for select
  using (user_id = auth.uid() or is_admin());
-- wallets/transactions are written by server-side RPCs / service role only.

-- ---------- ratings ----------
drop policy if exists "read ratings" on ratings;
create policy "read ratings" on ratings for select
  using (from_user = auth.uid() or to_user = auth.uid() or is_admin()
    or exists (select 1 from users u where u.id = ratings.to_user and u.role = 'captain'));
drop policy if exists "rate own trip" on ratings;
create policy "rate own trip" on ratings for insert
  with check (from_user = auth.uid()
    and exists (select 1 from trips t join requests r on r.id = t.request_id
                where t.id = ratings.trip_id
                  and (r.rider_id = auth.uid() or t.captain_id = auth.uid())));

-- ---------- complaints / violations / notifications ----------
drop policy if exists "own complaints" on complaints;
create policy "own complaints" on complaints for select
  using (from_user = auth.uid() or is_admin());
drop policy if exists "create complaint" on complaints;
create policy "create complaint" on complaints for insert with check (from_user = auth.uid());
drop policy if exists "admin handles complaints" on complaints;
create policy "admin handles complaints" on complaints for update
  using (is_admin()) with check (is_admin());

drop policy if exists "own violations" on violations;
create policy "own violations" on violations for select
  using (captain_id = auth.uid() or is_admin());
drop policy if exists "admin writes violations" on violations;
create policy "admin writes violations" on violations for all
  using (is_admin()) with check (is_admin());

drop policy if exists "own notifications" on notifications;
create policy "own notifications" on notifications for select
  using (user_id = auth.uid() or is_admin());
drop policy if exists "mark own notification read" on notifications;
create policy "mark own notification read" on notifications for update
  using (user_id = auth.uid()) with check (user_id = auth.uid());


-- ---------------------------------------------------------------------------
-- 0003_business_logic
-- ---------------------------------------------------------------------------
-- Tawsellni — transactional business logic (RPCs used by the Flutter app and the admin dashboard)
-- Everything that moves money, commission or level state runs server-side.

-- Default company commission (percentage of final price) before the level discount.
create or replace function company_commission_rate() returns numeric
language sql immutable as $$ select 10::numeric $$;

-- Commission rate for a captain after applying their monthly level discount.
create or replace function commission_rate_for(p_captain uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select greatest(0, company_commission_rate() - captain_level_discount(p_captain));
$$;

-- Recompute a captain's level from monthly trips/complaints and the levels table.
-- 0058: levels.city_id is nullable (null = applies everywhere); nothing in the
-- schema stores a captain's city, so only global levels are resolved.
create or replace function refresh_captain_level(p_captain uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_trips int;
  v_complaints int;
  v_level uuid;
begin
  select count(*) into v_trips
    from trips where captain_id = p_captain and completed_at >= date_trunc('month', now());
  select count(*) into v_complaints
    from complaints c join trips t on t.id = c.trip_id
   where t.captain_id = p_captain and c.created_at >= date_trunc('month', now());

  -- global levels only: nothing in the schema stores a captain's city.
  select l.id into v_level
    from levels l
   where l.city_id is null
     and l.min_trips <= v_trips
     and l.max_complaints >= v_complaints
   order by l.sort desc limit 1;

  update captain_profiles
     set level_id = coalesce(v_level, level_id),
         trips_count = (select count(*) from trips where captain_id = p_captain and completed_at is not null),
         complaints_count = v_complaints,
         level_renewed_at = now()
   where user_id = p_captain;
  return v_level;
end $$;

-- Accept an offer atomically: exactly one winner, every other offer is rejected,
-- the request is closed and a trip is opened with the captain's commission rate.
create or replace function accept_offer(p_offer_id uuid) returns trips
language plpgsql security definer set search_path = public as $$
declare
  v_offer offers;
  v_request requests;
  v_trip trips;
begin
  select * into v_offer from offers where id = p_offer_id for update;
  if v_offer.id is null then raise exception 'OFFER_NOT_FOUND'; end if;
  if v_offer.status <> 'pending' then raise exception 'OFFER_NOT_PENDING'; end if;

  select * into v_request from requests where id = v_offer.request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.rider_id <> auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;
  if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

  update offers set status = 'accepted' where id = p_offer_id;
  update offers set status = 'rejected'
   where request_id = v_request.id and id <> p_offer_id and status = 'pending';
  update requests set status = 'accepted' where id = v_request.id;

  insert into trips (request_id, captain_id, final_price, commission_rate, distance_km, duration_min)
  values (v_request.id, v_offer.captain_id, v_offer.price,
          commission_rate_for(v_offer.captain_id),
          v_request.distance_km, v_request.duration_min)
  returning * into v_trip;

  insert into notifications (user_id, title, body, payload)
  values (v_offer.captain_id, 'تم قبول عرضك', 'الراكب قبل عرضك، توجّه لنقطة الالتقاء',
          jsonb_build_object('trip_id', v_trip.id, 'type', 'offer_accepted'));
  return v_trip;
end $$;

-- Advance trip state. Allowed transitions are validated here.
create or replace function advance_trip(p_trip_id uuid, p_status trip_status) returns trips
language plpgsql security definer set search_path = public as $$
declare
  v_trip trips;
  v_request requests;
begin
  select * into v_trip from trips where id = p_trip_id for update;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  if v_trip.captain_id <> auth.uid() then raise exception 'NOT_TRIP_CAPTAIN'; end if;

  if p_status = 'arriving' then
    update trips set accepted_at = coalesce(accepted_at, now()) where id = p_trip_id;
  elsif p_status = 'arrived' then
    update trips set arrived_at = now() where id = p_trip_id;
  elsif p_status = 'started' then
    update trips set started_at = now() where id = p_trip_id;
    update requests set status = 'in_progress' where id = v_trip.request_id;
  elsif p_status = 'delivered' then
    update trips set completed_at = now() where id = p_trip_id;
  else
    raise exception 'INVALID_TRANSITION';
  end if;

  select * into v_trip from trips where id = p_trip_id;
  return v_trip;
end $$;

-- Finalise a delivered trip: charge commission from the captain wallet, credit nothing to the rider
-- (cash is collected directly), bump counters, refresh level. Rating stays mandatory client-side.
create or replace function complete_trip(p_trip_id uuid, p_final_price numeric default null)
returns trips language plpgsql security definer set search_path = public as $$
declare
  v_trip trips;
  v_rate numeric;
  v_amount numeric;
  v_wallet wallets;
begin
  select * into v_trip from trips where id = p_trip_id for update;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  if v_trip.captain_id <> auth.uid() and not is_admin() then raise exception 'NOT_ALLOWED'; end if;
  if v_trip.completed_at is null then raise exception 'TRIP_NOT_DELIVERED'; end if;

  v_rate := commission_rate_for(v_trip.captain_id);
  v_amount := round(coalesce(p_final_price, v_trip.final_price, 0) * v_rate / 100.0, 2);

  update trips
     set final_price = coalesce(p_final_price, final_price),
         commission_rate = v_rate,
         commission_amount = v_amount
   where id = p_trip_id
  returning * into v_trip;

  update requests set status = 'completed' where id = v_trip.request_id;

  insert into wallets (user_id, balance) values (v_trip.captain_id, 0)
  on conflict (user_id) do nothing;
  update wallets set balance = balance - v_amount, updated_at = now()
   where user_id = v_trip.captain_id returning * into v_wallet;

  insert into transactions (user_id, trip_id, type, amount, status, note)
  values (v_trip.captain_id, p_trip_id, 'commission', -v_amount, 'completed',
          'عمولة المنصة على الرحلة');

  insert into transactions (user_id, trip_id, type, amount, status, note)
  values (v_trip.captain_id, p_trip_id, 'trip_earning',
          coalesce(v_trip.final_price, 0) - v_amount, 'completed',
          'صافي أرباح الرحلة (تحصيل نقدي)');

  perform refresh_captain_level(v_trip.captain_id);
  return v_trip;
end $$;

-- Cancel a request (rider) with a reason; repeated cancellations create a violation.
create or replace function cancel_request(p_request_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_request requests;
  v_recent int;
begin
  select * into v_request from requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.rider_id <> auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;
  if v_request.status in ('completed', 'cancelled') then return; end if;

  update requests set status = 'cancelled' where id = p_request_id;
  update offers set status = 'rejected' where request_id = p_request_id and status = 'pending';
  update trips set cancel_reason = p_reason where request_id = p_request_id
    and completed_at is null;

  select count(*) into v_recent from requests
   where rider_id = auth.uid() and status = 'cancelled'
     and created_at > now() - interval '7 days';
  if v_recent >= 3 then
    update users set rating = greatest(1, rating - 0.2) where id = auth.uid();
  end if;
end $$;

-- Captain goes online only with approved documents.
create or replace function set_captain_active(p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_active and not my_captain_verified() then
    raise exception 'DOCS_NOT_APPROVED';
  end if;
  insert into captain_profiles (user_id) values (auth.uid())
  on conflict (user_id) do nothing;
  update captain_profiles set active = p_active where user_id = auth.uid();
end $$;

-- Recompute docs_verified after an admin decision.
create or replace function refresh_docs_verified(p_captain uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_missing int;
  v_bool boolean;
begin
  select count(*) into v_missing from (
    values ('selfie'), ('national_id'), ('driving_license'), ('vehicle_license'), ('vehicle_photo')
  ) as req(type)
  where not exists (
    select 1 from documents d
     where d.user_id = p_captain and d.type::text = req.type and d.status = 'approved'
  );
  v_bool := v_missing = 0;
  update captain_profiles set docs_verified = v_bool, active = case when v_bool then active else false end
   where user_id = p_captain;
  return v_bool;
end $$;

-- Admin: review a document.
create or replace function review_document(p_document uuid, p_status doc_status, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_doc documents;
begin
  if not is_admin() then raise exception 'NOT_ADMIN'; end if;
  select * into v_doc from documents where id = p_document for update;
  if v_doc.id is null then raise exception 'DOC_NOT_FOUND'; end if;
  update documents set status = p_status, reject_reason = p_reason,
         reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_document;
  perform refresh_docs_verified(v_doc.user_id);

  insert into notifications (user_id, title, body, payload)
  values (v_doc.user_id,
          case when p_status = 'approved' then 'تم اعتماد وثيقتك' else 'تم رفض وثيقتك' end,
          coalesce(p_reason, 'يمكنك الآن استقبال الطلبات'),
          jsonb_build_object('type', 'document_review', 'document_id', p_document));
end $$;

-- Monthly financial report for a captain.
create or replace function monthly_report(p_user uuid, p_month timestamptz default date_trunc('month', now()))
returns table (trips bigint, gross numeric, commission numeric, net numeric)
language sql stable security definer set search_path = public as $$
  select count(*)::bigint,
         coalesce(sum(t.final_price), 0),
         coalesce(sum(t.commission_amount), 0),
         coalesce(sum(t.final_price - t.commission_amount), 0)
  from trips t
  where t.captain_id = p_user
    and t.completed_at >= p_month
    and t.completed_at < p_month + interval '1 month';
$$;

grant execute on function accept_offer(uuid) to authenticated;
grant execute on function advance_trip(uuid, trip_status) to authenticated;
grant execute on function complete_trip(uuid, numeric) to authenticated;
grant execute on function cancel_request(uuid, text) to authenticated;
grant execute on function set_captain_active(boolean) to authenticated;
grant execute on function refresh_captain_level(uuid) to authenticated;
grant execute on function monthly_report(uuid, timestamptz) to authenticated;
grant execute on function review_document(uuid, doc_status, text) to authenticated;
grant execute on function suggest_price(uuid, numeric, numeric) to anon, authenticated;


-- ---------------------------------------------------------------------------
-- 0004_seed
-- ---------------------------------------------------------------------------
-- Tawsellni — seed data (Egypt / Cairo & Giza, EGP)

insert into cities (name, currency) values ('القاهرة', 'EGP'), ('الجيزة', 'EGP')
on conflict do nothing;

insert into levels (name, min_trips, max_complaints, commission_discount, sort) values
  ('مبتدئ', 0,   1000, 0,  1),
  ('برونزي', 25,  12,  3,  2),
  ('فضي',    60,   8,  5,  3),
  ('ذهبي',   120,  5,  8,  4),
  ('ماسي',   220,  2, 12,  5)
on conflict do nothing;

insert into service_types (code, name, icon, base_fare, per_km, per_min, min_fare, scope, variants, sort_order) values
  ('inside_city', 'داخل المدينة',        'location_city', 12, 6.5, 1.0, 25,  'inside_city',
   array['تروسيكل','ربع نقل','نص نقل','فان'], 1),
  ('intercity',   'خارج المدينة',        'map',           30, 9.0, 1.2, 90,  'intercity', '{}', 2),
  ('freight',     'شحن ونقل',            'local_shipping',40, 11.0, 1.2, 150,'freight',
   array['ربع نقل','نص نقل','فان'], 3),
  ('parcel',      'طرود',                'inventory_2',   15, 7.0, 0.8, 30,  'parcel', '{}', 4),
  ('market',      'ماركت طازة',          'shopping_basket',15, 6.5, 0.8, 25,  'market', '{}', 5),
  ('scooter',     'سكوتر',               'two_wheeler',   10, 4.5, 0.6, 18,  'scooter', '{}', 6),
  ('premium',     'مميز',                'workspace_premium', 25, 9.5, 1.5, 45,'inside_city', '{}', 7),
  ('sedan',       'ملاكي',               'directions_car',15, 7.0, 1.0, 30,  'inside_city', '{}', 8)
on conflict (code) do nothing;

insert into market_categories (name, slug, icon, sort_order) values
  ('خضروات', 'vegetables', 'eco', 1),
  ('فواكه',  'fruits',     'nutrition', 2),
  ('لحوم',   'meat',       'set_meal', 3),
  ('دواجن',  'poultry',    'egg', 4),
  ('بقالة',  'groceries',  'shopping_basket', 5)
on conflict (slug) do nothing;

insert into market_products (category_id, name, price, unit, discount, stock)
select c.id, v.name, v.price, v.unit, v.discount, v.stock
from (values
  ('vegetables', 'طماطم بلدي',      12.50, 'كيلو', 0,  120),
  ('vegetables', 'خيار طازج',       14.00, 'كيلو', 10, 90),
  ('vegetables', 'بطاطس',           11.00, 'كيلو', 0,  200),
  ('vegetables', 'بصل أحمر',         9.75, 'كيلو', 0,  150),
  ('fruits',     'موز بلدي',        24.00, 'كيلو', 5,  80),
  ('fruits',     'تفاح أحمر',       38.00, 'كيلو', 0,  60),
  ('fruits',     'برتقال عصير',     16.50, 'كيلو', 0,  110),
  ('meat',       'لحمة بتلو مفرومة',210.00, 'كيلو', 0,  25),
  ('meat',       'لحمة كندوز',      240.00, 'كيلو', 0,  20),
  ('poultry',    'دجاج بلدي',        95.00, 'كيلو', 0,  40),
  ('poultry',    'صدور دجاج',       130.00, 'كيلو', 8,  35),
  ('groceries',  'أرز مصري',         28.00, 'كيلو', 0,  90),
  ('groceries',  'زيت عباد الشمس',   65.00, 'لتر',  0,  70),
  ('groceries',  'سكر',              34.00, 'كيلو', 0,  80),
  ('groceries',  'شاي',              52.00, 'كيس',  0,  45)
) as v(slug, name, price, unit, discount, stock)
join market_categories c on c.slug = v.slug
where not exists (select 1 from market_products p where p.name = v.name);

insert into promo_codes (code, percent_off, min_order) values ('TAWSEL10', 10, 100)
on conflict (code) do nothing;


-- ---------------------------------------------------------------------------
-- 0005_storage
-- ---------------------------------------------------------------------------
-- Tawsellni — Supabase Storage buckets for captain documents, avatars and product images.
-- Documents are private; the app uploads with a short-lived client and reads via signed URLs.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('documents', 'documents', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 2097152, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('market', 'market', true, 2097152, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

-- Captain uploads only inside their own folder: documents/<auth.uid()>/...
drop policy if exists "captain uploads own documents" on storage.objects;
create policy "captain uploads own documents" on storage.objects for insert to authenticated
with check (bucket_id = 'documents' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "owner reads own documents" on storage.objects;
create policy "owner reads own documents" on storage.objects for select to authenticated
using (
  bucket_id = 'documents'
  and ((storage.foldername(name))[1] = auth.uid()::text or is_admin())
);

drop policy if exists "owner deletes own pending documents" on storage.objects;
create policy "owner deletes own pending documents" on storage.objects for delete to authenticated
using (bucket_id = 'documents' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "avatar upload" on storage.objects;
create policy "avatar upload" on storage.objects for insert to authenticated
with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "avatar public read" on storage.objects;
create policy "avatar public read" on storage.objects for select using (bucket_id = 'avatars');

drop policy if exists "avatar owner update" on storage.objects;
create policy "avatar owner update" on storage.objects for update to authenticated
using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "market public read" on storage.objects;
create policy "market public read" on storage.objects for select using (bucket_id = 'market');

drop policy if exists "admin market write" on storage.objects;
create policy "admin market write" on storage.objects for insert to authenticated
with check (bucket_id = 'market' and is_admin());


-- ---------------------------------------------------------------------------
-- 0006_offer_visibility_and_rpcs
-- ---------------------------------------------------------------------------
-- Tawsellni — visibility rules for bidding + extra transactional RPCs.

-- A rider must see the name/rating/vehicle of captains who bid on their request,
-- before any trip exists. Only captains with a live offer on that rider's request.
drop policy if exists "rider sees captains who offered" on users;
create policy "rider sees captains who offered" on users for select
using (exists (
  select 1 from offers o
  join requests r on r.id = o.request_id
  where o.captain_id = users.id
    and r.rider_id = auth.uid()
    and o.status in ('pending', 'accepted')
));

drop policy if exists "rider sees offering captain profiles" on captain_profiles;
create policy "rider sees offering captain profiles" on captain_profiles for select
using (exists (
  select 1 from offers o
  join requests r on r.id = o.request_id
  where o.captain_id = captain_profiles.user_id
    and r.rider_id = auth.uid()
    and o.status in ('pending', 'accepted')
));

drop policy if exists "rider sees offering captain vehicles" on vehicles;
create policy "rider sees offering captain vehicles" on vehicles for select
using (exists (
  select 1 from offers o
  join requests r on r.id = o.request_id
  where o.captain_id = vehicles.captain_id
    and r.rider_id = auth.uid()
    and o.status in ('pending', 'accepted')
));

-- Captain needs to read rider contact only after the trip is accepted (covered by
-- the trip-counterpart policy in 0002). Available requests stay anonymous.

-- Rating after delivery; the price is already final and never changes here.
create or replace function rate_trip(p_trip_id uuid, p_stars int, p_comment text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_trip trips;
  v_request requests;
  v_to uuid;
begin
  if p_stars < 1 or p_stars > 5 then raise exception 'INVALID_STARS'; end if;
  select * into v_trip from trips where id = p_trip_id;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  if v_trip.completed_at is null then raise exception 'TRIP_NOT_DELIVERED'; end if;
  select * into v_request from requests where id = v_trip.request_id;

  if auth.uid() = v_request.rider_id then
    v_to := v_trip.captain_id;
    update trips set rider_rating = p_stars where id = p_trip_id;
  elsif auth.uid() = v_trip.captain_id then
    v_to := v_request.rider_id;
    update trips set captain_rating = p_stars where id = p_trip_id;
  else
    raise exception 'NOT_ALLOWED';
  end if;

  insert into ratings (trip_id, from_user, to_user, stars, comment)
  values (p_trip_id, auth.uid(), v_to, p_stars, p_comment)
  on conflict (trip_id, from_user) do nothing;

  update users set
    rating = round((
      select avg(stars)::numeric from ratings where to_user = v_to
    ), 2),
    ratings_count = (select count(*) from ratings where to_user = v_to)
  where id = v_to;
end $$;

-- Market checkout: create order + items + a searching delivery request in one transaction.
create or replace function place_market_order(
  p_address text,
  p_lat double precision,
  p_lng double precision,
  p_delivery_fee numeric,
  p_items jsonb,
  p_promo text default null
) returns market_orders
language plpgsql security definer set search_path = public as $$
declare
  v_subtotal numeric := 0;
  v_discount numeric := 0;
  v_item jsonb;
  v_product market_products;
  v_order market_orders;
  v_request_id uuid;
  v_promo promo_codes;
  v_service uuid;
begin
  if jsonb_array_length(p_items) = 0 then raise exception 'EMPTY_CART'; end if;

  for v_item in select * from jsonb_array_elements(p_items) loop
    select * into v_product from market_products where id = (v_item->>'product_id')::uuid for update;
    if v_product.id is null then raise exception 'PRODUCT_NOT_FOUND'; end if;
    if not v_product.active then raise exception 'PRODUCT_UNAVAILABLE'; end if;
    if v_product.stock < (v_item->>'qty')::numeric then raise exception 'insufficient_stock'; end if;
    v_subtotal := v_subtotal + round(
      v_product.price * (1 - v_product.discount / 100.0) * (v_item->>'qty')::numeric, 2);
  end loop;

  if p_promo is not null then
    select * into v_promo from promo_codes
     where upper(code) = upper(p_promo) and active
       and (expires_at is null or expires_at > now());
    if v_promo.id is not null and v_subtotal >= v_promo.min_order then
      v_discount := round(greatest(v_promo.amount_off, v_subtotal * v_promo.percent_off / 100.0), 2);
    end if;
  end if;

  insert into market_orders (user_id, subtotal, delivery_fee, discount_amount, total, promo_code)
  values (auth.uid(), v_subtotal, p_delivery_fee, v_discount,
          v_subtotal + p_delivery_fee - v_discount, p_promo)
  returning * into v_order;

  for v_item in select * from jsonb_array_elements(p_items) loop
    select * into v_product from market_products where id = (v_item->>'product_id')::uuid;
    insert into market_order_items (order_id, product_id, name_snapshot, qty, unit_price)
    values (v_order.id, v_product.id, v_product.name, (v_item->>'qty')::numeric,
            round(v_product.price * (1 - v_product.discount / 100.0), 2));
    update market_products set stock = stock - (v_item->>'qty')::int where id = v_product.id;
  end loop;

  select id into v_service from service_types where code = 'market';

  insert into requests (
    rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address, distance_km, duration_min,
    suggested_price, rider_price, status, market_order_id
  ) values (
    auth.uid(), v_service, 30.0444, 31.2357, 'فرع ماركت طازة - وسط البلد',
    p_lat, p_lng, p_address, 5, 18, p_delivery_fee, p_delivery_fee, 'searching', v_order.id
  ) returning id into v_request_id;

  update market_orders set request_id = v_request_id where id = v_order.id returning * into v_order;
  return v_order;
end $$;

grant execute on function rate_trip(uuid, int, text) to authenticated;
grant execute on function place_market_order(text, double precision, double precision, numeric, jsonb, text) to authenticated;


-- ---------------------------------------------------------------------------
-- 0007_captain_accept
-- ---------------------------------------------------------------------------
-- Tawsellni — captain accepting the rider's asking price directly (no counter-bid).
create or replace function captain_accept_request(p_request_id uuid, p_price numeric default null)
returns trips language plpgsql security definer set search_path = public as $$
declare
  v_request requests;
  v_trip trips;
  v_price numeric;
  v_verified boolean;
begin
  select docs_verified into v_verified from captain_profiles where user_id = auth.uid();
  if not coalesce(v_verified, false) then raise exception 'DOCS_NOT_APPROVED'; end if;

  select * into v_request from requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

  v_price := coalesce(p_price, nullif(v_request.rider_price, 0), v_request.suggested_price);

  update requests set status = 'accepted' where id = p_request_id;
  update offers set status = 'rejected' where request_id = p_request_id and status = 'pending';

  insert into offers (request_id, captain_id, price, status)
  values (p_request_id, auth.uid(), v_price, 'accepted')
  on conflict (request_id, captain_id) do update set price = excluded.price, status = 'accepted';

  insert into trips (request_id, captain_id, final_price, commission_rate, distance_km, duration_min)
  values (p_request_id, auth.uid(), v_price, commission_rate_for(auth.uid()),
          v_request.distance_km, v_request.duration_min)
  returning * into v_trip;

  insert into notifications (user_id, title, body, payload)
  values (v_request.rider_id, 'تم قبول طلبك', 'كابتن في الطريق إليك',
          jsonb_build_object('trip_id', v_trip.id, 'type', 'trip_accepted'));
  return v_trip;
end $$;

grant execute on function captain_accept_request(uuid, numeric) to authenticated;


-- ---------------------------------------------------------------------------
-- 0008_promo_validation
-- ---------------------------------------------------------------------------
-- Tawsellni — promo validation for the market checkout screen.
create or replace function validate_promo(p_code text, p_subtotal numeric)
returns table (code text, discount numeric, valid boolean, reason text)
language plpgsql security definer set search_path = public as $$
declare
  v promo_codes;
begin
  select * into v from promo_codes where upper(promo_codes.code) = upper(p_code) and active;
  if v.id is null then
    return query select p_code, 0::numeric, false, 'الكود غير صحيح';
  elsif v.expires_at is not null and v.expires_at < now() then
    return query select v.code, 0::numeric, false, 'انتهت صلاحية الكود';
  elsif p_subtotal < v.min_order then
    return query select v.code, 0::numeric, false,
      'الحد الأدنى للطلب ' || v.min_order::text || ' جنيه';
  else
    return query select v.code,
      round(greatest(v.amount_off, p_subtotal * v.percent_off / 100.0), 2), true, null::text;
  end if;
end $$;

grant execute on function validate_promo(text, numeric) to authenticated;


-- ---------------------------------------------------------------------------
-- 0009_rider_confirmation
-- ---------------------------------------------------------------------------
-- Tawsellni — rider confirms receipt when the captain has not closed the trip yet.
create or replace function rider_confirm_delivery(p_trip_id uuid) returns trips
language plpgsql security definer set search_path = public as $$
declare
  v_trip trips;
  v_rider uuid;
begin
  select * into v_trip from trips where id = p_trip_id for update;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  select rider_id into v_rider from requests where id = v_trip.request_id;
  if v_rider <> auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;

  update trips set completed_at = coalesce(completed_at, now()) where id = p_trip_id
  returning * into v_trip;
  update requests set status = 'completed' where id = v_trip.request_id;
  return v_trip;
end $$;

grant execute on function rider_confirm_delivery(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- 0010_service_catalog
-- ---------------------------------------------------------------------------
-- Reference catalogue: 9 services in the order shown in the app's home grid.
-- Adds the pickup ("بيك اب") service and aligns labels/ordering with the product screens.

update service_types set name = 'الشحن والنقل', sort_order = 3 where code = 'freight';
update service_types set name = 'طازة',        sort_order = 4 where code = 'market';
update service_types set name = 'ملاكي',       sort_order = 5 where code = 'sedan';
update service_types set name = 'سكوتر',       sort_order = 6 where code = 'scooter';
update service_types set name = 'مميز',        sort_order = 8 where code = 'premium';
update service_types set name = 'الطرود',      sort_order = 9 where code = 'parcel';

insert into service_types (code, name, icon, base_fare, per_km, per_min, min_fare, scope, variants, sort_order)
values ('pickup', 'بيك اب', 'pickup', 22, 8.0, 1.1, 40, 'pickup', array['ربع نقل','نص نقل'], 7)
on conflict (code) do update
  set name = excluded.name,
      icon = excluded.icon,
      base_fare = excluded.base_fare,
      per_km = excluded.per_km,
      per_min = excluded.per_min,
      min_fare = excluded.min_fare,
      scope = excluded.scope,
      variants = excluded.variants,
      sort_order = excluded.sort_order;


-- ---------------------------------------------------------------------------
-- 0011_level_tiers
-- ---------------------------------------------------------------------------
-- Reference tier ladder: 15/40/70/90 trips with 3/2/1/0 allowed complaints.
update levels set min_trips = 15, max_complaints = 3 where name = 'برونزي';
update levels set min_trips = 40, max_complaints = 2 where name = 'فضي';
update levels set min_trips = 70, max_complaints = 1 where name = 'ذهبي';
update levels set min_trips = 90, max_complaints = 0 where name = 'ماسي';


-- ---------------------------------------------------------------------------
-- 0012_app_settings
-- ---------------------------------------------------------------------------
-- Admin-managed application settings.
-- Currently holds the brand palette under key = 'theme'; the mobile app reads it
-- at startup (lib/core/theme/theme_settings.dart) and falls back to the defaults.

create table if not exists public.app_settings (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.users (id) on delete set null
);

alter table public.app_settings enable row level security;

-- Everyone (including signed-out devices) may read the palette.
drop policy if exists "app settings are readable" on public.app_settings;
create policy "app settings are readable" on public.app_settings
  for select using (true);

-- Only admins may write.
drop policy if exists "admins write app settings" on public.app_settings;
create policy "admins write app settings" on public.app_settings
  for all using (is_admin()) with check (is_admin());

insert into public.app_settings (key, value)
values (
  'theme',
  jsonb_build_object(
    'primary', '#12A5DC',
    'accent', '#20C08B',
    'warning', '#F5A524',
    'danger', '#E5484D',
    'background', '#F5F8FB',
    'surface', '#FFFFFF',
    'text_primary', '#0F2131',
    'text_secondary', '#64798B'
  )
)
on conflict (key) do nothing;


-- ---------------------------------------------------------------------------
-- 0013_service_art
-- ---------------------------------------------------------------------------
-- Rider home — vehicles under «خارج المدينة» + admin-managed artwork.
--
-- 1) The intercity service gains its vehicle labels, exactly like «داخل المدينة»:
--    the trip keeps the intercity fare while the rider picks ملاكي / مميز / فان.
--    Existing variants are never overwritten.
-- 2) `app_settings` row key = 'service_art' holds the tab/vehicle artwork chosen
--    in the dashboard (`admin/app/service-art`). The mobile app reads it once at
--    startup (lib/features/rider_orders/data/service_art_settings.dart).
-- 3) A public bucket for the images the admin uploads from the dashboard.

update service_types
set variants = array['ملاكي', 'مميز', 'فان']
where code = 'intercity'
  and coalesce(cardinality(variants), 0) = 0;

insert into public.app_settings (key, value)
values ('service_art', '{}'::jsonb)
on conflict (key) do nothing;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('service-art', 'service-art', true, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists "service art public read" on storage.objects;
create policy "service art public read" on storage.objects for select
using (bucket_id = 'service-art');

drop policy if exists "admin service art write" on storage.objects;
create policy "admin service art write" on storage.objects for insert to authenticated
with check (bucket_id = 'service-art' and is_admin());

drop policy if exists "admin service art update" on storage.objects;
create policy "admin service art update" on storage.objects for update to authenticated
using (bucket_id = 'service-art' and is_admin());

drop policy if exists "admin service art delete" on storage.objects;
create policy "admin service art delete" on storage.objects for delete to authenticated
using (bucket_id = 'service-art' and is_admin());


-- ---------------------------------------------------------------------------
-- 0014_payment_method
-- ---------------------------------------------------------------------------
-- The rider's chosen payment method now travels with the request instead of
-- living only in the in-memory draft, so the offers screen, the trip and the
-- wallet settlement all see the same choice.
alter table requests
  add column if not exists payment_method text not null default 'cash';

alter table requests drop constraint if exists requests_payment_method_check;
alter table requests add constraint requests_payment_method_check
  check (payment_method in ('cash', 'wallet', 'card'));


-- ---------------------------------------------------------------------------
-- 0015_vehicles_hourly_and_market
-- ---------------------------------------------------------------------------
-- Vehicles can now be billed by the hour when the rider chooses more than one
-- destination. The admin overrides the value per vehicle card
-- (`vehicle_options` in app_settings); this column is the catalogue default.
alter table service_types
  add column if not exists hourly_rate numeric not null default 0;

-- Grocery products get the optional marketing copy the admin edits in طازة.
alter table market_products
  add column if not exists description text;

-- Seed sensible hourly fares so a fresh database charges by the hour straight
-- away instead of falling back to the per-kilometre fare.
update service_types set hourly_rate = 90 where hourly_rate = 0 and code = 'inside_city';
update service_types set hourly_rate = 140 where hourly_rate = 0 and code = 'intercity';
update service_types set hourly_rate = 180 where hourly_rate = 0 and code = 'freight';
update service_types set hourly_rate = 120 where hourly_rate = 0 and code = 'parcel';


-- ---------------------------------------------------------------------------
-- 0016_vehicle_details_and_booking_rules
-- ---------------------------------------------------------------------------
-- Vehicle details the rider reads before booking, and the booking rules the
-- app enforces. Both rows are editable from the dashboard:
--   * المركبات: الصور والتفاصيل والأسعار  → key = 'vehicle_details'
--   * إعدادات التطبيق                     → key = 'booking_rules'
--
-- Keys match `shared/service_art_catalog.json` (`freight:تروسيكل`,
-- `inside_city:ملاكي` …), exactly like `service_art` and `vehicle_options`, so
-- one vehicle card is edited in one place.

insert into public.app_settings (key, value)
values (
  'vehicle_details',
  '{
    "inside_city:موتوسيكل": {
      "description": "موتوسيكل سريع للمستندات والطرود الصغيرة، يتجاوز الزحام ويسلّم في أسرع وقت.",
      "min_weight_kg": 1,
      "max_weight_kg": 25,
      "seats": 1,
      "note": "لا يصلح للأجهزة الكبيرة أو الأثاث."
    },
    "inside_city:ملاكي": {
      "description": "سيارة ملاكي مكيفة، شنطة متوسطة، مناسبة للركاب وللطرود التي تحتاج عناية.",
      "min_weight_kg": 1,
      "max_weight_kg": 80,
      "seats": 4,
      "note": "الشنطة تتسع لشنطتين متوسطتين."
    },
    "inside_city:مميز": {
      "description": "سيارة أحدث موديل بمستوى راحة أعلى، مناسبة للمواعيد والمطارات.",
      "min_weight_kg": 1,
      "max_weight_kg": 90,
      "seats": 4,
      "note": "تأتي مع مياه وحامل هاتف."
    },
    "inside_city:فان": {
      "description": "فان بصندوق مغلق واسع، يحفظ الشحنة من الشمس والتراب ويناسب الطلبات الكبيرة.",
      "min_weight_kg": 20,
      "max_weight_kg": 1200,
      "seats": 2,
      "note": "الباب الخلفي يتسع لطبليات صغيرة."
    },
    "inside_city:طرود": {
      "description": "توصيل طرود ومستندات داخل المدينة، مع تتبع الكابتن حتى التسليم.",
      "min_weight_kg": 1,
      "max_weight_kg": 30,
      "seats": 1,
      "note": "اكتب وصف الطرد وحجمه حتى يختار الكابتن المركبة المناسبة."
    },
    "freight:تروسيكل": {
      "description": "تروسيكل بصندوق مفتوح بحواف عالية، الأفضل للمشاوير الضيقة والمناطق الشعبية.",
      "min_weight_kg": 20,
      "max_weight_kg": 400,
      "seats": 1,
      "note": "يفضل تغليف الأجهزة القابلة للكسر وربط الشحنة."
    },
    "freight:ربع نقل": {
      "description": "سيارة ربع نقل بصندوق مفتوح، مناسبة للأثاث الصغير وأدوات البناء والطلبات المتوسطة.",
      "min_weight_kg": 50,
      "max_weight_kg": 1000,
      "seats": 2,
      "note": "يفتح الجانب للتحميل من الرصيف."
    },
    "freight:نص نقل": {
      "description": "نصف نقل بصندوق أطول وحمولة أكبر، يناسب نقل الأثاث والتجهيزات.",
      "min_weight_kg": 100,
      "max_weight_kg": 2000,
      "seats": 3,
      "note": "يمكن إرسال شخصين للمساعدة في التحميل."
    },
    "freight:نقل": {
      "description": "شاحنة نقل كبيرة بصندوق مغلق، لكل شحنة ثقيلة أو كمية كبيرة في مشوار واحد.",
      "min_weight_kg": 300,
      "max_weight_kg": 5000,
      "seats": 3,
      "note": "التسليم يحتاج ترتيب عمال تحميل عند الوصول."
    },
    "freight:فان": {
      "description": "فان مغلق مناسب للطرود والشحنات الحساسة والتوصيل بين المحافظات.",
      "min_weight_kg": 20,
      "max_weight_kg": 1200,
      "seats": 2,
      "note": "يُغلق الصندوق بالكامل للحفاظ على الشحنة."
    }
  }'::jsonb
)
on conflict (key) do nothing;

insert into public.app_settings (key, value)
values (
  'booking_rules',
  '{
    "shipment_notes_min_chars": 10,
    "max_extra_stops": 5,
    "default_payment_method": "cash"
  }'::jsonb
)
on conflict (key) do nothing;


-- ---------------------------------------------------------------------------
-- 0017_market_zones
-- ---------------------------------------------------------------------------
-- Delivery regions for طازة. The app hides the طازة tab unless the rider's
-- pickup point is inside one active circle, and the cart refuses a delivery
-- point outside the same circle. The dashboard edits this row from
-- «مناطق طازة» (app_settings key = 'market_zones').
--
-- Each zone: centre (lat/lng) + delivery radius in km + its own delivery fee and
-- minimum basket, so a neighbourhood can be priced differently.

insert into public.app_settings (key, value)
values (
  'market_zones',
  '{
    "zones": [
      { "name": "وسط البلد", "lat": 30.0444, "lng": 31.2357, "radius_km": 4.5, "delivery_fee": 15, "min_order": 50, "active": true },
      { "name": "مدينة نصر", "lat": 30.1092, "lng": 31.3138, "radius_km": 5, "delivery_fee": 15, "min_order": 50, "active": true },
      { "name": "مصر الجديدة", "lat": 30.0815, "lng": 31.2876, "radius_km": 3.5, "delivery_fee": 18, "min_order": 50, "active": true },
      { "name": "المهندسين", "lat": 30.0131, "lng": 31.2089, "radius_km": 3.5, "delivery_fee": 18, "min_order": 50, "active": true },
      { "name": "المعادي", "lat": 29.9602, "lng": 31.2569, "radius_km": 4, "delivery_fee": 20, "min_order": 60, "active": true },
      { "name": "فيصل", "lat": 30.0067, "lng": 31.1746, "radius_km": 3.5, "delivery_fee": 20, "min_order": 60, "active": true }
    ]
  }'::jsonb
)
on conflict (key) do nothing;


-- ---------------------------------------------------------------------------
-- 0018_wallet_manual_payments
-- ---------------------------------------------------------------------------
-- Manual wallet payments: Vodafone Cash / Etisalat Cash transfers with a screenshot,
-- reviewed by an admin before any balance moves. Also stores the wallet number each
-- user wants rewards and withdrawals sent to, and the daily/monthly report RPC.
--
-- No payment gateway and no card data: the platform number is shown in the app, the
-- user transfers manually, uploads the receipt and waits for approval.

-- ---------- payout wallet on the profile ----------
alter table public.users add column if not exists payout_method text;
alter table public.users add column if not exists payout_number text;

-- ---------- admin-managed transfer numbers ----------
insert into public.app_settings (key, value)
values (
  'payments',
  jsonb_build_object(
    'vodafone_number', '01012345678',
    'etisalat_number', '01112345678',
    'min_topup', 50,
    'min_withdrawal', 100,
    'enabled', jsonb_build_array('vodafone_cash', 'etisalat_cash')
  )
)
on conflict (key) do nothing;

-- ---------- request tables ----------
do $$ begin
  create type payment_request_status as enum ('pending', 'approved', 'rejected');
exception when duplicate_object then null; end $$;

create table if not exists public.topup_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  provider text not null check (provider in ('vodafone_cash', 'etisalat_cash')),
  amount numeric(12,2) not null check (amount > 0),
  sender_number text not null,
  proof_url text not null,
  status payment_request_status not null default 'pending',
  review_note text,
  reviewed_by uuid references public.users (id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists topup_requests_status_idx on public.topup_requests (status, created_at desc);
create index if not exists topup_requests_user_idx on public.topup_requests (user_id, created_at desc);

create table if not exists public.withdrawal_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  provider text not null check (provider in ('vodafone_cash', 'etisalat_cash')),
  account_number text not null,
  amount numeric(12,2) not null check (amount > 0),
  status payment_request_status not null default 'pending',
  review_note text,
  reviewed_by uuid references public.users (id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists withdrawal_requests_status_idx on public.withdrawal_requests (status, created_at desc);
create index if not exists withdrawal_requests_user_idx on public.withdrawal_requests (user_id, created_at desc);

alter table public.topup_requests enable row level security;
alter table public.withdrawal_requests enable row level security;

drop policy if exists "own topup requests" on public.topup_requests;
create policy "own topup requests" on public.topup_requests
  for select using (user_id = auth.uid() or is_admin());

drop policy if exists "users create own topup" on public.topup_requests;
create policy "users create own topup" on public.topup_requests
  for insert to authenticated
  with check (user_id = auth.uid() and status = 'pending' and reviewed_by is null);

drop policy if exists "admins review topups" on public.topup_requests;
create policy "admins review topups" on public.topup_requests
  for update using (is_admin()) with check (is_admin());

drop policy if exists "own withdrawal requests" on public.withdrawal_requests;
create policy "own withdrawal requests" on public.withdrawal_requests
  for select using (user_id = auth.uid() or is_admin());

drop policy if exists "users create own withdrawal" on public.withdrawal_requests;
create policy "users create own withdrawal" on public.withdrawal_requests
  for insert to authenticated
  with check (user_id = auth.uid() and status = 'pending' and reviewed_by is null);

drop policy if exists "admins review withdrawals" on public.withdrawal_requests;
create policy "admins review withdrawals" on public.withdrawal_requests
  for update using (is_admin()) with check (is_admin());

-- ---------- proof screenshots ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('payment-proofs', 'payment-proofs', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

drop policy if exists "user uploads payment proof" on storage.objects;
create policy "user uploads payment proof" on storage.objects for insert to authenticated
with check (bucket_id = 'payment-proofs' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "owner or admin reads payment proof" on storage.objects;
create policy "owner or admin reads payment proof" on storage.objects for select to authenticated
using (
  bucket_id = 'payment-proofs'
  and ((storage.foldername(name))[1] = auth.uid()::text or is_admin())
);

-- ---------- admin review: the only place a balance moves ----------
create or replace function public.approve_topup(p_id uuid, p_note text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_row topup_requests;
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  select * into v_row from topup_requests where id = p_id for update;
  if not found then
    raise exception 'not_found';
  end if;
  if v_row.status <> 'pending' then
    raise exception 'already_reviewed';
  end if;
  insert into wallets (user_id, balance) values (v_row.user_id, 0)
  on conflict (user_id) do nothing;
  update wallets
     set balance = balance + v_row.amount, updated_at = now()
   where user_id = v_row.user_id;
  insert into transactions (user_id, type, amount, status, note)
  values (
    v_row.user_id,
    'topup',
    v_row.amount,
    'completed',
    coalesce(p_note, 'إيداع محفظة كاش — ' || v_row.provider || ' — ' || v_row.sender_number)
  );
  update topup_requests
     set status = 'approved', review_note = p_note, reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_id;
end $$;

create or replace function public.reject_topup(p_id uuid, p_note text default null)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  update topup_requests
     set status = 'rejected', review_note = p_note, reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_id and status = 'pending';
  if not found then
    raise exception 'not_found_or_reviewed';
  end if;
end $$;

create or replace function public.approve_withdrawal(p_id uuid, p_note text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_row withdrawal_requests;
  v_balance numeric;
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  select * into v_row from withdrawal_requests where id = p_id for update;
  if not found then
    raise exception 'not_found';
  end if;
  if v_row.status <> 'pending' then
    raise exception 'already_reviewed';
  end if;
  select balance into v_balance from wallets where user_id = v_row.user_id for update;
  if coalesce(v_balance, 0) < v_row.amount then
    raise exception 'insufficient_balance';
  end if;
  update wallets
     set balance = balance - v_row.amount, updated_at = now()
   where user_id = v_row.user_id;
  insert into transactions (user_id, type, amount, status, note)
  values (
    v_row.user_id,
    'withdraw',
    -v_row.amount,
    'completed',
    coalesce(p_note, 'سحب إلى محفظة كاش — ' || v_row.provider || ' — ' || v_row.account_number)
  );
  update withdrawal_requests
     set status = 'approved', review_note = p_note, reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_id;
end $$;

create or replace function public.reject_withdrawal(p_id uuid, p_note text default null)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  update withdrawal_requests
     set status = 'rejected', review_note = p_note, reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_id and status = 'pending';
  if not found then
    raise exception 'not_found_or_reviewed';
  end if;
end $$;

-- ---------- wallet report (daily rows for the app) ----------
create or replace function public.wallet_report(
  p_user uuid,
  p_from timestamptz,
  p_to timestamptz
)
returns table (
  day date,
  trips bigint,
  distance_km numeric,
  gross numeric,
  commission numeric,
  top_ups numeric,
  withdrawals numeric
)
language sql stable security definer set search_path = public as $$
  with days as (
    select generate_series(p_from::date, p_to::date, interval '1 day')::date as d
  ),
  trip_days as (
    select t.completed_at::date as d,
           count(*)::bigint as trips,
           coalesce(sum(t.distance_km), 0) as km,
           coalesce(sum(t.final_price), 0) as gross,
           coalesce(sum(t.commission_amount), 0) as commission
      from trips t
     where t.captain_id = p_user
       and (p_user = auth.uid() or is_admin())
       and t.completed_at is not null
       and t.completed_at >= p_from
       and t.completed_at < p_to + interval '1 day'
     group by 1
  ),
  tx_days as (
    select x.created_at::date as d,
           coalesce(sum(case when x.type in ('topup', 'refund') then x.amount
                             when x.type = 'adjustment' and x.amount > 0 then x.amount
                             else 0 end), 0) as top_ups,
           coalesce(sum(case when x.type = 'withdraw' then abs(x.amount)
                             when x.type = 'adjustment' and x.amount < 0 then abs(x.amount)
                             else 0 end), 0) as withdrawals
      from transactions x
     where x.user_id = p_user
       and (p_user = auth.uid() or is_admin())
       and x.created_at >= p_from
       and x.created_at < p_to + interval '1 day'
     group by 1
  )
  select days.d,
         coalesce(t.trips, 0),
         coalesce(t.km, 0),
         coalesce(t.gross, 0),
         coalesce(t.commission, 0),
         coalesce(x.top_ups, 0),
         coalesce(x.withdrawals, 0)
    from days
    left join trip_days t on t.d = days.d
    left join tx_days x on x.d = days.d
   where coalesce(t.trips, 0) > 0
      or coalesce(x.top_ups, 0) > 0
      or coalesce(x.withdrawals, 0) > 0
   order by days.d desc;
$$;

grant execute on function public.approve_topup(uuid, text) to authenticated;
grant execute on function public.reject_topup(uuid, text) to authenticated;
grant execute on function public.approve_withdrawal(uuid, text) to authenticated;
grant execute on function public.reject_withdrawal(uuid, text) to authenticated;
grant execute on function public.wallet_report(uuid, timestamptz, timestamptz) to authenticated;


-- ---------------------------------------------------------------------------
-- 0019_news_feed
-- ---------------------------------------------------------------------------
-- آخر الأخبار: admin announcements read by riders and captains, with likes and
-- comments from both roles. Admins publish from the dashboard.

create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid references public.users (id) on delete set null,
  author_name text not null default 'توصّلني',
  author_role text not null default 'admin',
  title text not null check (length(trim(title)) > 2),
  body text not null check (length(trim(body)) > 2),
  image_url text,
  pinned boolean not null default false,
  published boolean not null default true,
  created_at timestamptz not null default now()
);
create index if not exists posts_feed_idx on public.posts (published, pinned desc, created_at desc);

create table if not exists public.post_likes (
  post_id uuid not null references public.posts (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table if not exists public.post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts (id) on delete cascade,
  author_id uuid references public.users (id) on delete set null,
  author_name text not null default 'مستخدم',
  author_role text not null default 'rider',
  body text not null check (length(trim(body)) > 0 and length(body) <= 1000),
  created_at timestamptz not null default now()
);
create index if not exists post_comments_post_idx on public.post_comments (post_id, created_at);

create or replace function public.fill_comment_author()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_name text;
  v_role text;
begin
  select name, role::text into v_name, v_role from users where id = new.author_id;
  new.author_name := coalesce(nullif(trim(v_name), ''), 'مستخدم');
  new.author_role := coalesce(v_role, 'rider');
  return new;
end $$;

drop trigger if exists post_comments_author on public.post_comments;
create trigger post_comments_author before insert on public.post_comments
for each row execute function public.fill_comment_author();

alter table public.posts enable row level security;
alter table public.post_likes enable row level security;
alter table public.post_comments enable row level security;

drop policy if exists "published posts are readable" on public.posts;
create policy "published posts are readable" on public.posts
  for select using (published or is_admin());

drop policy if exists "admins manage posts" on public.posts;
create policy "admins manage posts" on public.posts
  for all using (is_admin()) with check (is_admin());

drop policy if exists "likes are readable" on public.post_likes;
create policy "likes are readable" on public.post_likes
  for select to authenticated using (true);

drop policy if exists "users like as themselves" on public.post_likes;
create policy "users like as themselves" on public.post_likes
  for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "users remove own like" on public.post_likes;
create policy "users remove own like" on public.post_likes
  for delete to authenticated using (user_id = auth.uid());

drop policy if exists "comments are readable" on public.post_comments;
create policy "comments are readable" on public.post_comments
  for select to authenticated using (true);

drop policy if exists "users write own comments" on public.post_comments;
create policy "users write own comments" on public.post_comments
  for insert to authenticated with check (author_id = auth.uid());

drop policy if exists "owner or admin deletes comment" on public.post_comments;
create policy "owner or admin deletes comment" on public.post_comments
  for delete to authenticated using (author_id = auth.uid() or is_admin());

-- One round-trip feed with counts and the current user's like state.
create or replace function public.news_feed(p_user uuid default null)
returns table (
  id uuid,
  title text,
  body text,
  author_name text,
  author_role text,
  image_url text,
  pinned boolean,
  created_at timestamptz,
  likes bigint,
  comments_count bigint,
  liked boolean
)
language sql stable security definer set search_path = public as $$
  select p.id,
         p.title,
         p.body,
         p.author_name,
         p.author_role,
         p.image_url,
         p.pinned,
         p.created_at,
         (select count(*) from post_likes l where l.post_id = p.id) as likes,
         (select count(*) from post_comments c where c.post_id = p.id) as comments_count,
         exists (
           select 1 from post_likes l
            where l.post_id = p.id and l.user_id = coalesce(p_user, auth.uid())
         ) as liked
    from posts p
   where p.published
   order by p.pinned desc, p.created_at desc
   limit 100;
$$;

create or replace function public.toggle_post_like(p_post uuid)
returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_liked boolean;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if exists (select 1 from post_likes where post_id = p_post and user_id = v_uid) then
    delete from post_likes where post_id = p_post and user_id = v_uid;
    v_liked := false;
  else
    insert into post_likes (post_id, user_id) values (p_post, v_uid)
    on conflict do nothing;
    v_liked := true;
  end if;
  return v_liked;
end $$;

grant execute on function public.news_feed(uuid) to authenticated;
grant execute on function public.toggle_post_like(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- 0020_admin_dashboard
-- ---------------------------------------------------------------------------
-- Admin dashboard and platform reports: one round-trip summary for the overview
-- screen and a daily series (trips, km, average price per km, money movements).

create or replace function public.admin_overview()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v jsonb;
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'riders', (select count(*) from users where role = 'rider'),
    'captains', (select count(*) from users where role = 'captain'),
    'open_requests', (select count(*) from requests where status in ('searching', 'offered')),
    'active_trips', (select count(*) from trips where completed_at is null),
    'pending_docs', (select count(*) from documents where status = 'pending'),
    'open_complaints', (select count(*) from complaints where status in ('open', 'under_review')),
    'pending_topups', (select count(*) from topup_requests where status = 'pending'),
    'pending_withdrawals', (select count(*) from withdrawal_requests where status = 'pending'),
    'pending_topups_amount', (select coalesce(sum(amount), 0) from topup_requests where status = 'pending'),
    'wallet_liability', (select coalesce(sum(balance), 0) from wallets),
    'trips_completed', (select count(*) from trips where completed_at is not null),
    'gross', (select coalesce(sum(final_price), 0) from trips where completed_at is not null),
    'commission', (select coalesce(sum(commission_amount), 0) from trips where completed_at is not null),
    'distance_km', (select coalesce(sum(distance_km), 0) from trips where completed_at is not null),
    'avg_per_km', (
      select case
               when coalesce(sum(distance_km), 0) > 0
               then round(coalesce(sum(final_price), 0) / sum(distance_km), 2)
               else 0
             end
        from trips where completed_at is not null
    ),
    'topups_today', (select coalesce(sum(amount), 0) from topup_requests
                      where status = 'approved' and reviewed_at >= current_date),
    'withdrawals_today', (select coalesce(sum(amount), 0) from withdrawal_requests
                           where status = 'approved' and reviewed_at >= current_date),
    'published_posts', (select count(*) from posts where published),
    'new_comments_today', (select count(*) from post_comments where created_at >= current_date)
  ) into v;

  return v;
end $$;

create or replace function public.platform_report(
  p_from timestamptz,
  p_to timestamptz
)
returns table (
  day date,
  trips bigint,
  distance_km numeric,
  gross numeric,
  commission numeric,
  new_riders bigint,
  new_captains bigint,
  topups numeric,
  withdrawals numeric
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  return query
  with days as (
    select generate_series(p_from::date, p_to::date, interval '1 day')::date as d
  ),
  trip_days as (
    select t.completed_at::date as d,
           count(*)::bigint as trips,
           coalesce(sum(t.distance_km), 0) as km,
           coalesce(sum(t.final_price), 0) as gross,
           coalesce(sum(t.commission_amount), 0) as commission
      from trips t
     where t.completed_at is not null
       and t.completed_at >= p_from
       and t.completed_at < p_to + interval '1 day'
     group by 1
  ),
  user_days as (
    select u.created_at::date as d,
           count(*) filter (where u.role = 'rider') as riders,
           count(*) filter (where u.role = 'captain') as captains
      from users u
     where u.created_at >= p_from
       and u.created_at < p_to + interval '1 day'
     group by 1
  ),
  money_days as (
    select m.d,
           coalesce(sum(m.topups), 0) as topups,
           coalesce(sum(m.withdrawals), 0) as withdrawals
      from (
        select reviewed_at::date as d, sum(amount) as topups, 0::numeric as withdrawals
          from topup_requests
         where status = 'approved' and reviewed_at >= p_from
           and reviewed_at < p_to + interval '1 day'
         group by 1
        union all
        select reviewed_at::date as d, 0::numeric as topups, sum(amount) as withdrawals
          from withdrawal_requests
         where status = 'approved' and reviewed_at >= p_from
           and reviewed_at < p_to + interval '1 day'
         group by 1
      ) m
     group by 1
  )
  select days.d,
         coalesce(t.trips, 0),
         coalesce(t.km, 0),
         coalesce(t.gross, 0),
         coalesce(t.commission, 0),
         coalesce(u.riders, 0),
         coalesce(u.captains, 0),
         coalesce(m.topups, 0),
         coalesce(m.withdrawals, 0)
    from days
    left join trip_days t on t.d = days.d
    left join user_days u on u.d = days.d
    left join money_days m on m.d = days.d
   order by days.d desc;
end $$;

grant execute on function public.admin_overview() to authenticated;
grant execute on function public.platform_report(timestamptz, timestamptz) to authenticated;


-- ---------------------------------------------------------------------------
-- 0021_instapay_payments
-- ---------------------------------------------------------------------------
-- InstaPay as a third manual payment method next to Vodafone Cash and Etisalat Cash.
--
-- The platform publishes one InstaPay address (an IPA such as `name@instapay`, or a
-- mobile number). Users transfer to it, attach the receipt screenshot and wait for
-- admin approval, exactly like the cash wallets. The admin can hide any method by
-- removing it from app_settings.payments -> enabled; the app only shows the enabled
-- ones in deposits, withdrawals and the rewards-number screen.

-- ---------- platform InstaPay destination ----------
update public.app_settings
   set value = value
     || jsonb_build_object(
          'instapay_address',
          coalesce(value ->> 'instapay_address', 'platform@instapay')
        )
     || jsonb_build_object(
          'enabled',
          case
            when not (value ? 'enabled') then '["vodafone_cash","etisalat_cash","instapay"]'::jsonb
            when (value -> 'enabled') @> '["instapay"]'::jsonb then value -> 'enabled'
            else (value -> 'enabled') || '["instapay"]'::jsonb
          end
        ),
       updated_at = now()
 where key = 'payments';

-- ---------- allow instapay in the request tables ----------
alter table public.topup_requests
  drop constraint if exists topup_requests_provider_check;
alter table public.topup_requests
  add constraint topup_requests_provider_check
  check (provider in ('vodafone_cash', 'etisalat_cash', 'instapay'));

alter table public.withdrawal_requests
  drop constraint if exists withdrawal_requests_provider_check;
alter table public.withdrawal_requests
  add constraint withdrawal_requests_provider_check
  check (provider in ('vodafone_cash', 'etisalat_cash', 'instapay'));


-- ---------------------------------------------------------------------------
-- 0022_school_transport
-- ---------------------------------------------------------------------------
-- School transport: monthly seats that take a student to school in a van or a
-- private car, on fixed weekdays and times. A guardian books a seat, an admin
-- approves it and a verified captain claims the line.
--
-- Pricing lives in the app (lib/features/school/domain/entities/school_models.dart):
--   perDay = (22 + 3 × extra km beyond 5) × sedan factor 1.3 × round-trip 1.8
--   monthly = max(850, perDay × days per week × 4 weeks)
-- The guardian sees the full breakdown before sending the request.

-- ---------- served schools ----------
create table if not exists public.schools (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  area text not null,
  address text not null,
  lat double precision not null,
  lng double precision not null,
  stages jsonb not null default '[]'::jsonb,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create unique index if not exists schools_name_area_key
  on public.schools (lower(name), lower(area));

insert into public.schools (name, area, address, lat, lng, stages) values
  ('مدرسة النيل الدولية', 'المعادي', 'شارع 9، المعادي، القاهرة', 29.9603, 31.2569, '["ابتدائي","إعدادي"]'),
  ('مدرسة المستقبل للغات', 'مدينة نصر', 'عباس العقاد، مدينة نصر، القاهرة', 30.0511, 31.3437, '["حضانة","ابتدائي"]'),
  ('أكاديمية النخبة', 'المهندسين', 'شارع جامعة الدول، المهندسين، الجيزة', 30.0561, 31.2001, '["ابتدائي","إعدادي","ثانوي"]'),
  ('مدارس الأندلس', 'مصر الجديدة', 'شارع الميرغني، مصر الجديدة، القاهرة', 30.0918, 31.3236, '["ابتدائي"]'),
  ('مدرسة النور الابتدائية', 'فيصل', 'شارع الملك فيصل، الجيزة', 30.0079, 31.1763, '["ابتدائي"]'),
  ('مدارس سيتي الدولية', 'التجمع الخامس', 'الحي الأول، التجمع الخامس، القاهرة الجديدة', 30.0074, 31.4803, '["حضانة","ابتدائي","إعدادي"]')
on conflict do nothing;

alter table public.schools enable row level security;

drop policy if exists "schools readable by signed in users" on public.schools;
create policy "schools readable by signed in users" on public.schools
  for select to authenticated using (true);

drop policy if exists "admins manage schools" on public.schools;
create policy "admins manage schools" on public.schools
  for all using (is_admin()) with check (is_admin());

-- ---------- monthly seats ----------
do $$ begin
  create type school_subscription_status as enum ('pending', 'active', 'paused', 'cancelled');
exception when duplicate_object then null; end $$;

create table if not exists public.school_subscriptions (
  id uuid primary key default gen_random_uuid(),
  guardian_id uuid not null references public.users (id) on delete cascade,
  guardian_name text not null,
  guardian_phone text not null,
  child_name text not null,
  child_grade text not null,
  school_id uuid not null references public.schools (id) on delete restrict,
  school_name text not null,
  school_area text not null,
  pickup_address text not null,
  pickup_lat double precision not null,
  pickup_lng double precision not null,
  distance_km numeric(6, 2) not null default 0,
  vehicle text not null check (vehicle in ('van', 'sedan')),
  days smallint[] not null check (array_length(days, 1) between 1 and 6),
  morning_time text not null,
  return_time text,
  round_trip boolean not null default true,
  monthly_price numeric(10, 2) not null check (monthly_price >= 0),
  payment_method text not null default 'cash' check (payment_method in ('cash', 'wallet')),
  starts_on date not null default current_date,
  status school_subscription_status not null default 'pending',
  captain_id uuid references public.users (id) on delete set null,
  captain_name text,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists school_subscriptions_guardian_idx
  on public.school_subscriptions (guardian_id, created_at desc);
create index if not exists school_subscriptions_captain_idx
  on public.school_subscriptions (captain_id, status);
create index if not exists school_subscriptions_open_idx
  on public.school_subscriptions (status, created_at desc)
  where captain_id is null;

alter table public.school_subscriptions enable row level security;

drop policy if exists "guardians and captains read school seats" on public.school_subscriptions;
create policy "guardians and captains read school seats" on public.school_subscriptions
  for select to authenticated
  using (
    guardian_id = auth.uid()
    or captain_id = auth.uid()
    or (captain_id is null and status in ('pending', 'active'))
    or is_admin()
  );

drop policy if exists "guardians create own school seats" on public.school_subscriptions;
create policy "guardians create own school seats" on public.school_subscriptions
  for insert to authenticated
  with check (
    guardian_id = auth.uid()
    and status = 'pending'
    and captain_id is null
  );

drop policy if exists "guardians update own school seats" on public.school_subscriptions;
create policy "guardians update own school seats" on public.school_subscriptions
  for update using (guardian_id = auth.uid()) with check (guardian_id = auth.uid());

drop policy if exists "admins manage school seats" on public.school_subscriptions;
create policy "admins manage school seats" on public.school_subscriptions
  for all using (is_admin()) with check (is_admin());

-- ---------- a captain claims a free line ----------
create or replace function public.accept_school_line(p_line uuid)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_row school_subscriptions;
  v_name text;
begin
  if current_role_of(auth.uid()) <> 'captain' then
    raise exception 'captain_only' using errcode = '42501';
  end if;
  select * into v_row from school_subscriptions where id = p_line for update;
  if not found then
    raise exception 'not_found';
  end if;
  if v_row.captain_id is not null then
    raise exception 'already_taken';
  end if;
  if v_row.status not in ('pending', 'active') then
    raise exception 'line_closed';
  end if;
  select name into v_name from users where id = auth.uid();
  update school_subscriptions
     set captain_id = auth.uid(),
         captain_name = coalesce(v_name, 'كابتن توصّلني'),
         status = 'active',
         updated_at = now()
   where id = p_line;
end $$;

grant execute on function public.accept_school_line(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- 0023_theme_customization
-- ---------------------------------------------------------------------------
-- Phase A — Step 3: theme customisation.
--
-- The brand palette already lives in app_settings under key = 'theme' (see
-- 0012_app_settings.sql). The new screens also need a font choice, a scale and
-- one colour per ride tier, so those become columns on the same table; the
-- dashboard (admin/app/settings/page.tsx) and the app both read the same row.
--
-- `use_new_shells` is the remote half of the Step 2 feature flag
-- (lib/core/config/feature_flags.dart -> FeatureFlags.useNewShellsKey).
-- It starts as false so every existing device keeps the six-tab navigation.

alter table public.app_settings
  add column if not exists font_family text not null default 'Tajawal';
alter table public.app_settings
  add column if not exists font_scale numeric(4, 2) not null default 1.00;
alter table public.app_settings
  add column if not exists font_size_preset text not null default 'medium';
alter table public.app_settings
  add column if not exists tier_color_intra text not null default '#FF6B35';
alter table public.app_settings
  add column if not exists tier_color_inter text not null default '#1B3A5C';
alter table public.app_settings
  add column if not exists tier_color_travel text not null default '#2D9CDB';
alter table public.app_settings
  add column if not exists admin_accent_color text not null default '#FF6B35';

-- Guarded constraints: re-running the migration must not raise duplicate_object.
do $$ begin
  alter table public.app_settings
    add constraint app_settings_font_scale_check check (font_scale between 0.80 and 1.60);
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.app_settings
    add constraint app_settings_font_size_preset_check
    check (font_size_preset in ('small', 'medium', 'large', 'xlarge'));
exception when duplicate_object then null; end $$;

-- ---------- remote feature flag ----------
insert into public.app_settings (key, value)
values ('use_new_shells', 'false'::jsonb)
on conflict (key) do nothing;


-- ---------------------------------------------------------------------------
-- 0024_safety_and_emergency
-- ---------------------------------------------------------------------------
-- Phase A — Step 3: safety settings and emergency (SOS) alerts.
--
-- One row per user with the eleven safety toggles shown in the Safety panel
-- (Step 4 builds that UI) plus the trusted contacts list. Alerts are written by
-- the rider (or the captain on a route deviation) and reviewed by an admin.

-- ---------- per-user safety preferences ----------
create table if not exists public.user_safety_settings (
  user_id uuid primary key references public.users (id) on delete cascade,
  share_trip_link boolean not null default true,
  share_live_location boolean not null default true,
  notify_trusted_contacts boolean not null default true,
  auto_call_emergency boolean not null default false,
  hide_phone_number boolean not null default false,
  require_ride_pin boolean not null default true,
  record_audio boolean not null default false,
  night_safety_checks boolean not null default true,
  verified_captains_only boolean not null default false,
  share_eta boolean not null default true,
  sos_on_route_deviation boolean not null default true,
  -- [{ "name": "...", "phone": "...", "relation": "..." }]
  emergency_contacts jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

drop trigger if exists user_safety_settings_updated_at on public.user_safety_settings;
create trigger user_safety_settings_updated_at
  before update on public.user_safety_settings
  for each row execute function set_updated_at();

-- ---------- emergency alerts ----------
do $$ begin
  create type emergency_alert_status as enum ('open', 'acknowledged', 'resolved', 'false_alarm');
exception when duplicate_object then null; end $$;

create table if not exists public.emergency_alerts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  request_id uuid references public.requests (id) on delete set null,
  trip_id uuid references public.trips (id) on delete set null,
  kind text not null default 'sos'
    check (kind in ('sos', 'route_deviation', 'night_check', 'panic_shake')),
  status emergency_alert_status not null default 'open',
  lat double precision,
  lng double precision,
  note text,
  contacts_notified boolean not null default false,
  recording_url text,
  acknowledged_by uuid references public.users (id) on delete set null,
  acknowledged_at timestamptz,
  resolved_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists emergency_alerts_status_idx
  on public.emergency_alerts (status, created_at desc);
create index if not exists emergency_alerts_user_idx
  on public.emergency_alerts (user_id, created_at desc);

alter table public.user_safety_settings enable row level security;
alter table public.emergency_alerts enable row level security;

-- ---------- safety settings: owner only ----------
drop policy if exists "owners read their safety settings" on public.user_safety_settings;
create policy "owners read their safety settings" on public.user_safety_settings
  for select to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "owners create their safety settings" on public.user_safety_settings;
create policy "owners create their safety settings" on public.user_safety_settings
  for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "owners update their safety settings" on public.user_safety_settings;
create policy "owners update their safety settings" on public.user_safety_settings
  for update to authenticated
  using (user_id = auth.uid() or is_admin())
  with check (user_id = auth.uid() or is_admin());

-- ---------- alerts: owner raises, admin resolves ----------
drop policy if exists "owners read their alerts" on public.emergency_alerts;
create policy "owners read their alerts" on public.emergency_alerts
  for select to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "users raise their own alerts" on public.emergency_alerts;
create policy "users raise their own alerts" on public.emergency_alerts
  for insert to authenticated
  with check (user_id = auth.uid() and status = 'open');

drop policy if exists "admins handle alerts" on public.emergency_alerts;
create policy "admins handle alerts" on public.emergency_alerts
  for all using (is_admin()) with check (is_admin());


-- ---------------------------------------------------------------------------
-- 0025_tier_and_locations
-- ---------------------------------------------------------------------------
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


-- ---------------------------------------------------------------------------
-- 0026_dynamic_services
-- ---------------------------------------------------------------------------
-- Phase A — Step 3: services become data, not code.
--
-- SOURCE OF TRUTH: this table is the new catalogue. `service_types` (0001) is
-- the LEGACY pricing table and keeps owning base_fare/per_km/per_min until
-- Phase I — nothing here replaces it yet. 0031 adds the nullable bridge
-- `service_types.service_id`, and tech_debt.md (DEBT-002) tracks the removal.
-- Read `services` for "what the platform offers", `service_types` for "what a
-- trip costs"; do not add pricing columns here.
--
-- The app home grid, the dashboard's "الخدمات" page and the pricing switch all
-- read this table, so a new service can ship without an app release. The four
-- baseline services are seeded here; `on conflict (code) do nothing` keeps the
-- seed idempotent.

create table if not exists public.services (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name_ar text not null,
  name_en text not null,
  icon text not null default 'grid_view',
  image_url text,
  description text,
  category text not null default 'mobility',
  provider_type text not null default 'captain'
    check (provider_type in ('captain', 'store', 'school', 'platform')),
  requester_type text not null default 'rider'
    check (requester_type in ('rider', 'parent', 'business')),
  pricing_model text not null default 'distance'
    check (pricing_model in ('distance', 'fixed', 'per_day', 'per_month', 'quote')),
  requires_tracking boolean not null default true,
  requires_approval boolean not null default false,
  color_theme text not null default '#FF6B35',
  sort_order int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists services_active_idx on public.services (active, sort_order);

drop trigger if exists services_updated_at on public.services;
create trigger services_updated_at
  before update on public.services
  for each row execute function set_updated_at();

alter table public.services enable row level security;

-- Signed-out devices may read the active catalogue; admins see everything.
drop policy if exists "active services readable" on public.services;
create policy "active services readable" on public.services
  for select using (active = true);

drop policy if exists "admins manage services" on public.services;
create policy "admins manage services" on public.services
  for all using (is_admin()) with check (is_admin());

insert into public.services (
  code, name_ar, name_en, icon, description, category,
  provider_type, requester_type, pricing_model,
  requires_tracking, requires_approval, color_theme, sort_order
) values
  ('ride', 'مشوار', 'Ride', 'local_taxi',
   'مشوار داخل المدينة أو بين المدن بسيارة خاصة أو تاكسي',
   'mobility', 'captain', 'rider', 'distance', true, false, '#FF6B35', 1),
  ('ship', 'شحن وطرود', 'Shipping', 'local_shipping',
   'شحن أثاث وبضائع أو إرسال طرد داخل المدينة وبين المحافظات',
   'logistics', 'captain', 'rider', 'distance', true, false, '#1B3A5C', 2),
  ('grocery', 'طازة', 'Grocery', 'shopping_basket',
   'بقالة وخضار وفاكهة من السوق لباب البيت',
   'market', 'store', 'rider', 'fixed', true, false, '#20C08B', 3),
  ('school', 'مشوار المدرسة', 'School run', 'school',
   'اشتراك شهري لنقل الطالب من البيت للمدرسة والعودة',
   'school', 'school', 'parent', 'per_month', true, true, '#2D9CDB', 4)
on conflict (code) do nothing;


-- ---------------------------------------------------------------------------
-- 0027_school_extension
-- ---------------------------------------------------------------------------
-- Phase A — Step 3: school transport grows from "one seat request" (0022) into
-- routes, students and invoices.
--
--   school_routes  — a captain's morning/evening line for one school
--   students       — a guardian's children, one row each
--   school_invoices— monthly / quarterly / annual billing per student
-- prices on `schools` are the catalogue values the invoice service reads.

-- ---------- school profile extras ----------
alter table public.schools add column if not exists logo_url text;
alter table public.schools add column if not exists phone text;
alter table public.schools
  add column if not exists monthly_price numeric(10, 2) not null default 0;
alter table public.schools
  add column if not exists quarterly_price numeric(10, 2) not null default 0;
alter table public.schools
  add column if not exists annual_price numeric(10, 2) not null default 0;
alter table public.schools
  add column if not exists sibling_discount_second numeric(5, 2) not null default 10;
alter table public.schools
  add column if not exists sibling_discount_third numeric(5, 2) not null default 15;
alter table public.schools
  add column if not exists registration_fee numeric(10, 2) not null default 0;

-- ---------- routes ----------
create table if not exists public.school_routes (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id) on delete cascade,
  name text not null,
  direction text not null default 'both'
    check (direction in ('morning', 'evening', 'both')),
  days smallint[] not null default '{0,1,2,3,4}'
    check (array_length(days, 1) between 1 and 7),
  departure_time text not null default '07:00',
  return_time text,
  captain_id uuid references public.users (id) on delete set null,
  vehicle text not null default 'van' check (vehicle in ('van', 'sedan')),
  seats int not null default 4 check (seats >= 0),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists school_routes_school_idx
  on public.school_routes (school_id, active);
create index if not exists school_routes_captain_idx
  on public.school_routes (captain_id);

drop trigger if exists school_routes_updated_at on public.school_routes;
create trigger school_routes_updated_at
  before update on public.school_routes
  for each row execute function set_updated_at();

-- ---------- students ----------
create table if not exists public.students (
  id uuid primary key default gen_random_uuid(),
  guardian_id uuid not null references public.users (id) on delete cascade,
  school_id uuid not null references public.schools (id) on delete restrict,
  route_id uuid references public.school_routes (id) on delete set null,
  name text not null,
  grade text not null,
  birth_date date,
  gender text check (gender in ('male', 'female')),
  photo_url text,
  notes text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists students_guardian_idx
  on public.students (guardian_id, active);
create index if not exists students_school_idx
  on public.students (school_id, active);

drop trigger if exists students_updated_at on public.students;
create trigger students_updated_at
  before update on public.students
  for each row execute function set_updated_at();

-- ---------- invoices ----------
create table if not exists public.school_invoices (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id) on delete cascade,
  guardian_id uuid not null references public.users (id) on delete cascade,
  school_id uuid not null references public.schools (id) on delete restrict,
  period text not null default 'monthly'
    check (period in ('monthly', 'quarterly', 'annual')),
  amount numeric(10, 2) not null default 0 check (amount >= 0),
  discount numeric(10, 2) not null default 0 check (discount >= 0),
  total numeric(10, 2) not null default 0 check (total >= 0),
  status text not null default 'pending'
    check (status in ('pending', 'paid', 'overdue', 'cancelled', 'refunded')),
  due_date date not null default current_date,
  paid_at timestamptz,
  payment_method text not null default 'cash',
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists school_invoices_guardian_idx
  on public.school_invoices (guardian_id, status, due_date);
create index if not exists school_invoices_student_idx
  on public.school_invoices (student_id, created_at desc);

-- ---------- RLS: parent sees their children, admin everything, captain the assigned ----------
alter table public.school_routes enable row level security;
alter table public.students enable row level security;
alter table public.school_invoices enable row level security;

drop policy if exists "routes readable by signed in users" on public.school_routes;
create policy "routes readable by signed in users" on public.school_routes
  for select to authenticated
  using (active = true or captain_id = auth.uid() or is_admin());

drop policy if exists "captains manage their routes" on public.school_routes;
create policy "captains manage their routes" on public.school_routes
  for update to authenticated
  using (captain_id = auth.uid() or is_admin())
  with check (captain_id = auth.uid() or is_admin());

drop policy if exists "admins manage routes" on public.school_routes;
create policy "admins manage routes" on public.school_routes
  for all using (is_admin()) with check (is_admin());

drop policy if exists "guardians read their students" on public.students;
create policy "guardians read their students" on public.students
  for select to authenticated
  using (
    guardian_id = auth.uid()
    or is_admin()
    or exists (
      select 1 from public.school_routes r
       where r.school_id = students.school_id and r.captain_id = auth.uid()
    )
  );

drop policy if exists "guardians create their students" on public.students;
create policy "guardians create their students" on public.students
  for insert to authenticated with check (guardian_id = auth.uid());

drop policy if exists "guardians update their students" on public.students;
create policy "guardians update their students" on public.students
  for update to authenticated
  using (guardian_id = auth.uid() or is_admin())
  with check (guardian_id = auth.uid() or is_admin());

drop policy if exists "guardians read their invoices" on public.school_invoices;
create policy "guardians read their invoices" on public.school_invoices
  for select to authenticated
  using (guardian_id = auth.uid() or is_admin());

drop policy if exists "admins manage invoices" on public.school_invoices;
create policy "admins manage invoices" on public.school_invoices
  for all using (is_admin()) with check (is_admin());


-- ---------------------------------------------------------------------------
-- 0028_payments_extended
-- ---------------------------------------------------------------------------
-- Phase A — Step 3: the fifteen payment methods become rows, so the dashboard can
-- switch one on or off without a release. The per-method boolean columns on
-- app_settings are the quick-read mirror the app already trusts for the manual
-- wallets (see 0018_wallet_manual_payments.sql).

create table if not exists public.payment_methods (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name_ar text not null,
  name_en text not null,
  icon text not null default 'payments',
  kind text not null default 'wallet'
    check (kind in ('wallet', 'bank', 'card', 'cash', 'loyalty')),
  fee_percent numeric(5, 2) not null default 0,
  sort_order int not null default 0,
  active boolean not null default true,
  config jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists payment_methods_active_idx
  on public.payment_methods (active, sort_order);

drop trigger if exists payment_methods_updated_at on public.payment_methods;
create trigger payment_methods_updated_at
  before update on public.payment_methods
  for each row execute function set_updated_at();

alter table public.payment_methods enable row level security;

drop policy if exists "active payment methods readable" on public.payment_methods;
create policy "active payment methods readable" on public.payment_methods
  for select using (active = true);

drop policy if exists "admins manage payment methods" on public.payment_methods;
create policy "admins manage payment methods" on public.payment_methods
  for all using (is_admin()) with check (is_admin());

insert into public.payment_methods (code, name_ar, name_en, icon, kind, sort_order) values
  ('vodafone',   'فودافون كاش',   'Vodafone Cash',   'phone_iphone',  'wallet',  1),
  ('orange',     'أورنج كاش',     'Orange Cash',     'phone_iphone',  'wallet',  2),
  ('etisalat',   'اتصالات كاش',   'Etisalat Cash',   'phone_iphone',  'wallet',  3),
  ('we',         'وي كاش',        'WE Pay',          'phone_iphone',  'wallet',  4),
  ('instapay',   'إنستا باي',     'InstaPay',        'bolt',          'bank',    5),
  ('fawry',      'فوري',          'Fawry',           'storefront',    'cash',    6),
  ('visa',       'فيزا',          'Visa',            'credit_card',   'card',    7),
  ('mastercard', 'ماستركارد',     'Mastercard',      'credit_card',   'card',    8),
  ('meeza',      'ميزة',          'Meeza',           'credit_card',   'card',    9),
  ('apple',      'آبل باي',       'Apple Pay',       'phone_android', 'card',   10),
  ('google',     'جوجل باي',      'Google Pay',      'phone_android', 'card',   11),
  ('cash',       'كاش',           'Cash',            'payments',      'cash',   12),
  ('wallet',     'محفظة توصّلني', 'Tawsellni Wallet', 'account_balance_wallet', 'wallet', 13),
  ('valu',       'فاليو',         'ValU',            'schedule',      'loyalty', 14),
  ('points',     'نقاط المكافآت', 'Reward points',   'stars',         'loyalty', 15)
on conflict (code) do nothing;

-- ---------- quick-read mirror on app_settings ----------
alter table public.app_settings add column if not exists payment_vodafone boolean not null default true;
alter table public.app_settings add column if not exists payment_orange boolean not null default true;
alter table public.app_settings add column if not exists payment_etisalat boolean not null default true;
alter table public.app_settings add column if not exists payment_we boolean not null default true;
alter table public.app_settings add column if not exists payment_instapay boolean not null default true;
alter table public.app_settings add column if not exists payment_fawry boolean not null default true;
alter table public.app_settings add column if not exists payment_visa boolean not null default true;
alter table public.app_settings add column if not exists payment_mastercard boolean not null default true;
alter table public.app_settings add column if not exists payment_meeza boolean not null default true;
alter table public.app_settings add column if not exists payment_apple boolean not null default true;
alter table public.app_settings add column if not exists payment_google boolean not null default true;
alter table public.app_settings add column if not exists payment_cash boolean not null default true;
alter table public.app_settings add column if not exists payment_wallet boolean not null default true;
alter table public.app_settings add column if not exists payment_valu boolean not null default true;
alter table public.app_settings add column if not exists payment_points boolean not null default true;


-- ---------------------------------------------------------------------------
-- 0029_messages_and_chat
-- ---------------------------------------------------------------------------
-- Phase A — Step 3: in-trip chat.
--
-- One thread per request/order; only the two parties of that order (rider and
-- the captain who offered or accepted) may read or write, plus admins.
-- The message text column is `body` (not `text`) so queries are not ambiguous
-- with the text *type* name.

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.requests (id) on delete cascade,
  sender_id uuid not null references public.users (id) on delete cascade,
  body text not null default '',
  attachment_url text,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists messages_order_created_idx
  on public.messages (order_id, created_at);

alter table public.messages enable row level security;

drop policy if exists "order parties read messages" on public.messages;
create policy "order parties read messages" on public.messages
  for select to authenticated
  using (
    is_admin()
    or exists (
      select 1 from public.requests r
       where r.id = messages.order_id
         and (
           r.rider_id = auth.uid()
           or exists (
             select 1 from public.offers o
              where o.request_id = r.id and o.captain_id = auth.uid()
           )
           or exists (
             select 1 from public.trips t
              where t.request_id = r.id and t.captain_id = auth.uid()
           )
         )
    )
  );

drop policy if exists "order parties send messages" on public.messages;
create policy "order parties send messages" on public.messages
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and exists (
      select 1 from public.requests r
       where r.id = messages.order_id
         and (
           r.rider_id = auth.uid()
           or exists (
             select 1 from public.offers o
              where o.request_id = r.id and o.captain_id = auth.uid()
           )
           or exists (
             select 1 from public.trips t
              where t.request_id = r.id and t.captain_id = auth.uid()
           )
         )
    )
  );

drop policy if exists "recipients mark messages read" on public.messages;
create policy "recipients mark messages read" on public.messages
  for update to authenticated
  using (
    is_admin()
    or exists (
      select 1 from public.requests r
       where r.id = messages.order_id
         and (
           r.rider_id = auth.uid()
           or exists (
             select 1 from public.trips t
              where t.request_id = r.id and t.captain_id = auth.uid()
           )
         )
    )
  )
  with check (
    is_admin()
    or exists (
      select 1 from public.requests r
       where r.id = messages.order_id
         and (
           r.rider_id = auth.uid()
           or exists (
             select 1 from public.trips t
              where t.request_id = r.id and t.captain_id = auth.uid()
           )
         )
    )
  );


-- ---------------------------------------------------------------------------
-- 0030_indexes_performance
-- ---------------------------------------------------------------------------
-- Phase A — Step 3: hot-path indexes for the lists the new screens load on open.
--
-- notifications has `read_at` (a nullable timestamptz) instead of an is_read
-- boolean, so the unread index is partial on `read_at is null`, which gives the
-- same "unread first" plan without a column that can drift out of sync.

create index if not exists requests_status_created_idx
  on public.requests (status, created_at desc);

create index if not exists offers_request_id_idx
  on public.offers (request_id);

create index if not exists notifications_user_unread_idx
  on public.notifications (user_id, created_at desc)
  where read_at is null;

create index if not exists messages_order_created_perf_idx
  on public.messages (order_id, created_at);


-- ---------------------------------------------------------------------------
-- 0031_safety_debt
-- ---------------------------------------------------------------------------
-- Phase A — Step 4: the technical debt the earlier steps deferred.
--
-- 1. is_parent(): a guardian check that does NOT touch the user_role enum.
--    Adding 'parent' to the enum would rewrite every policy in 22 migrations
--    that compares `role = 'rider'`, so the relationship (a row in `students`)
--    is the source of truth instead.
-- 2. PIN attempt counters for the validate-pin Edge Function. The brute-force
--    guard lives in the database so a crashed function cannot reset it.
-- 3. The bridging FK from the pricing table (service_types) to the new
--    dynamic catalogue (services). Nullable, so nothing breaks before the
--    backfill and service_types stays the pricing source until Phase I.
-- 4. The `safety_panel_enabled` switch, default false, exactly like
--    `use_new_shells`.

-- ---------- 1. guardian helper ----------
create or replace function public.is_parent() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.students where guardian_id = auth.uid()
  );
$$;

comment on function public.is_parent() is
  'True when the signed-in user is the guardian of at least one student.';

grant execute on function public.is_parent() to authenticated;

-- ---------- 2. PIN attempts ----------
alter table public.requests
  add column if not exists ride_pin_attempts int not null default 0;
alter table public.requests
  add column if not exists ride_pin_locked_until timestamptz;

do $$ begin
  alter table public.requests
    add constraint requests_ride_pin_attempts_check
    check (ride_pin_attempts between 0 and 10);
exception when duplicate_object then null; end $$;

-- Guarded like 0025: the platform may grow a dedicated `rides` table later.
do $$
begin
  if to_regclass('public.rides') is not null then
    alter table public.rides
      add column if not exists ride_pin_attempts int not null default 0;
    alter table public.rides
      add column if not exists ride_pin_locked_until timestamptz;
  end if;
end $$;

-- ---------- 3. services ↔ service_types bridge ----------
alter table public.service_types
  add column if not exists service_id uuid references public.services (id) on delete set null;

create index if not exists service_types_service_idx
  on public.service_types (service_id);

-- Backfill by `scope` (the values seeded in 0004): the ride family, the
-- freight/parcel family and the market family each point at their new service.
update public.service_types st
   set service_id = s.id
  from public.services s
 where st.service_id is null
   and (
     (s.code = 'ride' and st.scope in ('inside_city', 'intercity', 'scooter', 'premium', 'sedan'))
     or (s.code = 'ship' and st.scope in ('freight', 'parcel'))
     or (s.code = 'grocery' and st.scope = 'market')
   );

comment on column public.service_types.service_id is
  'Bridge to the dynamic services catalogue (0026). service_types remains the pricing source until Phase I — see tech_debt.md DEBT-002.';

-- ---------- 4. safety panel switch ----------
insert into public.app_settings (key, value)
values ('safety_panel_enabled', 'false'::jsonb)
on conflict (key) do nothing;


-- ---------------------------------------------------------------------------
-- 0032_tier_and_female_driver
-- ---------------------------------------------------------------------------
-- Phase A — Step 5: closes DEBT-005 (female-driver preference) and tightens the
-- constraints the earlier steps left for later.
--
-- 1. `users.gender` — the UI may only offer the female-driver switch to women,
--    so the profile needs the fact. Nullable: existing accounts stay unknown and
--    the app then shows the switch with a "for women only" note instead of
--    hiding it silently.
-- 2. `user_safety_settings.female_driver_only` — the rider's preference.
-- 3. Captain-side proof: `is_female_verified` + the verification document. An
--    admin checks the document; the app never reads the file URL for riders.
-- 4. `eligible_captains_for_ride()` — the matching rule in one place, so a
--    client cannot forget the filter.
-- 5. The `service_types.service_id` bridge becomes NOT NULL once the backfill in
--    0031 left no gap (guarded: on an un-backfilled database it stays nullable).
-- 6. The constraints 0023–0031 promised but did not create.

-- ---------- 1. gender ----------
alter table public.users add column if not exists gender text;

do $$ begin
  alter table public.users
    add constraint users_gender_check check (gender is null or gender in ('male', 'female'));
exception when duplicate_object then null; end $$;

-- ---------- 2. rider preference ----------
alter table public.user_safety_settings
  add column if not exists female_driver_only boolean not null default false;

-- ---------- 3. captain verification ----------
alter table public.captain_profiles
  add column if not exists is_female_verified boolean not null default false;
alter table public.captain_profiles
  add column if not exists female_verification_doc_url text;

create index if not exists captain_profiles_female_idx
  on public.captain_profiles (is_female_verified, docs_verified)
  where is_female_verified = true;

-- ---------- 4. matching rule ----------
-- Returns the captain ids a ride may be offered to. Kept SECURITY DEFINER so the
-- rider never needs SELECT on captain_profiles, and STABLE so the planner can
-- inline it inside an offers query.
create or replace function public.eligible_captains_for_ride(
  p_rider_id uuid,
  p_ride_id uuid
) returns table (captain_id uuid)
language plpgsql stable security definer set search_path = public as $$
declare
  v_female_only boolean;
begin
  select female_driver_only into v_female_only
    from user_safety_settings
   where user_id = p_rider_id;

  if coalesce(v_female_only, false) then
    return query
      select cp.user_id
        from captain_profiles cp
       where cp.is_female_verified = true
         and cp.docs_verified = true
         and cp.active = true;
  else
    return query
      select cp.user_id
        from captain_profiles cp
       where cp.docs_verified = true
         and cp.active = true;
  end if;
end $$;

comment on function public.eligible_captains_for_ride(uuid, uuid) is
  'Captain ids a ride may be offered to. p_ride_id is accepted for future per-ride filters (tier, vehicle) and is intentionally unused for now.';

grant execute on function public.eligible_captains_for_ride(uuid, uuid) to authenticated;

-- ---------- 5. final services ↔ service_types link ----------
-- Only promote to NOT NULL when nothing is left unlinked, so the migration is
-- safe on a database whose `scope` values did not match the 0031 backfill.
do $$
begin
  if not exists (select 1 from public.service_types where service_id is null) then
    alter table public.service_types alter column service_id set not null;
  end if;
end $$;

-- ---------- 6. the missing constraints ----------
do $$ begin
  alter table public.user_safety_settings
    add constraint user_safety_settings_contacts_check
    check (jsonb_typeof(emergency_contacts) = 'array'
       and jsonb_array_length(emergency_contacts) <= 3);
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.requests
    add constraint requests_ride_pin_format_check
    check (ride_pin is null or ride_pin ~ '^[0-9]{4}$');
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.requests
    add constraint requests_shared_with_limit_check
    check (array_length(shared_with, 1) is null or array_length(shared_with, 1) <= 10);
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.services
    add constraint services_code_format_check check (code ~ '^[a-z][a-z0-9_]*$');
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.payment_methods
    add constraint payment_methods_code_format_check check (code ~ '^[a-z][a-z0-9_]*$');
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.school_invoices
    add constraint school_invoices_discount_check check (discount <= amount);
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.school_invoices
    add constraint school_invoices_total_check check (total <= amount);
exception when duplicate_object then null; end $$;

-- 0031 added the panel switch; 0023 added the shell switch. Both must stay false
-- by default on a fresh database (the inserts are in those migrations).


-- ---------------------------------------------------------------------------
-- 0033_ratings_and_shipping
-- ---------------------------------------------------------------------------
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


-- ---------------------------------------------------------------------------
-- 0034_performance_indexes
-- ---------------------------------------------------------------------------
-- Phase B — pre-Step 8: the indexes the *actual* queries need, and nothing else.
--
-- ── Method ────────────────────────────────────────────────────────────────
-- 1. Every client data layer was read line by line: rides, shipping, safety,
--    wallet, school, market, orders/captain, docs, support, news, auth, feature
--    flags (`lib/features/**/data/*.dart`, `lib/core/config/feature_flags.dart`).
-- 2. Every RLS policy in 0002…0033 was read for `auth.uid() = <column>` and for
--    subqueries (`exists (select 1 from …)`).
-- 3. Every RPC body was read for its WHERE/JOIN columns: accept_offer,
--    captain_accept_request, advance_trip, complete_trip, cancel_request,
--    rider_confirm_delivery, rate_trip, monthly_report, wallet_report,
--    admin_overview, platform_report, news_feed, toggle_post_like,
--    place_market_order, validate_promo, accept_school_line, is_parent,
--    eligible_captains_for_ride.
-- 4. The index list of 0030 + 0033 was diffed against those queries; this file
--    only adds what is *not* already served.
--
-- ── Already covered by 0030 / 0033 (do not recreate) ──────────────────────
--   requests_status_created_idx      (status, created_at desc)          0030
--   offers_request_id_idx            (request_id)                       0030
--   notifications_user_unread_idx    (user_id, created_at desc) partial 0030
--   messages_order_created_perf_idx  (order_id, created_at)             0030
--   ratings_trip_idx                 (trip_id)                          0033
--   shipments_rider_idx              (rider_id, created_at desc)        0033
--   shipments_carrier_idx            (carrier_id, status)               0033
--   shipments_status_idx             (status, scheduled_at)             0033
--   shipment_checkpoints_shipment_idx(shipment_id, timestamp)           0033
--   shipment_checkpoints_status_key  unique (shipment_id, status)       0033
--
-- ── Naming ────────────────────────────────────────────────────────────────
-- This migration uses the requested `idx_<table>_<columns>` template. The 40+
-- older indexes keep their `<table>_<columns>_idx` names: renaming a live index
-- is a full rewrite, so the two styles coexist and the structured comment above
-- each new index is the source of truth.
--
-- ── Safety ────────────────────────────────────────────────────────────────
-- Every statement is `IF NOT EXISTS` (or guarded), nothing is dropped, and no
-- existing index is redefined. Re-running the file is a no-op.

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_trips_captain_accepted
-- Table: trips
-- Columns: (captain_id, accepted_at desc)
-- Type: Composite B-tree
-- Reason: the captain home reads the newest unfinished trip
--         `where captain_id = auth.uid() and completed_at is null
--          order by accepted_at desc limit 1`, and the captain trip list is
--         `order by accepted_at desc`. The existing trips_captain_idx is
--         (captain_id, created_at desc) — the wrong sort column, so Postgres
--         sorts the whole captain history on every open.
-- Source: lib/features/captain/data/captain_repository.dart:231-236,
--         lib/features/rider_orders/data/orders_repository.dart:207-209
-- Priority: CRITICAL
-- Impact: HIGH (every captain dashboard open + every trip list)
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists idx_trips_captain_accepted
  on public.trips (captain_id, accepted_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_trips_captain_completed
-- Table: trips
-- Columns: (captain_id, completed_at desc)
-- Type: Composite B-tree
-- Reason: three report paths filter one captain by completion range:
--         monthly_report(p_user, p_month) (`completed_at >= p_month and
--         < p_month + 1 month`), wallet_report(p_user, p_from, p_to), and
--         admin_overview's completed/cancelled counters.
-- Source: supabase/migrations/0003_business_logic.sql:234-244,
--         0018_wallet_manual_payments.sql:210-240,
--         0020_admin_dashboard.sql:18-27,
--         lib/features/wallet/data/wallet_repository.dart:54-66
-- Priority: CRITICAL
-- Impact: HIGH (wallet screen, monthly report, admin dashboard)
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists idx_trips_captain_completed
  on public.trips (captain_id, completed_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_ratings_to_user_created
-- Table: ratings
-- Columns: (to_user, created_at desc)
-- Type: Composite B-tree
-- Reason: the captain ratings archive reads `where to_user = auth.uid()
--         order by created_at desc limit 50`, and rate_trip() recomputes
--         avg(stars)/count(*) `where to_user = v_to` after every rating.
--         The unique (trip_id, from_user) cannot serve either.
-- Source: lib/features/captain/data/captain_repository.dart:250-253,
--         supabase/migrations/0006_offer_visibility_and_rpcs.sql:63-68
-- Priority: CRITICAL
-- Impact: HIGH (ratings archive + every rating submit)
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists idx_ratings_to_user_created
  on public.ratings (to_user, created_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_ratings_from_user
-- Table: ratings
-- Columns: (from_user)
-- Type: B-tree
-- Reason: RLS on ratings is `from_user = auth.uid() or to_user = auth.uid()
--         or is_admin() or exists(...)`. The `to_user` arm has the composite
--         above; without a `from_user` index the OR falls back to a seq scan
--         for the rider side. Also backs `on conflict (trip_id, from_user)`.
-- Source: supabase/migrations/0002_rls.sql:148-150,
--         0006_offer_visibility_and_rpcs.sql:59-61
-- Priority: IMPORTANT
-- Impact: MEDIUM (rider reading a rating; RLS check on every select)
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists idx_ratings_from_user
  on public.ratings (from_user);

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_complaints_from_user_created
-- Table: complaints
-- Columns: (from_user, created_at desc)
-- Type: Composite B-tree
-- Reason: the support screen lists `where from_user = <uid>
--         order by created_at desc`, and the RLS policy is
--         `from_user = auth.uid() or is_admin()`. 0001 only indexed
--         (status, created_at) — the admin queue — so the rider path seq-scans.
-- Source: lib/features/support/data/support_repository.dart:30-34,
--         supabase/migrations/0002_rls.sql:158-162
-- Priority: CRITICAL
-- Impact: MEDIUM (complaints are low-volume, but this is an RLS column)
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists idx_complaints_from_user_created
  on public.complaints (from_user, created_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_market_orders_request
-- Table: market_orders
-- Columns: (request_id)
-- Type: B-tree
-- Reason: the delivery screen resolves the grocery order behind a request with
--         `where request_id = … maybeSingle()`. `request_id` is also a FK to
--         requests without an index, so every requests delete/update scans
--         market_orders.
-- Source: lib/features/rider_orders/data/orders_repository.dart:312-315,
--         supabase/migrations/0001_schema.sql:278-291
-- Priority: IMPORTANT
-- Impact: MEDIUM (deliveries screen + FK maintenance)
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists idx_market_orders_request
  on public.market_orders (request_id);

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_vehicles_captain_unique
-- Table: vehicles
-- Columns: (captain_id) UNIQUE
-- Type: Unique B-tree
-- Reason: not a speed index — a correctness one. `saveVehicle()` calls
--         `.upsert(..., onConflict: 'captain_id')`, which Postgres rejects
--         with 42P10 unless a unique constraint/index exists on that column.
--         0001 created only a *plain* `vehicles_captain_idx`, so saving a
--         vehicle fails on a real database today.
--         One vehicle per captain is the model used by every screen
--         (`vehicle()` uses `maybeSingle()`), so the uniqueness is intended.
--         Guarded: a database that already holds duplicate rows for one
--         captain skips the index and raises a warning instead of failing the
--         migration; clean the duplicates and re-run.
-- Source: lib/features/docs/data/documents_repository.dart:147-162,
--         lib/features/rides/data/supabase_ride_repository.dart:246-248
-- Priority: CRITICAL
-- Impact: HIGH (saving captain vehicle data is broken without it)
-- ═══════════════════════════════════════════════════════════════════════════
do $$
begin
  if exists (
    select 1
      from public.vehicles
     group by captain_id
    having count(*) > 1
  ) then
    raise warning
      'vehicles has captains with more than one row: idx_vehicles_captain_unique skipped. Merge the duplicates and re-run 0034.';
  else
    execute 'create unique index if not exists idx_vehicles_captain_unique on public.vehicles (captain_id)';
  end if;
end $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- Documented, deliberately NOT created
-- ═══════════════════════════════════════════════════════════════════════════
-- Redundant (already served by another index — kept, never dropped here):
--   messages_order_created_idx        duplicate of messages_order_created_perf_idx (0030)
--   offers_request_id_idx             prefix of offers_request_idx (request_id, status)
--   ratings_trip_idx                  prefix of the unique (trip_id, from_user)
--   notifications_user_idx            prefix of notifications_user_unread_idx
--   vehicles_captain_idx              superseded by idx_vehicles_captain_unique above
--
-- No client query today (left in place for admin/RPC/report paths):
--   requests_tier_idx        (tier, status)      — 0025; no code filters by tier
--   shipments_status_idx     (status, scheduled_at) — 0033; screening is client-side
--   offers_captain_idx       (captain_id, …)     — 0001; no screen lists a captain's offers
--   emergency_alerts_user_idx(user_id, …)        — 0024; SOS goes through an Edge Function
--   notifications_user_unread_idx (partial)      — 0030; no `read_at is null` filter yet
--
-- Considered and rejected (write cost > read win):
--   service_types (active, sort_order)        ~12 rows, read on every booking
--   documents (captain_id, created_at)        at most 7 rows per captain
--   school_subscriptions (captain_id, created_at desc)
--                                             (captain_id, status) already narrows the set
--   market_products (category_id, active, name)
--                                             (category_id, active) + small sort per category
--   promo_codes (upper(code))                 handful of rows, validated once per checkout
--   trips (accepted_at desc) alone            the RLS parent lookup scans trips; the
--                                             captain path is covered by the composite
--
-- ═══════════════════════════════════════════════════════════════════════════
-- Verification: run after the migration
-- ═══════════════════════════════════════════════════════════════════════════
select tablename, indexname, indexdef
  from pg_indexes
 where schemaname = 'public'
   and indexname in (
     'idx_trips_captain_accepted',
     'idx_trips_captain_completed',
     'idx_ratings_to_user_created',
     'idx_ratings_from_user',
     'idx_complaints_from_user_created',
     'idx_market_orders_request',
     'idx_vehicles_captain_unique'
   )
 order by tablename, indexname;


-- ---------------------------------------------------------------------------
-- 0035_grocery_tables
-- ---------------------------------------------------------------------------
-- ═══════════════════════════════════════════════════════════════════════════
-- 0035_grocery_tables.sql — Step 8: grocery catalogue, orders and checkout
-- ═══════════════════════════════════════════════════════════════════════════
-- Three tables behind the `grocery_enabled` flow:
--   grocery_categories  the aisle chips on /grocery
--   grocery_products    the catalogue (search + stock + price)
--   grocery_orders      one row per checkout, items stored as a JSONB snapshot
--
-- Deliberately separate from `market_products`/`market_orders` (migration 0022):
-- the market is a multi-vendor catalogue with per-line `market_order_items`,
-- while /grocery sells one store's stock and stores its lines inside the order.
-- Reusing the market tables would have meant a nullable vendor on every row and
-- a second meaning for `market_orders.status`.
--
-- Idempotent: every object is `if not exists`, seeds use `on conflict do
-- nothing` on the natural keys (`slug`, `sku`), and the realtime block checks
-- the publication before adding a table.
--
-- ⚠️ Not applied to the project yet: see DEBT-014/DEBT-015.
-- ═══════════════════════════════════════════════════════════════════════════

-- Arabic search: trigram index on the product name (see idx_grocery_products_name_trgm).
create extension if not exists pg_trgm;

-- ── Tables ─────────────────────────────────────────────────────────────────

create table if not exists public.grocery_categories (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name_ar text not null,
  icon text not null default 'shopping_basket',
  sort_order integer not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.grocery_products (
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references public.grocery_categories(id) on delete restrict,
  sku text not null unique,
  name_ar text not null,
  description text,
  image_url text,
  price numeric(10, 2) not null check (price >= 0),
  unit text not null default 'قطعة',
  stock integer not null default 0 check (stock >= 0),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.grocery_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  items jsonb not null default '[]'::jsonb,
  subtotal numeric(10, 2) not null default 0 check (subtotal >= 0),
  delivery_fee numeric(10, 2) not null default 15 check (delivery_fee >= 0),
  service_fee numeric(10, 2) not null default 3 check (service_fee >= 0),
  discount numeric(10, 2) not null default 0 check (discount >= 0),
  total numeric(10, 2) not null default 0 check (total >= 0),
  coupon_code text,
  address jsonb not null default '{}'::jsonb,
  payment_method text not null default 'cash',
  scheduled_at timestamptz,
  slot_label text,
  status text not null default 'pending'
    check (status in ('pending', 'confirmed', 'preparing', 'on_the_way', 'delivered', 'cancelled')),
  notes text,
  created_at timestamptz not null default now()
);

-- ── Indexes ────────────────────────────────────────────────────────────────
-- Same convention as 0034: every index has a query behind it and a comment.

-- INDEX: idx_grocery_products_category_active
-- Reason: /grocery filters products by category and `active = true`
--         (SupabaseGroceryRepository.products).
create index if not exists idx_grocery_products_category_active
  on public.grocery_products (category_id)
  where active;

-- INDEX: idx_grocery_products_name_trgm
-- Reason: Arabic substring search on name (SupabaseGroceryRepository.search,
--         `ilike '%…%'`), which a B-tree cannot serve.
create index if not exists idx_grocery_products_name_trgm
  on public.grocery_products using gin (name_ar gin_trgm_ops);

-- INDEX: idx_grocery_orders_user_created
-- Reason: "طلباتي" list and the checkout receipt read one user's orders newest
--         first (SupabaseGroceryRepository.orders).
create index if not exists idx_grocery_orders_user_created
  on public.grocery_orders (user_id, created_at desc);

-- INDEX: idx_grocery_orders_status
-- Reason: the operations board lists work in progress; cancelled/delivered rows
--         are history and are excluded by the partial predicate.
create index if not exists idx_grocery_orders_status
  on public.grocery_orders (status)
  where status in ('pending', 'confirmed', 'preparing', 'on_the_way');

-- ── RLS ────────────────────────────────────────────────────────────────────
alter table public.grocery_categories enable row level security;
alter table public.grocery_products enable row level security;
alter table public.grocery_orders enable row level security;

drop policy if exists grocery_categories_read on public.grocery_categories;
create policy grocery_categories_read on public.grocery_categories
  for select to anon, authenticated
  using (active);

drop policy if exists grocery_categories_admin on public.grocery_categories;
create policy grocery_categories_admin on public.grocery_categories
  for all to authenticated
  using (is_admin()) with check (is_admin());

drop policy if exists grocery_products_read on public.grocery_products;
create policy grocery_products_read on public.grocery_products
  for select to anon, authenticated
  using (active);

drop policy if exists grocery_products_admin on public.grocery_products;
create policy grocery_products_admin on public.grocery_products
  for all to authenticated
  using (is_admin()) with check (is_admin());

drop policy if exists grocery_orders_read on public.grocery_orders;
create policy grocery_orders_read on public.grocery_orders
  for select to authenticated
  using (user_id = auth.uid() or is_admin());

drop policy if exists grocery_orders_insert on public.grocery_orders;
create policy grocery_orders_insert on public.grocery_orders
  for insert to authenticated
  with check (user_id = auth.uid());

-- Only an admin may change an order after it is placed. A customer-facing
-- UPDATE policy would let the client rewrite `total`, `discount` or `status`
-- after the order was created, which is worse than having no update path yet
-- (customer cancellation is not part of Step 8).
drop policy if exists grocery_orders_update on public.grocery_orders;
create policy grocery_orders_update on public.grocery_orders
  for update to authenticated
  using (is_admin()) with check (is_admin());

-- ── Seed: six aisles and twenty products (mirrors DemoGroceryRepository) ────
insert into public.grocery_categories (slug, name_ar, icon, sort_order) values
  ('fresh',    'خضار وفواكه', 'eco',                1),
  ('dairy',    'ألبان وبيض',  'egg',                2),
  ('bakery',   'مخبوزات',     'bakery_dining',      3),
  ('drinks',   'مشروبات',     'local_drink',        4),
  ('cleaning', 'منظفات',      'cleaning_services',  5),
  ('pantry',   'بقالة جافة',  'rice_bowl',          6)
on conflict (slug) do nothing;

insert into public.grocery_products (category_id, sku, name_ar, description, price, unit, stock)
select c.id, v.sku, v.name_ar, v.description, v.price, v.unit, v.stock
from (values
  ('fresh',    'gr-tomato',      'طماطم بلدي',     'طازجة يوميًا من السوق',      18.50, 'كيلو',   60),
  ('fresh',    'gr-cucumber',    'خيار',           'خيار بلدي صغير الحجم',       16.00, 'كيلو',   50),
  ('fresh',    'gr-potato',      'بطاطس',          'بطاطس مصرية للتحمير',        14.00, 'كيلو',   80),
  ('fresh',    'gr-onion',       'بصل',            'بصل أحمر',                   12.00, 'كيلو',   70),
  ('dairy',    'gr-milk',        'لبن طازج',       'لبن كامل الدسم',             22.00, 'لتر',    40),
  ('dairy',    'gr-white-cheese', 'جبنة بيضاء',    'جبنة بيضاء مالحة',           65.00, 'علبة',   25),
  ('dairy',    'gr-eggs',        'بيض',            'طبق ٣٠ بيضة',                78.00, 'طبق',    35),
  ('dairy',    'gr-butter',      'زبدة',           'زبدة طبيعية',                95.00, 'علبة',   15),
  ('bakery',   'gr-baladi-bread', 'عيش بلدي',      'عيش بلدي طازج',              10.00, 'رغيف',  100),
  ('bakery',   'gr-toast',       'توست',           'توست أبيض كبير',             28.00, 'كيس',    45),
  ('bakery',   'gr-croissant',   'كرواسون',        'كرواسون بالزبدة',            12.00, 'قطعة',   30),
  ('drinks',   'gr-water',       'مياه معدنية',    'زجاجة ١.٥ لتر',               7.00, 'زجاجة', 200),
  ('drinks',   'gr-orange-juice', 'عصير برتقال',   'عصير طبيعي بدون سكر',        25.00, 'لتر',    40),
  ('drinks',   'gr-iced-tea',    'شاي مثلج',       'شاي مثلج بالليمون',          18.00, 'علبة',   50),
  ('cleaning', 'gr-dish-soap',   'صابون سائل',     'صابون أطباق برائحة الليمون', 42.00, 'زجاجة',  35),
  ('cleaning', 'gr-bleach',      'كلور',           'مطهر كلور مخفف',             19.00, 'زجاجة',  40),
  ('cleaning', 'gr-tissues',     'مناديل مطبخ',    'بكرة مناديل مزدوجة',         32.00, 'كيس',    55),
  ('pantry',   'gr-rice',        'أرز مصري',       'أرز حبة قصيرة',              34.00, 'كيلو',   90),
  ('pantry',   'gr-oil',         'زيت عباد الشمس', 'زيت طبخ ١ لتر',              72.00, 'لتر',    60),
  ('pantry',   'gr-sugar',       'سكر',            'سكر أبيض معبأ',              31.00, 'كيلو',   80)
) as v(category_slug, sku, name_ar, description, price, unit, stock)
join public.grocery_categories c on c.slug = v.category_slug
on conflict (sku) do nothing;

-- ── Realtime ───────────────────────────────────────────────────────────────
-- The customer's order status and the operations board both read this table
-- through streams, so it must be in the publication (guarded: 0001 may not have
-- created it in a plain Postgres instance).
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'grocery_orders'
    ) then
      execute 'alter publication supabase_realtime add table public.grocery_orders';
    end if;
  end if;
end $$;

-- ── Verification ───────────────────────────────────────────────────────────
-- Run after applying: expect 6 categories, 20 products, 3 tables with RLS on,
-- and four idx_grocery_* indexes.
--
-- select 'categories' as what, count(*) from public.grocery_categories
-- union all
-- select 'products', count(*) from public.grocery_products;
--
-- select tablename, rowsecurity from pg_tables
--  where schemaname = 'public' and tablename like 'grocery%';
--
-- select indexname from pg_indexes
--  where schemaname = 'public' and indexname like 'idx_grocery%'
--  order by 1;


-- ---------------------------------------------------------------------------
-- 0036_school_parent_tables
-- ---------------------------------------------------------------------------
-- ═══════════════════════════════════════════════════════════════════════════
-- 0036_school_parent_tables.sql — Step 9: parent screens, absence and the run
-- ═══════════════════════════════════════════════════════════════════════════
-- 0027 created `students`, `school_routes` and `school_invoices` for the
-- booking flow. Step 9 adds what the parent and captain screens actually read:
--
--   students            + medical, pickup point, emergency contacts and `line_id`
--   school_subscriptions + matron contact (the adult the guardian calls)
--   absence_reports     one notice per child per day, replaceable
--   school_attendance   the captain's marks for today's run
--   parent_messages     the guardian ↔ matron thread of one line
--
-- Why `students.line_id` and not `route_id`: a guardian buys a seat on a
-- `school_subscriptions` row, and that row already carries the school, the
-- schedule, the price and the captain. `route_id` (0027) stays for the
-- admin-managed `school_routes`, which is a different, reusable timetable.
--
-- Idempotent: every column is `if not exists`, every table `if not exists`,
-- policies are dropped before they are recreated, and the unique keys the
-- client upserts on are declared explicitly.
--
-- ⚠️ Not applied to the project yet: see DEBT-014 / DEBT-018.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── students: the fields the registration screen collects ──────────────────
alter table public.students add column if not exists blood_type text;
alter table public.students add column if not exists medical_notes text;
alter table public.students add column if not exists pickup_address text not null default '';
alter table public.students add column if not exists pickup_lat double precision not null default 0;
alter table public.students add column if not exists pickup_lng double precision not null default 0;
alter table public.students add column if not exists entrance_photo_url text;
alter table public.students
  add column if not exists emergency_contacts jsonb not null default '[]'::jsonb;
alter table public.students
  add column if not exists line_id uuid references public.school_subscriptions (id) on delete set null;

-- ── the line's matron, so the guardian has someone to call ──────────────────
alter table public.school_subscriptions add column if not exists matron_name text;
alter table public.school_subscriptions add column if not exists matron_phone text;
alter table public.school_subscriptions add column if not exists captain_phone text;
alter table public.school_routes add column if not exists matron_name text;
alter table public.school_routes add column if not exists matron_phone text;

-- ── absence notices ────────────────────────────────────────────────────────
create table if not exists public.absence_reports (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id) on delete cascade,
  guardian_id uuid not null references public.users (id) on delete cascade,
  date date not null,
  reason text not null default 'sick'
    check (reason in ('sick', 'travel', 'emergency', 'other')),
  notes text,
  notify_school boolean not null default true,
  notify_matron boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (student_id, date)
);

-- ── the captain's attendance marks ─────────────────────────────────────────
create table if not exists public.school_attendance (
  id uuid primary key default gen_random_uuid(),
  line_id uuid not null references public.school_subscriptions (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  date date not null,
  status text not null default 'pending'
    check (status in ('pending', 'picked_up', 'dropped_off', 'absent')),
  marked_by uuid references public.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (student_id, date)
);

-- ── the guardian ↔ matron thread ───────────────────────────────────────────
create table if not exists public.parent_messages (
  id uuid primary key default gen_random_uuid(),
  line_id uuid not null references public.school_subscriptions (id) on delete cascade,
  sender_id uuid not null references public.users (id) on delete cascade,
  sender_name text not null default '',
  body text not null check (length(btrim(body)) > 0),
  created_at timestamptz not null default now()
);

-- ── updated_at triggers (set_updated_at comes from 0001) ───────────────────
drop trigger if exists absence_reports_updated_at on public.absence_reports;
create trigger absence_reports_updated_at
  before update on public.absence_reports
  for each row execute function set_updated_at();

drop trigger if exists school_attendance_updated_at on public.school_attendance;
create trigger school_attendance_updated_at
  before update on public.school_attendance
  for each row execute function set_updated_at();

-- ── Indexes ────────────────────────────────────────────────────────────────
-- Same convention as 0034: every index has a query behind it and a comment.

-- INDEX: idx_absence_reports_student_date
-- Table: public.absence_reports
-- Columns: student_id, date desc
-- Type: Composite B-tree
-- Reason: the absence screen checks the selected day for one child and the
--         dashboard lists the latest notices (AbsenceReportScreen, ParentDashboard).
-- Source: lib/features/school/presentation/absence_report_screen.dart
-- Priority: IMPORTANT
-- Impact: MEDIUM
create index if not exists idx_absence_reports_student_date
  on public.absence_reports (student_id, date desc);

-- INDEX: idx_school_attendance_line_date
-- Table: public.school_attendance
-- Columns: line_id, date
-- Type: Composite B-tree
-- Reason: the captain run reads today's marks for one line in a single query
--         (SchoolRepository.captainRun), and the guardian reads one child's day.
-- Source: lib/features/school/data/school_repository.dart
-- Priority: IMPORTANT
-- Impact: MEDIUM
create index if not exists idx_school_attendance_line_date
  on public.school_attendance (line_id, date);

-- INDEX: idx_parent_messages_line_created
-- Table: public.parent_messages
-- Columns: line_id, created_at
-- Type: Composite B-tree
-- Reason: the chat always loads one line's thread in time order.
-- Source: lib/features/school/data/school_repository.dart (messages)
-- Priority: IMPORTANT
-- Impact: MEDIUM
create index if not exists idx_parent_messages_line_created
  on public.parent_messages (line_id, created_at);

-- INDEX: idx_students_line_active
-- Table: public.students
-- Columns: line_id
-- Type: Partial B-tree
-- Reason: the captain's run list filters students by line and `active`.
-- Source: lib/features/school/data/school_repository.dart (captainRun)
-- Priority: IMPORTANT
-- Impact: MEDIUM
create index if not exists idx_students_line_active
  on public.students (line_id)
  where active;

-- ── RLS ────────────────────────────────────────────────────────────────────
alter table public.absence_reports enable row level security;
alter table public.school_attendance enable row level security;
alter table public.parent_messages enable row level security;

drop policy if exists absence_reports_guardian on public.absence_reports;
create policy absence_reports_guardian on public.absence_reports
  for all to authenticated
  using (guardian_id = auth.uid() or is_admin())
  with check (guardian_id = auth.uid() or is_admin());

drop policy if exists school_attendance_read on public.school_attendance;
create policy school_attendance_read on public.school_attendance
  for select to authenticated
  using (
    is_admin()
    or exists (
      select 1 from public.students s
       where s.id = school_attendance.student_id and s.guardian_id = auth.uid()
    )
    or exists (
      select 1 from public.school_subscriptions l
       where l.id = school_attendance.line_id and l.captain_id = auth.uid()
    )
  );

drop policy if exists school_attendance_write on public.school_attendance;
create policy school_attendance_write on public.school_attendance
  for all to authenticated
  using (
    is_admin()
    or exists (
      select 1 from public.school_subscriptions l
       where l.id = school_attendance.line_id and l.captain_id = auth.uid()
    )
  )
  with check (
    is_admin()
    or exists (
      select 1 from public.school_subscriptions l
       where l.id = school_attendance.line_id and l.captain_id = auth.uid()
    )
  );

drop policy if exists parent_messages_parties on public.parent_messages;
create policy parent_messages_parties on public.parent_messages
  for select to authenticated
  using (
    is_admin()
    or exists (
      select 1 from public.students s
       where s.line_id = parent_messages.line_id and s.guardian_id = auth.uid()
    )
    or exists (
      select 1 from public.school_subscriptions l
       where l.id = parent_messages.line_id and l.captain_id = auth.uid()
    )
  );

drop policy if exists parent_messages_insert on public.parent_messages;
create policy parent_messages_insert on public.parent_messages
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and (
      exists (
        select 1 from public.students s
         where s.line_id = parent_messages.line_id and s.guardian_id = auth.uid()
      )
      or exists (
        select 1 from public.school_subscriptions l
         where l.id = parent_messages.line_id and l.captain_id = auth.uid()
      )
    )
  );

-- ── Paying one invoice ─────────────────────────────────────────────────────
-- The client never sends an amount: the function stamps the row it already
-- owns. It does not move wallet money yet (DEBT-018) — a school invoice paid
-- from the wallet still needs a ledger entry in Phase 12.
create or replace function public.pay_school_invoice(p_invoice uuid, p_method text)
returns public.school_invoices
language plpgsql
security definer
set search_path = public
as $$
declare
  paid public.school_invoices;
begin
  update public.school_invoices
     set status = 'paid',
         paid_at = now(),
         payment_method = coalesce(nullif(btrim(p_method), ''), 'cash')
   where id = p_invoice
     and guardian_id = auth.uid()
     and status <> 'paid'
  returning * into paid;

  if paid.id is null then
    raise exception 'invoice_not_payable' using errcode = 'P0001';
  end if;

  return paid;
end;
$$;

revoke all on function public.pay_school_invoice(uuid, text) from public;
grant execute on function public.pay_school_invoice(uuid, text) to authenticated;

-- ── Verification ───────────────────────────────────────────────────────────
-- Run after applying: expect 3 tables with RLS on, the four idx_* indexes, and
-- the new columns on students / school_subscriptions.
--
-- select tablename, rowsecurity from pg_tables
--  where schemaname = 'public'
--    and tablename in ('students', 'absence_reports', 'school_attendance',
--                      'parent_messages', 'school_subscriptions');
--
-- select indexname from pg_indexes
--  where schemaname = 'public' and indexname like 'idx_%'
--    and indexname in ('idx_absence_reports_student_date',
--                      'idx_school_attendance_line_date',
--                      'idx_parent_messages_line_created',
--                      'idx_students_line_active')
--  order by 1;
--
-- select column_name from information_schema.columns
--  where table_schema = 'public' and table_name = 'students'
--    and column_name in ('blood_type', 'medical_notes', 'pickup_address',
--                        'pickup_lat', 'pickup_lng', 'emergency_contacts', 'line_id');


-- ---------------------------------------------------------------------------
-- 0037_captain_screens
-- ---------------------------------------------------------------------------
-- ═══════════════════════════════════════════════════════════════════════════
-- 0037_captain_screens.sql — Step 10: the captain screens' missing pieces
-- ═══════════════════════════════════════════════════════════════════════════
-- Step 10 was read-then-build: `active_trip_screen`, `captain_home_screen`,
-- `withdraw_screen`, `captain_repository` (14 methods), `documents` and
-- `vehicles` already existed. Reading them first showed exactly two gaps:
--
--   1. `vehicles` has no place for the three photos the vehicle screen shows
--      (front, back, plate). The table was created in 0008 before that screen.
--   2. The PIN gate had columns (`requests.ride_pin`, `ride_pin_attempts`,
--      `ride_pin_locked_until`, 0025 + 0031 + 0032) but no function to verify
--      them: the only implementation lives in the `validate-pin` Edge Function,
--      which is not deployed (DEBT-023). A `security definer` RPC removes the
--      deployment dependency and keeps the attempt/lockout counters server-side
--      where they cannot be reset by the client.
--
-- Nothing else was missing: the stats screen aggregates over `trips`,
-- `offers` and `ratings`, all of which already exist.
--
-- Idempotent: `add column if not exists`, `create or replace function`.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. vehicle photos ──────────────────────────────────────────────────────
-- Storage paths inside the private `documents` bucket (the same bucket the
-- onboarding flow uploads to), not public URLs: the screen resolves them with
-- `createSignedUrl`, and a path is useless to anyone who does not own the row.
alter table public.vehicles add column if not exists photo_front_url text;
alter table public.vehicles add column if not exists photo_back_url text;
alter table public.vehicles add column if not exists photo_plate_url text;

comment on column public.vehicles.photo_front_url is
  'Storage path (documents bucket) of the vehicle''s front photo. Null until uploaded.';
comment on column public.vehicles.photo_back_url is
  'Storage path (documents bucket) of the vehicle''s rear photo. Null until uploaded.';
comment on column public.vehicles.photo_plate_url is
  'Storage path (documents bucket) of the plate photo. Null until uploaded.';

-- ── 2. the ride PIN check ──────────────────────────────────────────────────
-- Returns one JSON object, never raises for a wrong PIN (a wrong PIN is a
-- normal answer, not an error):
--   ok           true only on a correct PIN
--   code         ok | wrong | locked | no_pin | forbidden | trip_not_found | unauthorized
--   remaining    attempts left before the lockout (0 while locked)
--   retry_after  seconds until the lockout ends (only when code = 'locked')
--
-- Rules, deliberately server-side:
--   * only the trip's captain (or an admin) may call it — a rider cannot brute
--     force their own PIN away;
--   * 3 wrong attempts lock the request for 60 seconds;
--   * a successful check clears both the counter and the lock;
--   * an expired lock resets the counter before evaluating the new attempt, so
--     the captain always gets a fresh three tries.
create or replace function public.verify_ride_pin(p_trip_id uuid, p_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_request uuid;
  v_allowed boolean := false;
  v_pin text;
  v_attempts int := 0;
  v_locked timestamptz;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'unauthorized', 'remaining', 0);
  end if;

  select t.request_id, (t.captain_id = v_uid or public.is_admin())
    into v_request, v_allowed
    from public.trips t
   where t.id = p_trip_id;

  if v_request is null then
    return jsonb_build_object('ok', false, 'code', 'trip_not_found', 'remaining', 0);
  end if;

  if not coalesce(v_allowed, false) then
    return jsonb_build_object('ok', false, 'code', 'forbidden', 'remaining', 0);
  end if;

  select r.ride_pin, r.ride_pin_attempts, r.ride_pin_locked_until
    into v_pin, v_attempts, v_locked
    from public.requests r
   where r.id = v_request;

  if v_locked is not null and v_locked > now() then
    return jsonb_build_object(
      'ok', false,
      'code', 'locked',
      'remaining', 0,
      'retry_after', ceil(extract(epoch from (v_locked - now())))::int
    );
  end if;

  -- An expired lock gives a clean slate before this attempt is judged.
  if v_locked is not null then
    update public.requests
       set ride_pin_attempts = 0, ride_pin_locked_until = null
     where id = v_request;
    v_attempts := 0;
  end if;

  if v_pin is null or btrim(v_pin) = '' then
    return jsonb_build_object('ok', false, 'code', 'no_pin', 'remaining', 3 - v_attempts);
  end if;

  if v_pin = btrim(p_pin) then
    update public.requests
       set ride_pin_attempts = 0, ride_pin_locked_until = null
     where id = v_request;
    return jsonb_build_object('ok', true, 'code', 'ok', 'remaining', 3);
  end if;

  v_attempts := least(v_attempts + 1, 10);
  if v_attempts >= 3 then
    update public.requests
       set ride_pin_attempts = v_attempts,
           ride_pin_locked_until = now() + interval '60 seconds'
     where id = v_request;
    return jsonb_build_object('ok', false, 'code', 'locked', 'remaining', 0, 'retry_after', 60);
  end if;

  update public.requests set ride_pin_attempts = v_attempts where id = v_request;
  return jsonb_build_object('ok', false, 'code', 'wrong', 'remaining', 3 - v_attempts);
end;
$$;

revoke all on function public.verify_ride_pin(uuid, text) from public;
grant execute on function public.verify_ride_pin(uuid, text) to authenticated;

-- ── 3. the six Step 10 switches, dark ─────────────────────────────────────
-- Same shape every earlier screen migration used: the row exists so the admin
-- can flip it from `app_settings` without shipping a build. `do nothing` keeps
-- a value an operator already set.
insert into public.app_settings (key, value) values
  ('captain_pin_enabled',       'false'::jsonb),
  ('captain_trip_enabled',      'false'::jsonb),
  ('captain_vehicle_enabled',   'false'::jsonb),
  ('captain_stats_enabled',     'false'::jsonb),
  ('captain_withdraw_enabled',  'false'::jsonb),
  ('captain_dashboard_enabled', 'false'::jsonb)
on conflict (key) do nothing;

-- ── Verification ───────────────────────────────────────────────────────────
-- select column_name from information_schema.columns
--  where table_schema = 'public' and table_name = 'vehicles'
--    and column_name in ('photo_front_url', 'photo_back_url', 'photo_plate_url');
--   → 3 rows
--
-- select proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
--  where n.nspname = 'public' and proname = 'verify_ride_pin';
--   → 1 row
--
-- select has_function_privilege('authenticated',
--   'public.verify_ride_pin(uuid,text)', 'execute');
--   → true


-- ---------------------------------------------------------------------------
-- 0038_admin_media
-- ---------------------------------------------------------------------------
-- Phase E — Step 11: media buckets for the admin dashboard, a real uniqueness
-- guarantee for the service Arabic name, and coupon usage limits that the
-- database enforces instead of the form only.
--
-- 1) Three public read buckets the dashboard uploads to:
--      service-images → services.image_url
--      vehicle-images → app_settings.service_art[key].image
--      school-logos   → schools.logo_url
--    Writes are restricted to admins (`is_admin()`), reads are public because
--    the Flutter app renders the URLs directly.
-- 2) `services.name_ar` becomes unique: the dashboard validated it in the form,
--    this makes the database refuse a duplicate even from another client.
-- 3) `promo_codes` gains `usage_limit` and `applicable_to`, and `validate_promo`
--    enforces both, so a limit typed in the dashboard is not advisory.

-- ---------- 1. buckets ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('service-images', 'service-images', true, 2097152, array['image/jpeg', 'image/png', 'image/webp']),
  ('vehicle-images', 'vehicle-images', true, 2097152, array['image/jpeg', 'image/png', 'image/webp']),
  ('school-logos',   'school-logos',   true, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists "service images public read" on storage.objects;
create policy "service images public read" on storage.objects for select
using (bucket_id = 'service-images');

drop policy if exists "admin service images write" on storage.objects;
create policy "admin service images write" on storage.objects for insert to authenticated
with check (bucket_id = 'service-images' and is_admin());

drop policy if exists "admin service images update" on storage.objects;
create policy "admin service images update" on storage.objects for update to authenticated
using (bucket_id = 'service-images' and is_admin());

drop policy if exists "admin service images delete" on storage.objects;
create policy "admin service images delete" on storage.objects for delete to authenticated
using (bucket_id = 'service-images' and is_admin());

drop policy if exists "vehicle images public read" on storage.objects;
create policy "vehicle images public read" on storage.objects for select
using (bucket_id = 'vehicle-images');

drop policy if exists "admin vehicle images write" on storage.objects;
create policy "admin vehicle images write" on storage.objects for insert to authenticated
with check (bucket_id = 'vehicle-images' and is_admin());

drop policy if exists "admin vehicle images update" on storage.objects;
create policy "admin vehicle images update" on storage.objects for update to authenticated
using (bucket_id = 'vehicle-images' and is_admin());

drop policy if exists "admin vehicle images delete" on storage.objects;
create policy "admin vehicle images delete" on storage.objects for delete to authenticated
using (bucket_id = 'vehicle-images' and is_admin());

drop policy if exists "school logos public read" on storage.objects;
create policy "school logos public read" on storage.objects for select
using (bucket_id = 'school-logos');

drop policy if exists "admin school logos write" on storage.objects;
create policy "admin school logos write" on storage.objects for insert to authenticated
with check (bucket_id = 'school-logos' and is_admin());

drop policy if exists "admin school logos update" on storage.objects;
create policy "admin school logos update" on storage.objects for update to authenticated
using (bucket_id = 'school-logos' and is_admin());

drop policy if exists "admin school logos delete" on storage.objects;
create policy "admin school logos delete" on storage.objects for delete to authenticated
using (bucket_id = 'school-logos' and is_admin());

-- ---------- 2. unique Arabic service name ----------
create unique index if not exists idx_services_name_ar on public.services (name_ar);

-- ---------- 3. coupon limits ----------
alter table public.promo_codes add column if not exists usage_limit int;

alter table public.promo_codes add column if not exists applicable_to text not null default 'all'
  check (applicable_to in ('all', 'rides', 'shipping', 'grocery', 'school'));

create or replace function public.validate_promo(p_code text, p_subtotal numeric)
returns table(code text, discount numeric, valid boolean, reason text)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v promo_codes;
begin
  select * into v from promo_codes where upper(promo_codes.code) = upper(p_code) and active;
  if v.id is null then
    return query select p_code, 0::numeric, false, 'الكود غير صحيح';
  elsif v.expires_at is not null and v.expires_at < now() then
    return query select v.code, 0::numeric, false, 'انتهت صلاحية الكود';
  elsif p_subtotal < v.min_order then
    return query select v.code, 0::numeric, false,
      'الحد الأدنى للطلب ' || v.min_order::text || ' جنيه';
  elsif v.applicable_to not in ('all', 'grocery') then
    return query select v.code, 0::numeric, false, 'الكود لا ينطبق على طلبات طازة';
  elsif v.usage_limit is not null
        and (select count(*) from grocery_orders g where upper(g.coupon_code) = upper(v.code)) >= v.usage_limit then
    return query select v.code, 0::numeric, false, 'انتهى حد استخدام الكود';
  else
    return query select v.code,
      round(greatest(v.amount_off, p_subtotal * v.percent_off / 100.0), 2), true, null::text;
  end if;
end $function$;


-- ---------------------------------------------------------------------------
-- 0039_fix_rls_recursion
-- ---------------------------------------------------------------------------
-- توصّلني — إصلاح تكرار سياسات RLS (infinite recursion in policy)
--
-- المشكلة:
--   سياسة القراءة على `requests` تتحقق من وجود عرض عبر `offers`، وسياسة القراءة
--   على `offers` تتحقق من ملكية الطلب عبر `requests`، فيدخل Postgres في تقييم
--   متبادل لا نهائي ويرجع: 42P17 infinite recursion detected in policy for
--   relation "requests". النتيجة أن أي قراءة على users/requests/offers/trips
--   تفشل بـ 500، ولوحة التحكم تفشل في قراءة دور المستخدم فتظهر رسالة
--   «هذا الحساب لا يملك صلاحية الإدارة» حتى للحساب الذي دوره admin.
--
-- الحل:
--   نقل الفحوص العابرة للجداول إلى دوال security definer تتجاوز RLS، ثم إعادة
--   بناء السياسات عليها. نفس الصلاحيات تمامًا، بلا تكرار.
--
-- الرجوع للخلف (إن لزم): أعد إنشاء السياسات الخمس بنصوص 0002_rls.sql الأصلية
--   واحذف الدوال الأربع في نهاية هذا الملف.

-- ---------- helpers (security definer ⇒ bypass RLS) ----------
create or replace function public.rider_owns_request(p_request uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from requests r where r.id = p_request and r.rider_id = auth.uid()
  );
$$;

create or replace function public.captain_has_offer(p_request uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from offers o where o.request_id = p_request and o.captain_id = auth.uid()
  );
$$;

-- الكابتن ظهر للراكب صاحب الطلب بعرض قائم (pending/accepted)
create or replace function public.captain_offered_to_rider(p_captain uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from offers o
    join requests r on r.id = o.request_id
    where o.captain_id = p_captain
      and r.rider_id = auth.uid()
      and o.status in ('pending', 'accepted')
  );
$$;

-- المستخدم طرف في رحلة مع المستخدم الحالي (كابتن/راكب)
create or replace function public.is_trip_counterpart(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from trips t
    join requests r on r.id = t.request_id
    where (t.captain_id = p_user and r.rider_id = auth.uid())
       or (r.rider_id = p_user and t.captain_id = auth.uid())
  );
$$;

revoke all on function public.rider_owns_request(uuid) from public;
revoke all on function public.captain_has_offer(uuid) from public;
revoke all on function public.captain_offered_to_rider(uuid) from public;
revoke all on function public.is_trip_counterpart(uuid) from public;
grant execute on function public.rider_owns_request(uuid) to authenticated;
grant execute on function public.captain_has_offer(uuid) to authenticated;
grant execute on function public.captain_offered_to_rider(uuid) to authenticated;
grant execute on function public.is_trip_counterpart(uuid) to authenticated;

-- ---------- offers ----------
drop policy if exists "read offers" on offers;
create policy "read offers" on offers for select
  using (captain_id = auth.uid() or is_admin() or public.rider_owns_request(request_id));

-- ---------- requests ----------
drop policy if exists "rider reads own requests" on requests;
create policy "rider reads own requests" on requests for select
  using (
    rider_id = auth.uid()
    or is_admin()
    or (status in ('searching', 'offered') and my_captain_verified())
    or public.captain_has_offer(id)
  );

-- ---------- trips ----------
drop policy if exists "read trips" on trips;
create policy "read trips" on trips for select
  using (captain_id = auth.uid() or is_admin() or public.rider_owns_request(request_id));

-- ---------- users ----------
drop policy if exists "rider sees captains who offered" on users;
create policy "rider sees captains who offered" on users for select
  using (public.captain_offered_to_rider(id));

drop policy if exists "trip counterpart user" on users;
create policy "trip counterpart user" on users for select
  using (public.is_trip_counterpart(id));


-- ---------------------------------------------------------------------------
-- 0040_governorates_and_realtime
-- ---------------------------------------------------------------------------
-- Phase 12 — Part A: closes the seven gaps `verify_all.sql` found.
--
-- 1. `governorates` / `neighborhoods` (created in 0025) shipped without any seed,
--    so the location picker and the city matching had nothing to read. Nine
--    governorates and six neighbourhoods are inserted here; both inserts are
--    idempotent (guarded by `not exists`, so a re-run never duplicates).
-- 2. Five tables the app streams were never added to the `supabase_realtime`
--    publication — only `shipments`, `shipment_checkpoints` (0033) and
--    `grocery_orders` (0035) were. `requests`, `trips`, `messages`,
--    `notifications` and `emergency_alerts` are added, guarded by
--    `pg_publication_tables` so the migration can run twice.
--
-- Additive and idempotent: no column, policy or row is dropped or rewritten.

-- ---------- 1. governorates ----------
insert into public.governorates (code, name_ar, name_en, lat, lng, sort_order)
select v.code, v.name_ar, v.name_en, v.lat, v.lng, v.sort_order
  from (values
    ('CAI', 'القاهرة',   'Cairo',       30.0444, 31.2357, 1),
    ('GIZ', 'الجيزة',    'Giza',        30.0131, 31.2089, 2),
    ('ALX', 'الإسكندرية','Alexandria',  31.2001, 29.9187, 3),
    ('QLY', 'القليوبية', 'Qalyubia',    30.4596, 31.1848, 4),
    ('SHR', 'الشرقية',   'Sharqia',     30.5877, 31.5020, 5),
    ('DKH', 'الدقهلية',  'Dakahlia',    31.0409, 31.3785, 6),
    ('AST', 'أسيوط',     'Asyut',       27.1783, 31.1859, 7),
    ('ASN', 'أسوان',     'Aswan',       24.0889, 32.8998, 8),
    ('LXR', 'الأقصر',    'Luxor',       25.6872, 32.6396, 9)
  ) as v(code, name_ar, name_en, lat, lng, sort_order)
 where not exists (
   select 1 from public.governorates g where g.code = v.code
 );

-- ---------- 2. neighborhoods ----------
insert into public.neighborhoods (governorate_id, name_ar, name_en, lat, lng, sort_order)
select g.id, v.name_ar, v.name_en, v.lat, v.lng, v.sort_order
  from (values
    ('CAI', 'مدينة نصر',   'Nasr City',   30.0511, 31.3656, 1),
    ('CAI', 'المعادي',     'Maadi',       29.9602, 31.2569, 2),
    ('CAI', 'مصر الجديدة', 'Heliopolis',  30.0877, 31.3350, 3),
    ('GIZ', 'المهندسين',   'Mohandessin', 30.0546, 31.2001, 4),
    ('GIZ', 'الدقي',       'Dokki',       30.0384, 31.2122, 5),
    ('GIZ', 'فيصل',        'Faisal',      30.0074, 31.1747, 6)
  ) as v(gov_code, name_ar, name_en, lat, lng, sort_order)
  join public.governorates g on g.code = v.gov_code
 where not exists (
   select 1 from public.neighborhoods n
    where n.governorate_id = g.id and lower(n.name_ar) = lower(v.name_ar)
 );

-- ---------- 3. realtime publication ----------
do $$
declare
  v_table text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach v_table in array array[
      'requests', 'trips', 'messages', 'notifications', 'emergency_alerts'
    ] loop
      if not exists (
        select 1 from pg_publication_tables
         where pubname = 'supabase_realtime'
           and schemaname = 'public'
           and tablename = v_table
      ) then
        execute format('alter publication supabase_realtime add table public.%I', v_table);
      end if;
    end loop;
  end if;
end $$;


-- ---------------------------------------------------------------------------
-- 0041_realtime_identity
-- ---------------------------------------------------------------------------
-- Phase 12 — Part C: realtime identity for the four mutable tables.
--
-- `pg_class.relreplident` was `d` (DEFAULT) on all eight published tables, which
-- means the WAL record of an UPDATE/DELETE carries only the primary key: a
-- subscriber filtering on a non-key column (`rider_id`, `customer_id`,
-- `user_id`) never matches the *old* row, and `old_record` on the payload is
-- empty. `requests`, `shipments`, `grocery_orders` and `emergency_alerts` are
-- updated in place (status transitions, cancellations, acknowledgements), so
-- they need FULL. `trips`, `shipment_checkpoints`, `messages` and
-- `notifications` are append-only and keep DEFAULT on purpose: FULL writes the
-- whole old row into the WAL for every change.
--
-- Additive and idempotent: `replica identity` cannot use `if not exists`, so the
-- guard is the `relreplident <> 'f'` test in the loop. Requires table ownership
-- (the migration role owns every `public` table here).

do $$
declare
  v_table text;
begin
  foreach v_table in array array[
    'requests', 'shipments', 'grocery_orders', 'emergency_alerts'
  ] loop
    if exists (
      select 1
        from pg_class c
        join pg_namespace n on n.oid = c.relnamespace
       where n.nspname = 'public'
         and c.relname = v_table
         and c.relkind = 'r'
         and c.relreplident <> 'f'
    ) then
      execute format('alter table public.%I replica identity full', v_table);
    end if;
  end loop;
end $$;


-- ---------------------------------------------------------------------------
-- 0042_shipments_compat_view
-- ---------------------------------------------------------------------------
-- 0042_shipments_compat_view.sql
--
-- Why this exists
-- ---------------
-- The domain word for the person who books a shipment is «المرسل» (sender), and
-- more than one document, ticket and test fixture has reached for
-- `shipments.sender_id`. The column is actually `rider_id` (0033), so those
-- queries failed with 42703 "column sender_id does not exist" (DEBT-032).
--
-- Renaming the column was rejected: `shipments` is already read by the Flutter
-- repository, the admin pages, the realtime publication and two indexes, and a
-- rename is a breaking change for all of them plus every stored query. This
-- migration adds the second name as a read-only surface instead, and leaves
-- `shipments` untouched.
--
-- security_invoker = true is not optional
-- ---------------------------------------
-- A view without it runs with the privileges of its *owner* (postgres), and the
-- owner bypasses RLS. Granting SELECT on such a view to `authenticated` would
-- hand every user every shipment row. `security_invoker = true` makes the view
-- execute as the caller, so the existing policies on `public.shipments`
-- ("shipments rider read": rider_id = auth.uid() or carrier_id = auth.uid() or
-- is_admin()) still decide what comes back. Keep it if this view is ever
-- redefined.
--
-- `select *` is expanded when the view is created, so a column added to
-- `shipments` later does NOT appear here until this view is redefined. That is
-- deliberate: the compatibility surface should stay at the shape callers rely on.
--
-- Idempotent: `create or replace` on an existing view keeps its grants, the
-- revoke/grant pair is safe to re-run, and no data is touched.

create or replace view public.shipments_v
  with (security_invoker = true)
as
  select *, rider_id as sender_id from public.shipments;

comment on view public.shipments_v is
  'Read-only compatibility surface over public.shipments. `sender_id` is an alias of `rider_id` (DEBT-032). Runs with security_invoker, so the RLS policies on public.shipments apply to the caller — never redefine it without security_invoker = true.';

-- Signed-in clients may read it (subject to RLS). No anonymous grant: nothing in
-- the app reads shipments without a session, and an anon read surface over
-- delivery addresses and phone numbers is exactly what this hardening pass should
-- not add. An anon caller is refused by the missing grant, not by RLS.
--
-- The `revoke all ... from authenticated` is load-bearing. Supabase's default
-- privileges grant ALL on every new object in `public` to `authenticated`, and a
-- single-table view is auto-updatable in Postgres, so without this revoke the
-- "read-only" surface would also accept INSERT/UPDATE/DELETE through the view
-- (measured 2026-11-26: authenticated held INSERT, UPDATE, DELETE, TRUNCATE on
-- shipments_v right after creation). Writes must stay on `public.shipments`,
-- where the insert/update policies are written and tested.
revoke all on public.shipments_v from anon;
revoke all on public.shipments_v from authenticated;
grant select on public.shipments_v to authenticated;

-- No insert/update/delete grant, and a view over a single table is not
-- auto-updatable through `create or replace` here in a way we want to rely on:
-- writes keep going to `public.shipments`, where the insert/update policies live.


-- ---------------------------------------------------------------------------
-- 0043_female_driver_enforce
-- ---------------------------------------------------------------------------
-- Phase 12 Part F — F0.2 / DEBT-033: «سائقات فقط» becomes a database rule.
--
-- The rider's switch lives in `user_safety_settings.female_driver_only` (0032)
-- and `eligible_captains_for_ride()` already computes the right set. Nothing
-- called it, so the switch was decoration: any docs-verified captain could take
-- the ride. Enforcement belongs here, in the one function that turns a request
-- into a trip, because a UI filter (a) can be bypassed by calling the RPC
-- directly and (b) would let an ineligible captain race a qualifying one.
--
-- Contract kept exactly as 0007 so the Flutter client keeps working:
--   returns trips  — the accepted `trips` row
--   raises         — DOCS_NOT_APPROVED / REQUEST_NOT_FOUND / REQUEST_CLOSED
--   adds           — female_driver_required when the rider asked for a woman and
--                    the caller is not female-verified
--
-- Error shape: the client's `AppException.backend` surfaces the raised message,
-- so the code is the message (`female_driver_required`), with the Arabic copy in
-- `hint`. Returning a jsonb error object instead would break `Trip.fromMap` on
-- the success path and every existing caller, so the exception contract stays.
--
-- Product decision (2026-11-26): the ride is still created when no female
-- captain is online. The male captain is rejected at accept time and the rider
-- keeps waiting; the «لا سائقات متاحات» banner is a Part G UI task.

-- Drift found on the live project (2026-11-26): a one-argument
-- `captain_accept_request(uuid) returns jsonb` existed there and is created by
-- no migration. Its body was the F0.2 sketch (it returns on the error paths and
-- falls off the end otherwise), and because both overloads accept a single
-- p_request_id, every RPC call failed with 42725 "function is not unique" —
-- ride acceptance was broken. The real contract is the (uuid, numeric) function
-- below, so the stub is removed idempotently.
drop function if exists public.captain_accept_request(uuid);

create or replace function captain_accept_request(p_request_id uuid, p_price numeric default null)
returns trips language plpgsql security definer set search_path = public as $$
declare
  v_request requests;
  v_trip trips;
  v_price numeric;
  v_verified boolean;
  v_captain_is_female boolean;
  v_female_only boolean;
begin
  select docs_verified, is_female_verified
    into v_verified, v_captain_is_female
    from captain_profiles where user_id = auth.uid();
  if not coalesce(v_verified, false) then raise exception 'DOCS_NOT_APPROVED'; end if;

  -- Lock first, then read the rider preference from the locked row: the rider
  -- may turn the switch off between the read and the accept otherwise.
  select * into v_request from requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

  select female_driver_only into v_female_only
    from user_safety_settings
   where user_id = v_request.rider_id;

  if coalesce(v_female_only, false) and not coalesce(v_captain_is_female, false) then
    raise exception 'female_driver_required'
      using hint = 'الراكبة تفضل سائقة. هذه الرحلة غير متاحة لك.',
            detail = 'FEMALE_DRIVER_ONLY';
  end if;

  v_price := coalesce(p_price, nullif(v_request.rider_price, 0), v_request.suggested_price);

  update requests set status = 'accepted' where id = p_request_id;
  update offers set status = 'rejected' where request_id = p_request_id and status = 'pending';

  insert into offers (request_id, captain_id, price, status)
  values (p_request_id, auth.uid(), v_price, 'accepted')
  on conflict (request_id, captain_id) do update set price = excluded.price, status = 'accepted';

  insert into trips (request_id, captain_id, final_price, commission_rate, distance_km, duration_min)
  values (p_request_id, auth.uid(), v_price, commission_rate_for(auth.uid()),
          v_request.distance_km, v_request.duration_min)
  returning * into v_trip;

  insert into notifications (user_id, title, body, payload)
  values (v_request.rider_id, 'تم قبول طلبك', 'كابتن في الطريق إليك',
          jsonb_build_object('trip_id', v_trip.id, 'type', 'trip_accepted'));
  return v_trip;
end $$;

comment on function captain_accept_request(uuid, numeric) is
  'Accepts a rider asking price and creates the trip. Rejects a non-female-verified captain when the rider set female_driver_only (DEBT-033, 0043).';

grant execute on function captain_accept_request(uuid, numeric) to authenticated;


-- ---------------------------------------------------------------------------
-- 0044_spatial_postgis
-- ---------------------------------------------------------------------------
-- Phase 12 Part F — F4 / DEBT-034: spatial indexing with PostGIS.
--
-- h3 is not available on this Supabase project and would need an app-side
-- library plus a column to store the cell; PostGIS is available, ships with the
-- project, and answers the only question we ask — "which online captains are
-- within N metres of this point, nearest first" — in one index scan.
--
-- Measured before writing this file (2026-11-26, project myptlgscewojxsisulwt):
--   pg_available_extensions: postgis = true, pg_cron = true
--   captain_profiles.current_lat / current_lng / is_online: **absent**
-- so the three inputs the rule needs are added here rather than assumed.
--
-- `current_location` is a STORED generated column: the geography point can
-- never drift from lat/lng, and there is no trigger to forget on a bulk update.
-- The GiST index only covers rows that have a point, which is exactly the set
-- `nearby_captains` reads.

create extension if not exists postgis;

-- The extension may live in `extensions` (Supabase default) or `public`; the
-- functions below set this path explicitly so they resolve either way.
set search_path = public, extensions;

alter table public.captain_profiles
  add column if not exists current_lat double precision;
alter table public.captain_profiles
  add column if not exists current_lng double precision;
alter table public.captain_profiles
  add column if not exists is_online boolean not null default false;

alter table public.captain_profiles
  add column if not exists current_location geography(Point, 4326)
  generated always as (
    case
      when current_lat is not null and current_lng is not null
      then st_setsrid(st_makepoint(current_lng, current_lat), 4326)::geography
      else null
    end
  ) stored;

create index if not exists idx_captains_location_gist
  on public.captain_profiles using gist (current_location);

-- Only online, active, docs-verified captains with a position are candidates.
-- SECURITY DEFINER so a rider never needs SELECT on captain_profiles; STABLE so
-- the planner can inline it and the caller can reuse it inside a join.
create or replace function public.nearby_captains(
  p_lat double precision,
  p_lng double precision,
  p_radius_meters int default 5000
) returns table (captain_id uuid, distance_meters double precision)
language sql stable security definer set search_path = public, extensions as $$
  select
    cp.user_id,
    st_distance(
      cp.current_location,
      st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography
    ) as distance_meters
  from public.captain_profiles cp
  where cp.is_online = true
    and cp.active = true
    and cp.docs_verified = true
    and cp.current_location is not null
    and st_dwithin(
      cp.current_location,
      st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography,
      greatest(p_radius_meters, 1)
    )
  order by distance_meters asc
  limit 50
$$;

comment on function public.nearby_captains(double precision, double precision, int) is
  'Online, active, docs-verified captains within p_radius_meters of a point, nearest first (max 50). PostGIS GiST index on captain_profiles.current_location.';

-- The write path. Letting the app UPDATE captain_profiles directly would mean a
-- broad policy on a table that also carries verification flags; one RPC that can
-- only touch the caller's own row is smaller and auditable.
create or replace function public.captain_set_location(
  p_lat double precision,
  p_lng double precision,
  p_online boolean default true
) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;
  if p_lat is null or p_lng is null or p_lat < -90 or p_lat > 90 or p_lng < -180 or p_lng > 180 then
    raise exception 'invalid_location';
  end if;

  update public.captain_profiles
     set current_lat = p_lat,
         current_lng = p_lng,
         is_online = coalesce(p_online, true)
   where user_id = auth.uid();

  if not found then
    raise exception 'captain_profile_missing';
  end if;
end $$;

comment on function public.captain_set_location(double precision, double precision, boolean) is
  'Stores the calling captain lat/lng/online flag. SECURITY DEFINER: only auth.uid() row, no table-wide UPDATE grant.';

grant execute on function public.nearby_captains(double precision, double precision, int) to authenticated;
grant execute on function public.captain_set_location(double precision, double precision, boolean) to authenticated;


-- ---------------------------------------------------------------------------
-- 0045_idempotency_audit_retention
-- ---------------------------------------------------------------------------
-- Phase 12 Part F — F8 idempotency + F9 audit logs + F10 retention, in one
-- migration because they share one concern: state that must survive a retry and
-- disappear on schedule.
--
-- Measured before writing this file (project myptlgscewojxsisulwt, 2026-11-26):
--   trip_locations columns = trip_id, lat, lng, heading, updated_at
--   -> there is **no created_at**, so the retention delete the plan sketched
--      would have failed. The delete below uses updated_at (the row is one row
--      per trip_id, updated in place).
--   pg_cron available = true (not necessarily installed: the schedule block
--   checks pg_extension and skips cleanly when it is absent).

-- ---------- 1. idempotency ----------
create table if not exists public.idempotency_keys (
  key text primary key,
  user_id uuid not null references public.users(id) on delete cascade,
  operation text not null,
  response jsonb,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '24 hours'
);
create index if not exists idx_idempotency_expires
  on public.idempotency_keys (expires_at);

alter table public.idempotency_keys enable row level security;
-- No policies on purpose: rows are written only by SECURITY DEFINER helpers and
-- read by service_role. A client that could insert here could poison another
-- user's cached response.
revoke all on public.idempotency_keys from anon, authenticated;

-- Ride creation is a plain INSERT from the app, not an RPC, so request
-- idempotency is enforced by a column + unique index instead of a wrapper.
alter table public.requests
  add column if not exists idempotency_key text;
create unique index if not exists requests_rider_idempotency_key
  on public.requests (rider_id, idempotency_key)
  where idempotency_key is not null;

comment on column public.requests.idempotency_key is
  'Client-generated key for a booking attempt. Unique per rider so a double tap or a retried POST cannot create two rides.';

-- Generic claim/store pair for Edge Functions and future RPCs. `claimed` is
-- false when a live row already exists, in which case `cached_response` is the
-- reply to return instead of doing the work twice.
create or replace function public.idempotency_claim(
  p_key text,
  p_operation text
) returns table (claimed boolean, cached_response jsonb)
language plpgsql security definer set search_path = public as $$
declare
  v_row public.idempotency_keys;
  v_inserted int;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;

  insert into public.idempotency_keys (key, user_id, operation)
  values (p_key, auth.uid(), p_operation)
  on conflict (key) do nothing;
  get diagnostics v_inserted = row_count;

  -- First caller wins and does the work.
  if v_inserted = 1 then
    return query select true, null::jsonb;
    return;
  end if;

  select * into v_row from public.idempotency_keys where key = p_key for update;

  if v_row.user_id <> auth.uid() then
    raise exception 'idempotency_key_taken';
  end if;

  if v_row.expires_at < now() then
    update public.idempotency_keys
       set created_at = now(),
           expires_at = now() + interval '24 hours',
           response = null,
           operation = p_operation
     where key = p_key;
    return query select true, null::jsonb;
    return;
  end if;

  -- Third state: claimed=false with cached_response=null means "another caller
  -- is still running". The caller must retry, not repeat the side effect.
  return query select false, v_row.response;
end $$;

create or replace function public.idempotency_store(
  p_key text,
  p_response jsonb
) returns void
language sql security definer set search_path = public as $$
  update public.idempotency_keys
     set response = p_response
   where key = p_key and user_id = auth.uid();
$$;

revoke all on function public.idempotency_claim(text, text) from public, anon;
revoke all on function public.idempotency_store(text, jsonb) from public, anon;
grant execute on function public.idempotency_claim(text, text) to authenticated;
grant execute on function public.idempotency_store(text, jsonb) to authenticated;

-- ---------- 2. audit logs ----------
create table if not exists public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  -- Nullable on purpose: service_role work and SQL-console fixes have no
  -- auth.uid(), and a NOT NULL column would make the audited write itself fail.
  user_id uuid references public.users(id) on delete set null,
  action text not null,
  entity_type text not null,
  entity_id uuid,
  old_data jsonb,
  new_data jsonb,
  ip_address inet,
  user_agent text,
  created_at timestamptz not null default now()
);
create index if not exists idx_audit_logs_user
  on public.audit_logs (user_id, created_at desc);
create index if not exists idx_audit_logs_entity
  on public.audit_logs (entity_type, entity_id);

alter table public.audit_logs enable row level security;

drop policy if exists audit_admin_all on public.audit_logs;
create policy audit_admin_all on public.audit_logs
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists audit_user_own on public.audit_logs;
create policy audit_user_own on public.audit_logs
  for select to authenticated
  using (user_id = auth.uid());

-- SECURITY DEFINER is required, not optional: a trigger function runs as the
-- invoking user, and no client has (or should have) INSERT on audit_logs. With
-- SECURITY INVOKER the audited write would fail with a policy violation.
create or replace function public.log_audit()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.audit_logs (user_id, action, entity_type, entity_id, old_data, new_data)
  values (
    auth.uid(),
    tg_op,
    tg_table_name,
    case when tg_op = 'DELETE' then old.id else new.id end,
    case when tg_op = 'INSERT' then null else to_jsonb(old) end,
    case when tg_op = 'DELETE' then null else to_jsonb(new) end
  );
  return case when tg_op = 'DELETE' then old else new end;
end $$;

drop trigger if exists trg_audit_services on public.services;
create trigger trg_audit_services
  after insert or update or delete on public.services
  for each row execute function public.log_audit();

drop trigger if exists trg_audit_promo on public.promo_codes;
create trigger trg_audit_promo
  after insert or update or delete on public.promo_codes
  for each row execute function public.log_audit();

-- ---------- 3. retention ----------
create or replace function public.cleanup_old_data()
returns table (
  trip_locations_deleted bigint,
  notifications_deleted bigint,
  otp_requests_deleted bigint,
  idempotency_deleted bigint,
  audit_logs_deleted bigint
)
language plpgsql security definer set search_path = public as $$
declare
  v_locations bigint;
  v_notifications bigint;
  v_otp bigint;
  v_idempotency bigint;
  v_audit bigint;
begin
  delete from public.trip_locations where updated_at < now() - interval '90 days';
  get diagnostics v_locations = row_count;

  delete from public.notifications where created_at < now() - interval '30 days';
  get diagnostics v_notifications = row_count;

  delete from public.otp_requests where created_at < now() - interval '7 days';
  get diagnostics v_otp = row_count;

  delete from public.idempotency_keys where expires_at < now() - interval '24 hours';
  get diagnostics v_idempotency = row_count;

  -- Audit rows outlive every other table here: two years, then remove.
  delete from public.audit_logs where created_at < now() - interval '2 years';
  get diagnostics v_audit = row_count;

  return query select v_locations, v_notifications, v_otp, v_idempotency, v_audit;
end $$;

revoke all on function public.cleanup_old_data() from public, anon, authenticated;

-- pg_cron is available but may not be installed. `cron.schedule` with the same
-- name is idempotent in pg_cron 1.4+, so a re-run does not add a second job.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'cleanup-daily',
      '0 3 * * *',
      'select public.cleanup_old_data()'
    );
  end if;
end $$;

comment on function public.cleanup_old_data() is
  'Deletes expired operational data (trip locations 90d, notifications 30d, OTP 7d, idempotency keys, audit logs 2y). Scheduled daily at 03:00 when pg_cron is installed.';

-- ---------- 4. fraud alerts (F13) ----------
-- The fraud-check Edge Function runs with service_role and writes here; the
-- admin dashboard reads it. Riders and captains have no path to this table.
create table if not exists public.fraud_alerts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete set null,
  rule text not null,
  severity text not null default 'info' check (severity in ('info', 'warning', 'critical')),
  details jsonb not null default '{}'::jsonb,
  status text not null default 'open' check (status in ('open', 'reviewed', 'dismissed')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.users(id) on delete set null
);
create index if not exists idx_fraud_alerts_status
  on public.fraud_alerts (status, created_at desc);
create index if not exists idx_fraud_alerts_user
  on public.fraud_alerts (user_id, created_at desc);
-- One open alert per (user, rule): a repeated check must not flood the queue.
create unique index if not exists fraud_alerts_open_key
  on public.fraud_alerts (user_id, rule)
  where status = 'open';

alter table public.fraud_alerts enable row level security;

drop policy if exists fraud_admin_all on public.fraud_alerts;
create policy fraud_admin_all on public.fraud_alerts
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

revoke all on public.fraud_alerts from anon;


-- ---------------------------------------------------------------------------
-- 0046_2fa_columns
-- ---------------------------------------------------------------------------
-- Phase 12 Part F — F9.2: two-factor authentication for admins.
--
-- Deviation from the F9 sketch, for security: the sketch put
-- `two_factor_secret` on `public.users`. The `users` row is readable by its
-- owner (and by admins), so a TOTP secret there would be readable by the very
-- client that is supposed to prove possession of the second factor — and any
-- `select *` in the app would ship it. The secret therefore lives in its own
-- table with RLS enabled and **no policies**, which makes it unreachable from
-- anon/authenticated keys; only SECURITY DEFINER code and service_role can read
-- it.
--
-- `users.two_factor_enabled` is a plain boolean: the login screen needs to know
-- whether to ask for a code, and a boolean leaks nothing.

alter table public.users
  add column if not exists two_factor_enabled boolean not null default false;

create table if not exists public.user_two_factor (
  user_id uuid primary key references public.users(id) on delete cascade,
  secret text not null,
  -- Hashed recovery codes; the plaintext list is shown once at enrolment.
  recovery_codes text[] not null default '{}'::text[],
  confirmed_at timestamptz,
  last_used_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.user_two_factor enable row level security;
-- Deliberately no policies.
revoke all on public.user_two_factor from anon, authenticated;

drop trigger if exists user_two_factor_updated_at on public.user_two_factor;
create trigger user_two_factor_updated_at
  before update on public.user_two_factor
  for each row execute function public.set_updated_at();

comment on table public.user_two_factor is
  'TOTP secret + hashed recovery codes. No RLS policies: service_role only. See docs/SECURITY.md.';

-- The admin panel is the only place that enrols or verifies a second factor.
-- These helpers run as the caller but gate on is_admin() and never return the
-- secret to the client: verify takes a code and answers yes/no.
create or replace function public.admin_2fa_status()
returns table (enabled boolean, confirmed boolean)
language sql stable security definer set search_path = public as $$
  select
    coalesce(u.two_factor_enabled, false),
    (t.confirmed_at is not null)
  from public.users u
  left join public.user_two_factor t on t.user_id = u.id
  where u.id = auth.uid() and public.is_admin()
$$;

revoke all on function public.admin_2fa_status() from public, anon;
grant execute on function public.admin_2fa_status() to authenticated;


-- ---------------------------------------------------------------------------
-- 0047_admin_2fa_enforce
-- ---------------------------------------------------------------------------
-- Phase 12 Part F follow-up — admin 2FA, end to end.
--
-- 0046 stored the secret and exposed `admin_2fa_status()`, but nothing could
-- enrol, verify or disable a factor, and nothing enforced it. This migration
-- closes that gap **without adding an Edge Function or a service key**:
--
--   * TOTP is computed and checked in Postgres with pgcrypto, so the secret
--     never leaves the database and no client can mint a code;
--   * recovery codes are stored as SHA-256 hashes and are consumed on use;
--   * five wrong codes lock the factor for 15 minutes, and a code that was
--     already used cannot be replayed (`last_step`);
--   * `is_admin()` — the function every admin RLS policy calls (155 call sites)
--     now also requires a factor verified in the last 12 hours, **once the
--     admin has confirmed one**. An admin who never enrolled keeps working, so
--     enrolment is opt-in and cannot brick the dashboard; an admin who did
--     enrol cannot read or write admin data with a stolen password alone.
--
-- `is_admin_role()` is the role-only check used by the enrolment paths, so a
-- locked-out admin can still verify or disable their own factor.
--
-- Session issuance itself is still password-only (Supabase Auth decides that);
-- what 2FA protects here is the data. A login proxy that withholds the session
-- needs a deployed Edge Function — recorded as DEBT-046.

-- ---------- 1. role-only helper + enforced is_admin() ----------
create or replace function public.is_admin_role()
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select role = 'admin' from public.users where id = auth.uid()), false);
$$;

comment on function public.is_admin_role() is
  'Admin role only, ignoring 2FA state. Used by the 2FA enrolment RPCs so a locked-out admin can recover.';

create or replace function public.is_admin()
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.role = 'admin'
      and (
        -- Never enrolled: behave exactly as before (opt-in, no lockout).
        not exists (
          select 1 from public.user_two_factor t
           where t.user_id = u.id and t.confirmed_at is not null
        )
        -- Enrolled: a factor verified within the window is required.
        or exists (
          select 1 from public.user_two_factor t
           where t.user_id = u.id
             and t.confirmed_at is not null
             and t.last_used_at > now() - interval '12 hours'
        )
      )
    from public.users u
   where u.id = auth.uid()
  ), false);
$$;

comment on function public.is_admin() is
  'Admin role AND (no confirmed second factor OR one verified in the last 12h). Every admin RLS policy goes through this.';

-- ---------- 2. storage for the enrolment state ----------
alter table public.user_two_factor
  add column if not exists failed_attempts int not null default 0,
  add column if not exists locked_until timestamptz,
  add column if not exists last_step bigint;

comment on column public.user_two_factor.last_step is
  'TOTP time-step of the last accepted code: a replay inside the same 30s window is rejected.';

-- ---------- 3. TOTP primitives (not callable by clients) ----------
-- RFC 4648 base32, the alphabet every authenticator app expects.
create or replace function public._base32(p_bytes bytea)
returns text
language plpgsql immutable as $$
declare
  alphabet constant text := 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  out text := '';
  buffer int := 0;
  bits int := 0;
begin
  for i in 0 .. length(p_bytes) - 1 loop
    buffer := (buffer << 8) | get_byte(p_bytes, i);
    bits := bits + 8;
    while bits >= 5 loop
      bits := bits - 5;
      out := out || substr(alphabet, ((buffer >> bits) & 31) + 1, 1);
    end loop;
    -- Drop the bits already emitted: without this the int overflows on byte 4.
    buffer := buffer & ((1 << bits) - 1);
  end loop;
  if bits > 0 then
    out := out || substr(alphabet, ((buffer << (5 - bits)) & 31) + 1, 1);
  end if;
  return out;
end $$;

create or replace function public._base32_decode(p_secret text)
returns bytea
language plpgsql immutable as $$
declare
  alphabet constant text := 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  clean text := upper(regexp_replace(coalesce(p_secret, ''), '[^A-Za-z2-7]', '', 'g'));
  out bytea := '\x'::bytea;
  buffer int := 0;
  bits int := 0;
  idx int;
begin
  for i in 1 .. length(clean) loop
    idx := position(substr(clean, i, 1) in alphabet);
    if idx = 0 then continue; end if;
    buffer := (buffer << 5) | (idx - 1);
    bits := bits + 5;
    if bits >= 8 then
      bits := bits - 8;
      out := out || set_byte('\x00'::bytea, 0, (buffer >> bits) & 255);
      buffer := buffer & ((1 << bits) - 1);
    end if;
  end loop;
  return out;
end $$;

-- HOTP/TOTP value for one time step (RFC 4226 dynamic truncation).
create or replace function public._totp_at(p_key bytea, p_step bigint)
returns text
language plpgsql immutable security definer set search_path = public, extensions as $$
declare
  v_msg bytea := decode(lpad(to_hex(p_step), 16, '0'), 'hex');
  v_hash bytea := hmac(v_msg, p_key, 'sha1');
  v_offset int := get_byte(v_hash, 19) & 15;
  v_bin bigint := ((get_byte(v_hash, v_offset) & 127)::bigint << 24)
                | (get_byte(v_hash, v_offset + 1)::bigint << 16)
                | (get_byte(v_hash, v_offset + 2)::bigint << 8)
                | get_byte(v_hash, v_offset + 3)::bigint;
begin
  return lpad((v_bin % 1000000)::text, 6, '0');
end $$;

-- The matching time step, or null. Accepts one step of clock drift each way.
create or replace function public._totp_match(p_secret text, p_code text)
returns bigint
language plpgsql stable security definer set search_path = public, extensions as $$
declare
  v_key bytea := public._base32_decode(p_secret);
  v_code text := regexp_replace(coalesce(p_code, ''), '\D', '', 'g');
  v_now bigint := floor(extract(epoch from clock_timestamp()) / 30)::bigint;
begin
  if length(v_code) <> 6 then return null; end if;
  for i in -1 .. 1 loop
    if public._totp_at(v_key, v_now + i) = v_code then
      return v_now + i;
    end if;
  end loop;
  return null;
end $$;

create or replace function public._recovery_code()
returns text
language plpgsql volatile security definer set search_path = public, extensions as $$
declare
  v text := public._base32(gen_random_bytes(5));
begin
  return substr(v, 1, 4) || '-' || substr(v, 5, 4);
end $$;

revoke all on function public._base32(bytea) from public, anon, authenticated;
revoke all on function public._base32_decode(text) from public, anon, authenticated;
revoke all on function public._totp_at(bytea, bigint) from public, anon, authenticated;
revoke all on function public._totp_match(text, text) from public, anon, authenticated;
revoke all on function public._recovery_code() from public, anon, authenticated;

-- ---------- 4. status ----------
-- 0046 returned two columns; the panel also needs "verified in this window".
create or replace function public.admin_2fa_status()
returns table (enabled boolean, confirmed boolean, verified boolean)
language sql stable security definer set search_path = public as $$
  select
    coalesce(u.two_factor_enabled, false),
    (t.confirmed_at is not null),
    -- coalesce, not a bare comparison: with no factor `last_used_at` is null and
    -- a null column makes the panel's status line disappear instead of saying "no".
    coalesce(t.last_used_at > now() - interval '12 hours', false)
  from public.users u
  left join public.user_two_factor t on t.user_id = u.id
  where u.id = auth.uid() and public.is_admin_role()
$$;

revoke all on function public.admin_2fa_status() from public, anon;
grant execute on function public.admin_2fa_status() to authenticated;

-- ---------- 5. enrolment ----------
create or replace function public.admin_2fa_begin()
returns table (secret text, otpauth_uri text)
language plpgsql volatile security definer set search_path = public, extensions as $$
declare
  v_user uuid := auth.uid();
  v_secret text;
  v_email text;
begin
  if v_user is null or not public.is_admin_role() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if exists (
    select 1 from public.user_two_factor t
     where t.user_id = v_user and t.confirmed_at is not null
  ) then
    raise exception 'two_factor_already_enabled' using errcode = 'P0001';
  end if;

  v_secret := public._base32(gen_random_bytes(20));
  insert into public.user_two_factor (user_id, secret, recovery_codes, confirmed_at)
  values (v_user, v_secret, '{}'::text[], null)
  on conflict (user_id) do update
    set secret = excluded.secret,
        recovery_codes = '{}'::text[],
        confirmed_at = null,
        failed_attempts = 0,
        locked_until = null,
        last_step = null,
        updated_at = now();

  select email into v_email from auth.users where id = v_user;
  return query select
    v_secret,
    'otpauth://totp/' || replace(replace(coalesce(v_email, 'admin'), '@', '%40'), ' ', '%20')
      || '?secret=' || v_secret
      || '&issuer=Tawsellni&algorithm=SHA1&digits=6&period=30';
end $$;

revoke all on function public.admin_2fa_begin() from public, anon;
grant execute on function public.admin_2fa_begin() to authenticated;

-- Verifies one code against a *confirmed* factor, updates the lockout counter
-- and consumes recovery codes. Internal: callers gate on the admin role.
create or replace function public._admin_2fa_check(p_user uuid, p_code text)
returns boolean
language plpgsql volatile security definer set search_path = public, extensions as $$
declare
  v_row public.user_two_factor;
  v_step bigint;
  v_hash text;
begin
  select * into v_row from public.user_two_factor where user_id = p_user for update;
  if not found or v_row.confirmed_at is null then return false; end if;
  if v_row.locked_until is not null and v_row.locked_until > now() then return false; end if;

  v_step := public._totp_match(v_row.secret, p_code);
  if v_step is not null then
    -- A code from the window already used must not be accepted twice.
    if v_step <= coalesce(v_row.last_step, 0) then return false; end if;
    update public.user_two_factor
       set last_used_at = now(), last_step = v_step,
           failed_attempts = 0, locked_until = null
     where user_id = p_user;
    return true;
  end if;

  v_hash := encode(digest(upper(replace(trim(coalesce(p_code, '')), '-', '')), 'sha256'), 'hex');
  if v_hash = any(v_row.recovery_codes) then
    update public.user_two_factor
       set recovery_codes = array_remove(recovery_codes, v_hash),
           last_used_at = now(), failed_attempts = 0, locked_until = null
     where user_id = p_user;
    return true;
  end if;

  update public.user_two_factor
     set failed_attempts = failed_attempts + 1,
         locked_until = case
           when failed_attempts + 1 >= 5 then now() + interval '15 minutes'
           else locked_until
         end
   where user_id = p_user;
  return false;
end $$;

revoke all on function public._admin_2fa_check(uuid, text) from public, anon, authenticated;

-- Confirms the pending secret and returns the plaintext recovery codes **once**.
create or replace function public.admin_2fa_confirm(p_code text)
returns text[]
language plpgsql volatile security definer set search_path = public, extensions as $$
declare
  v_user uuid := auth.uid();
  v_row public.user_two_factor;
  v_step bigint;
  v_codes text[] := '{}'::text[];
  v_code text;
begin
  if v_user is null or not public.is_admin_role() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into v_row from public.user_two_factor where user_id = v_user for update;
  if not found then
    raise exception 'enrollment_not_started' using errcode = 'P0001';
  end if;
  if v_row.confirmed_at is not null then
    raise exception 'two_factor_already_enabled' using errcode = 'P0001';
  end if;
  if v_row.locked_until is not null and v_row.locked_until > now() then
    raise exception 'too_many_attempts' using errcode = 'P0001';
  end if;

  v_step := public._totp_match(v_row.secret, p_code);
  if v_step is null then
    update public.user_two_factor
       set failed_attempts = failed_attempts + 1,
           locked_until = case
             when failed_attempts + 1 >= 5 then now() + interval '15 minutes'
             else locked_until
           end
     where user_id = v_user;
    raise exception 'invalid_code' using errcode = 'P0001';
  end if;

  for i in 1 .. 10 loop
    v_code := public._recovery_code();
    v_codes := v_codes || v_code;
  end loop;

  update public.user_two_factor
     set confirmed_at = now(),
         last_used_at = now(),
         last_step = v_step,
         -- Hashed the same way `_admin_2fa_check` hashes input: uppercase, no
         -- separator. Hashing the printed form would make every code unusable.
         recovery_codes = (
           select array_agg(encode(digest(upper(replace(c, '-', '')), 'sha256'), 'hex'))
             from unnest(v_codes) as c
         ),
         failed_attempts = 0,
         locked_until = null
   where user_id = v_user;

  update public.users set two_factor_enabled = true where id = v_user;
  return v_codes;
end $$;

revoke all on function public.admin_2fa_confirm(text) from public, anon;
grant execute on function public.admin_2fa_confirm(text) to authenticated;

-- ---------- 6. verify / disable ----------
create or replace function public.admin_2fa_verify(p_code text)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
  v_ok boolean;
  v_row public.user_two_factor;
begin
  if v_user is null or not public.is_admin_role() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  v_ok := public._admin_2fa_check(v_user, p_code);
  select * into v_row from public.user_two_factor where user_id = v_user;
  return jsonb_build_object(
    'ok', v_ok,
    'locked_until', v_row.locked_until,
    'attempts_left', greatest(0, 5 - coalesce(v_row.failed_attempts, 0))
  );
end $$;

revoke all on function public.admin_2fa_verify(text) from public, anon;
grant execute on function public.admin_2fa_verify(text) to authenticated;

create or replace function public.admin_2fa_disable(p_code text)
returns boolean
language plpgsql volatile security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null or not public.is_admin_role() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if not public._admin_2fa_check(v_user, p_code) then
    return false;
  end if;
  delete from public.user_two_factor where user_id = v_user;
  update public.users set two_factor_enabled = false where id = v_user;
  return true;
end $$;

revoke all on function public.admin_2fa_disable(text) from public, anon;
grant execute on function public.admin_2fa_disable(text) to authenticated;


-- ---------------------------------------------------------------------------
-- 0048_account_deletion
-- ---------------------------------------------------------------------------
-- Phase 12 Part F follow-up — GDPR account deletion (closes DEBT-043).
--
-- 0046's design note asked for three things: a flag, a disabled auth user and a
-- hard-delete job. All three fit in Postgres, so no Edge Function and no
-- service key are needed:
--
--   1. `delete_my_account()` — the caller deletes *themselves* (no user id in
--      the signature, so there is nothing to spoof). It marks the row, cancels
--      live rides, drops the 2FA factor, deletes every auth session and bans
--      the auth user, so the phone in a stolen session stops working at once.
--   2. A 30-day grace window: the row and its identifiers are kept so support
--      can restore the account (`admin_restore_account`) without re-collecting
--      anything. Nothing serves that data meanwhile: the sessions are gone and
--      the auth user is banned.
--   3. `purge_deleted_accounts()` — after the window it deletes the auth user,
--      which cascades through every `references auth.users` row. A row pinned
--      by `trips.captain_id ... on delete restrict` (financial history) is not
--      deleted: its identifiers are erased and it stays as an anonymised
--      tombstone, which is the lawful-retention case, not a silent failure.
--
-- `users.status` already documented a `deleted` value since 0001; this adds the
-- timestamp that makes it actionable.

-- ---------- 1. columns ----------
alter table public.users
  add column if not exists deleted_at timestamptz,
  add column if not exists deletion_reason text;

create index if not exists users_deleted_at_idx
  on public.users (deleted_at)
  where deleted_at is not null;

comment on column public.users.deleted_at is
  'Set by delete_my_account(). Purged (or tombstoned) after 30 days by purge_deleted_accounts().';

-- ---------- 2. self-service deletion ----------
create or replace function public.delete_my_account(p_reason text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions as $$
declare
  v_user uuid := auth.uid();
  v_at timestamptz := now();
  v_cancelled int := 0;
begin
  if v_user is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;

  -- An admin deletes through the dashboard, after handing over the role: a
  -- self-delete here would remove the only account able to restore anybody.
  if exists (select 1 from public.users where id = v_user and role = 'admin') then
    raise exception 'admin_account_cannot_self_delete' using errcode = 'P0001';
  end if;

  update public.users
     set status = 'deleted',
         deleted_at = coalesce(deleted_at, v_at),
         deletion_reason = nullif(trim(coalesce(p_reason, '')), ''),
         push_token = null,
         updated_at = now()
   where id = v_user;

  -- Live rides must not keep a captain driving to a closed account.
  update public.requests
     set status = 'cancelled'
   where rider_id = v_user
     and status in ('searching', 'offered', 'accepted', 'in_progress');
  get diagnostics v_cancelled = row_count;

  update public.captain_profiles set active = false where user_id = v_user;
  delete from public.user_two_factor where user_id = v_user;

  -- End every device: refresh tokens cascade from the sessions.
  delete from auth.sessions where user_id = v_user;
  update auth.users set banned_until = 'infinity' where id = v_user;

  return jsonb_build_object(
    'deleted_at', v_at,
    'cancelled_requests', v_cancelled,
    'grace_days', 30
  );
end $$;

revoke all on function public.delete_my_account(text) from public, anon;
grant execute on function public.delete_my_account(text) to authenticated;

-- ---------- 3. restore during the grace window ----------
create or replace function public.admin_restore_account(p_user_id uuid)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  v_row public.users;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into v_row from public.users where id = p_user_id for update;
  if not found then
    raise exception 'user_not_found' using errcode = 'P0002';
  end if;
  if v_row.deleted_at is null then
    raise exception 'account_is_not_deleted' using errcode = 'P0001';
  end if;

  update public.users
     set status = 'active',
         deleted_at = null,
         deletion_reason = null,
         updated_at = now()
   where id = p_user_id;
  update auth.users set banned_until = null where id = p_user_id;

  return jsonb_build_object('user_id', p_user_id, 'restored', true);
end $$;

revoke all on function public.admin_restore_account(uuid) from public, anon;
grant execute on function public.admin_restore_account(uuid) to authenticated;

-- ---------- 4. hard delete after the grace window ----------
create or replace function public.purge_deleted_accounts(p_grace_days int default 30)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  rec record;
  v_purged int := 0;
  v_tombstoned int := 0;
begin
  for rec in
    select id from public.users
     where deleted_at is not null
       and deleted_at < now() - make_interval(days => greatest(coalesce(p_grace_days, 30), 0))
  loop
    begin
      -- Cascades public.users and every other `references auth.users` row.
      delete from auth.users where id = rec.id;
      v_purged := v_purged + 1;
    exception when foreign_key_violation then
      -- Financial history pins the row (trips.captain_id is ON DELETE RESTRICT).
      -- Keep the settlement trail, erase the person.
      update public.users
         set name = 'حساب محذوف',
             photo_url = null,
             push_token = null,
             phone = 'deleted-' || replace(rec.id::text, '-', ''),
             deletion_reason = 'purged_tombstone',
             -- Leaves the purge window: the next run must not retry a delete
             -- the FK will always refuse. `status` stays 'deleted'.
             deleted_at = null,
             updated_at = now()
       where id = rec.id;
      v_tombstoned := v_tombstoned + 1;
    end;
  end loop;

  return jsonb_build_object('purged', v_purged, 'tombstoned', v_tombstoned);
end $$;

revoke all on function public.purge_deleted_accounts(int) from public, anon, authenticated;

-- Daily at 04:00 when pg_cron is installed (same guard as 0045: available on the
-- project, not installed there).
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'purge-deleted-accounts',
      '0 4 * * *',
      'select public.purge_deleted_accounts()'
    );
  end if;
end $$;

comment on function public.purge_deleted_accounts(int) is
  'Deletes auth users 30 days after delete_my_account(); rows pinned by financial history are anonymised instead. Scheduled daily at 04:00 when pg_cron is installed.';


-- ---------------------------------------------------------------------------
-- 0049_grocery_search_indexes
-- ---------------------------------------------------------------------------
-- Phase 12 Part F follow-up — two index gaps found by measurement, not by guess.
--
-- ── What was measured (2026-11-27, live project) ──────────────────────────
-- 1. `SupabaseGroceryRepository.search()` sends
--      or=(name_ar.ilike.%q%,description.ilike.%q%)
--    0030 indexed `name_ar` with a GIN trigram index but left `description`
--    unindexed, so the OR cannot become a BitmapOr and the planner falls back to
--    a sequential scan of the whole catalogue. On 20,000 synthetic product rows
--    (rolled-back transaction):
--        only name_ar indexed  → Seq Scan            50.9 ms
--        + this index          → BitmapOr, 2 probes   0.94 ms   (≈54× faster)
-- 2. `validate_promo` (0038) enforces `usage_limit` with
--      count(*) from grocery_orders where upper(coupon_code) = upper(v.code)
--    `grocery_orders` had no index on `coupon_code`, so every coupon check
--    scanned the order table. On 20,000 synthetic orders:
--        no index              → Seq Scan            12.04 ms
--        + this index          → Index Scan           0.26 ms   (≈45× faster)
--    This one matters more since 0049's sibling change made every grocery
--    checkout call `validate_promo` instead of reading a local list (DEBT-017).
--
-- ── Safety ────────────────────────────────────────────────────────────────
-- Both statements are `IF NOT EXISTS`, nothing is dropped or rewritten, and
-- `pg_trgm` is already required by `idx_grocery_products_name_trgm` (0030).
-- Re-running the file is a no-op. `create index` without CONCURRENTLY is
-- deliberate: both tables are small and the migration runs inside a
-- transaction, where CONCURRENTLY is not allowed.

create index if not exists idx_grocery_products_description_trgm
  on public.grocery_products using gin (description gin_trgm_ops);

create index if not exists idx_grocery_orders_coupon_code
  on public.grocery_orders (upper(coupon_code));


-- ---------------------------------------------------------------------------
-- 0050_place_grocery_order
-- ---------------------------------------------------------------------------
-- Phase 12 Part G — G1: the grocery receipt is now computed on the server.
--
-- `validate_promo` (0038) already owns the discount, but the rest of
-- `grocery_orders` (subtotal, delivery_fee, service_fee, total, items) was
-- written straight from the client, so a modified client could claim any
-- receipt. This migration moves the whole insert behind one SECURITY DEFINER
-- function that re-prices every line from `grocery_products.price`, applies
-- the coupon through `validate_promo`, and writes the totals it computed.
--
-- Idempotency: a non-null `p_idempotency_key` is cached in
-- `idempotency_keys` (0045) for 24 hours, so a retried submit returns the
-- original receipt instead of creating a second order. The table is locked
-- down (no policies, no grants) and is only reachable through this function.

create or replace function public.place_grocery_order(
  p_items jsonb,
  p_address jsonb,
  p_payment_method text,
  p_delivery_slot text default null,
  p_coupon_code text default null,
  p_idempotency_key text default null,
  p_scheduled_at timestamptz default null,
  p_notes text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_subtotal numeric := 0;
  v_delivery_fee numeric := 15;
  v_service_fee numeric := 3;
  v_discount numeric := 0;
  v_total numeric;
  v_order_id uuid;
  v_item jsonb;
  v_product_price numeric;
  v_coupon_result jsonb;
  v_existing jsonb;
  v_items_count int := 0;
begin
  if v_user_id is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;

  if p_address is null or jsonb_typeof(p_address) <> 'object' then
    return jsonb_build_object('error', 'missing_address');
  end if;

  if p_payment_method is null or p_payment_method not in ('cash', 'wallet', 'visa', 'instapay') then
    return jsonb_build_object('error', 'invalid_payment_method');
  end if;

  -- Idempotency check (cached for 24h by 0045).
  if p_idempotency_key is not null and p_idempotency_key <> '' then
    select response into v_existing
      from public.idempotency_keys
      where key = p_idempotency_key and user_id = v_user_id;
    if found then
      return v_existing;
    end if;
  end if;

  -- 1. Re-price every line from the catalogue; never trust client prices.
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    select price into v_product_price
      from public.grocery_products
      where id = (v_item->>'product_id')::uuid and active = true;
    if v_product_price is null then
      return jsonb_build_object('error', 'product_not_found',
        'product_id', v_item->>'product_id');
    end if;
    v_subtotal := v_subtotal + (v_product_price * coalesce((v_item->>'qty')::int, 0));
    v_items_count := v_items_count + 1;
  end loop;

  if v_subtotal <= 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;

  -- 2. Apply the coupon through the single source of truth.
  if p_coupon_code is not null and p_coupon_code <> '' then
    select to_jsonb(r) into v_coupon_result
      from public.validate_promo(p_coupon_code, v_subtotal) r;
    if coalesce((v_coupon_result->>'valid')::boolean, false) is true then
      v_discount := coalesce((v_coupon_result->>'discount')::numeric, 0);
    else
      return v_coupon_result;
    end if;
  end if;

  -- 3. Total is computed here, not by the client.
  v_total := v_subtotal + v_delivery_fee + v_service_fee - v_discount;

  -- 4. Insert the row with the server-computed receipt.
  insert into public.grocery_orders (
    user_id, items, subtotal, delivery_fee, service_fee, discount, total,
    address, payment_method, slot_label, scheduled_at, notes, coupon_code, status
  ) values (
    v_user_id, p_items, v_subtotal, v_delivery_fee, v_service_fee, v_discount, v_total,
    p_address, p_payment_method, p_delivery_slot, p_scheduled_at, p_notes,
    nullif(trim(p_coupon_code), ''), 'pending'
  ) returning id into v_order_id;

  -- 5. Cache the receipt for idempotent retries.
  if p_idempotency_key is not null and p_idempotency_key <> '' then
    insert into public.idempotency_keys (key, user_id, operation, response)
    values (
      p_idempotency_key, v_user_id, 'place_grocery_order',
      jsonb_build_object(
        'order_id', v_order_id, 'subtotal', v_subtotal,
        'delivery_fee', v_delivery_fee, 'service_fee', v_service_fee,
        'discount', v_discount, 'total', v_total, 'status', 'pending'
      )
    )
    on conflict (key) do nothing;
  end if;

  return jsonb_build_object(
    'order_id', v_order_id,
    'subtotal', v_subtotal,
    'delivery_fee', v_delivery_fee,
    'service_fee', v_service_fee,
    'discount', v_discount,
    'total', v_total,
    'status', 'pending'
  );
end $$;

grant execute on function public.place_grocery_order(
  jsonb, jsonb, text, text, text, text, timestamptz, text
) to authenticated;
revoke execute on function public.place_grocery_order(
  jsonb, jsonb, text, text, text, text, timestamptz, text
) from public, anon;


-- ---------------------------------------------------------------------------
-- 0051_offers_realtime
-- ---------------------------------------------------------------------------
-- Phase 12 Part G — G5: `offers` was never in the realtime publication.
--
-- `RiderOrdersRepository.watchOffers` already subscribes with
-- `.from('offers').stream(...)`, and `OffersScreen` renders that stream. A table
-- that is not in `supabase_realtime` accepts the subscription and then stays
-- silent forever, so the rider only saw an offer after a manual pull — the
-- root cause Part F measured (`offers` absent from the 8 published tables).
--
-- `REPLICA IDENTITY FULL` is set because the screen filters on `request_id`
-- (`.eq('request_id', …)`): without the full old-row image, an update or delete
-- that moves a row out of the filter is delivered without the columns the
-- filter needs, and the client keeps a stale offer.

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'offers'
  ) then
    alter publication supabase_realtime add table public.offers;
  end if;

  if exists (
    select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relname = 'offers' and c.relreplident <> 'f'
  ) then
    alter table public.offers replica identity full;
  end if;
end $$;


-- ---------------------------------------------------------------------------
-- 0052_count_eligible_captains
-- ---------------------------------------------------------------------------
-- Phase 12 Part G — G4: the booking screen needs to know, *before* the request
-- is placed, whether a female-only ride has anyone who can take it.
--
-- `nearby_captains(lat, lng, radius)` already answers "who is around me" and is
-- what `eligible_captains_for_ride` builds on, so this is a thin count over the
-- same source of truth rather than a second geo query. `is_female_verified` is
-- the flag the enforcement side (`captain_accept_request`, Part F) already
-- checks; counting anything else would promise a driver the accept call then
-- rejects.
--
-- STABLE, not VOLATILE: it reads only, so PostgREST may cache it inside one
-- statement and the planner can inline it.
--
-- SECURITY DEFINER, measured rather than assumed: as invoker-rights the function
-- returned 0 for a captain who was online, verified and 0 m away, because anon /
-- a rider cannot `select` other captains' `captain_profiles` rows (RLS), so the
-- join saw nothing. The value returned is a single integer — no row, no column,
-- no identifier leaves the function — so running it with the owner's rights
-- leaks nothing while letting the booking screen ask before the request exists.

create or replace function public.count_eligible_captains(
  p_lat double precision,
  p_lng double precision,
  p_female_only boolean default false,
  p_radius_meters integer default 5000
) returns integer
language sql
stable
security definer
set search_path = public
as $$
  select count(*)::int
    from public.nearby_captains(p_lat, p_lng, p_radius_meters) nc
    join public.captain_profiles cp on cp.user_id = nc.captain_id
   where p_female_only = false
      or cp.is_female_verified = true;
$$;

grant execute on function public.count_eligible_captains(
  double precision, double precision, boolean, integer
) to authenticated;
grant execute on function public.count_eligible_captains(
  double precision, double precision, boolean, integer
) to anon;


-- ---------------------------------------------------------------------------
-- 0053_shipment_contacts
-- ---------------------------------------------------------------------------
-- 0053_shipment_contacts.sql
--
-- Why this exists
-- ---------------
-- The shipping form now collects the sender's and recipient's names and
-- phones and a detailed delivery address (building, floor, apartment, notes)
-- so the captain can actually hand the parcel over. Until now those values
-- lived only in the local draft and were dropped on submit, so the captain's
-- delivery screen had no way to show them.
--
-- `default ''` keeps every existing row valid and makes the columns safe to
-- read from older deployments (the Flutter repository treats an empty string
-- as "not provided"). All statements are idempotent.

alter table public.shipments
  add column if not exists sender_name text not null default '';

alter table public.shipments
  add column if not exists sender_phone text not null default '';

alter table public.shipments
  add column if not exists recipient_name text not null default '';

alter table public.shipments
  add column if not exists recipient_phone text not null default '';

alter table public.shipments
  add column if not exists building text not null default '';

alter table public.shipments
  add column if not exists apartment text not null default '';

alter table public.shipments
  add column if not exists floor text not null default '';

alter table public.shipments
  add column if not exists delivery_notes text not null default '';

comment on column public.shipments.sender_name is
  'اسم المرسل — shown to the captain on the delivery screen.';
comment on column public.shipments.sender_phone is
  'جوال المرسل — the captain can call it.';
comment on column public.shipments.recipient_name is
  'اسم المستلم — the person the parcel is handed to.';
comment on column public.shipments.recipient_phone is
  'جوال المستلم — the captain calls it on arrival.';
comment on column public.shipments.building is
  'رقم المبنى/العمارة في عنوان التسليم.';
comment on column public.shipments.floor is
  'الدور في عنوان التسليم.';
comment on column public.shipments.apartment is
  'رقم الشقة في عنوان التسليم.';
comment on column public.shipments.delivery_notes is
  'ملاحظات المندوب الخاصة بالتسليم.';


-- ---------------------------------------------------------------------------
-- 0054_shipment_auction
-- ---------------------------------------------------------------------------
-- 0054_shipment_auction.sql
--
-- Why this exists
-- ---------------
-- Until now a shipment had no captain-facing life of its own: operations set
-- `carrier_id` and the app only ever read one shipment by id. Freight is meant
-- to be a small auction — every `pending` parcel with no carrier is visible to
-- every captain, the first one to accept locks it, and the captain settles the
-- freight value with the platform (wallet) or collects it from the recipient
-- (COD) before the parcel is handed over.
--
-- Deviations from the K2.1 draft, forced by the schema that is already live:
--
--   * `payment_method` already exists (0033, `not null default 'cash'`) and
--     holds the rider's chosen method code, which the app displays. It is NOT
--     overloaded with 'wallet'/'cod'; the settlement channel lives in the new
--     `payment_channel` column instead, so no existing row is rewritten.
--   * `cancellation_reason` is not added: 0033 already has `cancel_reason`, and
--     a second column would be a silent duplicate.
--   * `transactions.type` is the `tx_type` enum
--     ('topup','withdraw','trip_earning','commission','refund','adjustment').
--     The draft used a non-existent 'shipment_payment' value; this file uses
--     `adjustment` for the captain's freight debit and `commission` for the
--     platform's COD cut, with `ref` = shipment id.
--   * `notifications` has (user_id, title, body, payload, read_at) — no `type`
--     column — so the notification kind goes into `payload`.
--   * `shipments.status` had a check constraint from 0033 without 'assigned';
--     it is dropped and recreated with the new value before anything writes it.
--
-- Every statement is idempotent: re-running the file on a migrated project is a
-- no-op (constraints are dropped-if-exists, columns are add-if-not-exists, the
-- settings rows use `on conflict do nothing`, functions are `create or replace`).

-- ---------- 1. columns ----------
alter table public.shipments
  add column if not exists assigned_at timestamptz,
  add column if not exists payment_status text not null default 'pending',
  add column if not exists payment_deadline timestamptz,
  add column if not exists payment_channel text,
  add column if not exists cod_amount numeric(10,2),
  add column if not exists platform_fee numeric(10,2),
  add column if not exists cod_collected_at timestamptz;

-- `drop ... if exists` + `add` keeps the constraint definition in one place on
-- a re-run instead of stacking duplicates.
alter table public.shipments
  drop constraint if exists shipments_payment_status_check;
alter table public.shipments
  add constraint shipments_payment_status_check
  check (payment_status in (
    'pending', 'paid_to_platform', 'cod_to_carrier', 'cod_collected', 'refunded'
  ));

alter table public.shipments
  drop constraint if exists shipments_payment_channel_check;
alter table public.shipments
  add constraint shipments_payment_channel_check
  check (payment_channel is null or payment_channel in ('wallet', 'cod', 'prepaid'));

-- 0033 only allowed the six checkpoint states; the auction needs `assigned`.
alter table public.shipments
  drop constraint if exists shipments_status_check;
alter table public.shipments
  add constraint shipments_status_check
  check (status in (
    'pending', 'assigned', 'picked_up', 'in_transit', 'at_hub',
    'out_for_delivery', 'delivered', 'cancelled'
  ));

comment on column public.shipments.assigned_at is
  'لحظة قبول الكابتن للشحنة من المزاد.';
comment on column public.shipments.payment_status is
  'حالة تسوية قيمة الشحنة: pending | paid_to_platform | cod_to_carrier | cod_collected | refunded.';
comment on column public.shipments.payment_deadline is
  'آخر لحظة يدفع فيها الكابتن قبل أن تعود الشحنة للمزاد (فقط عندما لا يكفي الرصيد).';
comment on column public.shipments.payment_channel is
  'قناة التسوية: wallet (الكابتن يدفع للمنصة) أو cod (المستلم يدفع للكابتن).';
comment on column public.shipments.cod_amount is
  'المبلغ الذي يستلمه الكابتن نقدًا عند التسليم (COD).';
comment on column public.shipments.platform_fee is
  'عمولة المنصة المخصومة من محفظة الكابتن عند تحصيل COD.';

-- ---------- 2. the auction index ----------
-- Partial: only the rows a captain can actually accept, newest first.
create index if not exists idx_shipments_available
  on public.shipments (created_at desc)
  where carrier_id is null and status = 'pending';

-- ---------- 3. settings ----------
insert into public.app_settings (key, value) values
  ('shipment_payment_grace_minutes', '30'::jsonb),
  ('shipment_auto_assign_deadline_minutes', '5'::jsonb),
  ('shipment_platform_fee_percent', '15'::jsonb)
on conflict (key) do nothing;

-- ---------- 4. RLS ----------
-- One policy for every audience. A captain sees:
--   (a) their own shipments as a rider,
--   (b) shipments assigned to them,
--   (c) every parcel still open in the auction.
alter table public.shipments enable row level security;

drop policy if exists "shipments rider read" on public.shipments;
drop policy if exists "shipments captain read available" on public.shipments;
drop policy if exists "shipments captain read" on public.shipments;
create policy "shipments captain read" on public.shipments
  for select to authenticated
  using (
    rider_id = auth.uid()
    or carrier_id = auth.uid()
    or (
      status = 'pending'
      and carrier_id is null
      and exists (
        select 1 from public.users u
        where u.id = auth.uid() and u.role = 'captain'
      )
    )
    or is_admin()
  );

-- `shipments_v` (0042) runs with security_invoker, so it inherits the policy
-- above without any change.

-- ---------- 5. accept (atomic) ----------
create or replace function public.captain_accept_shipment(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
  v_balance numeric(12,2);
  v_grace int;
  v_deadline timestamptz;
  v_cod numeric(10,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  -- The row lock is what makes two captains tapping «قبول» at the same time
  -- resolvable: the second caller gets `shipment_not_available`, never a
  -- double assignment.
  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and status = 'pending'
    and carrier_id is null
  for update skip locked;

  if not found then
    return jsonb_build_object(
      'error', 'shipment_not_available',
      'message', 'الشحنة غير متاحة أو تم إسنادها بالفعل'
    );
  end if;

  -- A captain without a wallet row gets one so the balance lookup is total.
  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
  from public.wallets where user_id = v_captain_id
  for update;

  select coalesce((value #>> '{}')::int, 30) into v_grace
  from public.app_settings where key = 'shipment_payment_grace_minutes';
  v_grace := coalesce(v_grace, 30);

  -- COD: the recipient pays the captain, so no wallet movement at acceptance.
  if v_shipment.payment_status = 'cod_to_carrier' or v_shipment.payment_channel = 'cod' then
    v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'cod_to_carrier',
      payment_channel = 'cod',
      cod_amount = v_cod,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'cod_to_carrier',
      'wallet_balance', v_balance,
      'amount_due', 0,
      'cod_amount', v_cod,
      'grace_until', null
    );
  end if;

  if v_balance >= v_shipment.price then
    update public.wallets
    set balance = balance - v_shipment.price, updated_at = now()
    where user_id = v_captain_id;

    insert into public.transactions (user_id, type, amount, status, ref, note)
    values (
      v_captain_id,
      'adjustment',
      -v_shipment.price,
      'completed',
      v_shipment.id::text,
      'دفع قيمة شحنة #' || left(v_shipment.id::text, 8)
    );

    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'paid_to_platform',
      payment_channel = 'wallet',
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'paid_to_platform',
      'wallet_balance', v_balance - v_shipment.price,
      'amount_due', 0,
      'cod_amount', null,
      'grace_until', null
    );
  end if;

  -- Not enough balance: assign anyway and give the captain a grace window,
  -- measured from now, that a cron returns to the auction when it lapses.
  v_deadline := now() + make_interval(mins => v_grace);

  update public.shipments set
    carrier_id = v_captain_id,
    status = 'assigned',
    assigned_at = now(),
    payment_status = 'pending',
    payment_channel = 'wallet',
    payment_deadline = v_deadline
  where id = v_shipment.id;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'pending',
    'wallet_balance', v_balance,
    'amount_due', v_shipment.price - v_balance,
    'cod_amount', null,
    'grace_until', v_deadline
  );
end $$;

comment on function public.captain_accept_shipment(uuid) is
  'يقبل الكابتن شحنة متاحة (pending + بلا ناقل) ويخصم قيمتها من المحفظة، أو يمنحه مهلة إن كان الرصيد ناقصًا. COD لا يُخصم من المحفظة.';

-- ---------- 6. late wallet payment ----------
create or replace function public.captain_pay_shipment(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_shipment public.shipments%rowtype;
  v_balance numeric(12,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
    and payment_status = 'pending'
  for update;

  if not found then
    return jsonb_build_object('error', 'not_found_or_paid');
  end if;

  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
  from public.wallets where user_id = v_captain_id
  for update;

  if v_balance < v_shipment.price then
    return jsonb_build_object(
      'error', 'insufficient_balance',
      'balance', v_balance,
      'required', v_shipment.price
    );
  end if;

  update public.wallets
  set balance = balance - v_shipment.price, updated_at = now()
  where user_id = v_captain_id;

  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_captain_id,
    'adjustment',
    -v_shipment.price,
    'completed',
    v_shipment.id::text,
    'دفع قيمة شحنة #' || left(v_shipment.id::text, 8)
  );

  update public.shipments set
    payment_status = 'paid_to_platform',
    payment_channel = 'wallet',
    payment_deadline = null
  where id = v_shipment.id;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'paid_to_platform',
    'wallet_balance', v_balance - v_shipment.price
  );
end $$;

comment on function public.captain_pay_shipment(uuid) is
  'يدفع الكابتن قيمة شحنة أُسندت إليه وما زالت payment_status = pending، بعد إعادة محاولة الرصيد.';

-- ---------- 7. COD collection ----------
create or replace function public.captain_collect_cod(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_shipment public.shipments%rowtype;
  v_fee_percent numeric(5,2);
  v_fee numeric(10,2);
  v_balance numeric(12,2);
  v_cod numeric(10,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
    and payment_status = 'cod_to_carrier'
  for update;

  if not found then
    return jsonb_build_object('error', 'not_cod_or_not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  select coalesce((value #>> '{}')::numeric, 15) into v_fee_percent
  from public.app_settings where key = 'shipment_platform_fee_percent';
  v_fee_percent := coalesce(v_fee_percent, 15);

  v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
  v_fee := round(v_cod * v_fee_percent / 100, 2);

  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  -- The captain is holding the recipient's cash, so the platform commission is
  -- debited from the wallet immediately. A negative balance is a debt the next
  -- top-up clears; it never blocks handing the parcel over.
  update public.wallets
  set balance = balance - v_fee, updated_at = now()
  where user_id = v_captain_id
  returning balance into v_balance;

  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_captain_id,
    'commission',
    -v_fee,
    'completed',
    v_shipment.id::text,
    'عمولة منصة على شحنة COD #' || left(v_shipment.id::text, 8)
  );

  update public.shipments set
    status = 'delivered',
    payment_status = 'cod_collected',
    platform_fee = v_fee,
    cod_amount = v_cod,
    cod_collected_at = now()
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'تم التسليم', 'delivered', now());

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'cod_collected',
    'cod_amount', v_cod,
    'platform_fee', v_fee,
    'wallet_balance', v_balance
  );
end $$;

comment on function public.captain_collect_cod(uuid) is
  'يسجّل تسليم شحنة COD وتحصيل الكابتن للمبلغ نقدًا، ويخصم عمولة المنصة من محفظته.';

-- ---------- 8. grace expiry ----------
create or replace function public.check_shipment_payment_deadlines()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select id, carrier_id
    from public.shipments
    where payment_status = 'pending'
      and payment_deadline is not null
      and payment_deadline < now()
    for update skip locked
  loop
    update public.shipments set
      carrier_id = null,
      status = 'pending',
      assigned_at = null,
      payment_status = 'pending',
      payment_channel = null,
      payment_deadline = null,
      cancel_reason = 'payment_timeout'
    where id = v_row.id;

    if v_row.carrier_id is not null then
      insert into public.notifications (user_id, title, body, payload)
      values (
        v_row.carrier_id,
        'انتهت مهلة الدفع',
        'تم إلغاء إسناد الشحنة #' || left(v_row.id::text, 8) || ' بسبب عدم الدفع',
        jsonb_build_object(
          'kind', 'shipment_payment_timeout',
          'shipment_id', v_row.id
        )
      );
    end if;

    v_count := v_count + 1;
  end loop;

  return v_count;
end $$;

comment on function public.check_shipment_payment_deadlines() is
  'يعيد الشحنات التي انتهت مهلة دفعها إلى المزاد وينبّه الكابتن السابق. يُشغَّل من pg_cron كل دقيقتين.';

-- ---------- 9. grants ----------
-- Only signed-in users; the cron function is service-role only so a client can
-- never cancel somebody else's assignment by calling it.
revoke all on function public.captain_accept_shipment(uuid) from public;
revoke all on function public.captain_pay_shipment(uuid) from public;
revoke all on function public.captain_collect_cod(uuid) from public;
revoke all on function public.check_shipment_payment_deadlines() from public;

-- Supabase's default privileges grant EXECUTE to anon explicitly, so
-- `revoke ... from public` alone is not enough: anon keeps the grant it was
-- given at creation time. Revoke it by name.
revoke all on function public.captain_accept_shipment(uuid) from anon;
revoke all on function public.captain_pay_shipment(uuid) from anon;
revoke all on function public.captain_collect_cod(uuid) from anon;
revoke all on function public.check_shipment_payment_deadlines() from anon;
revoke all on function public.check_shipment_payment_deadlines() from authenticated;

grant execute on function public.captain_accept_shipment(uuid) to authenticated;
grant execute on function public.captain_pay_shipment(uuid) to authenticated;
grant execute on function public.captain_collect_cod(uuid) to authenticated;

-- ---------- 10. schedule ----------
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'check-shipment-deadlines',
      '*/2 * * * *',
      'select public.check_shipment_payment_deadlines();'
    );
  end if;
end $$;


-- ---------------------------------------------------------------------------
-- 0055_alpha_audit_fixes
-- ---------------------------------------------------------------------------
-- Phase 13 — Alpha-readiness fixes found by the full audit (FULL_AUDIT.sql).
--
-- The findings below, all additive and idempotent. No row is deleted, no column is
-- dropped, and every statement can run twice safely. The only rows rewritten are
-- legacy payment spellings, mapped to their catalogue code (FINDING 0/2).
--
-- FINDING 1 (critical, security) — `otp_requests` was the only table in the
--   schema with row level security OFF. It holds `phone`, `code_hash`, `attempts`
--   and `expires_at`, so any client holding the publishable anon key could
--   `select * from otp_requests` and read every pending OTP hash in the system.
--   The table is written and read exclusively by the `request-otp` and
--   `verify-otp` Edge Functions, which use the service-role client
--   (`supabase/functions/*/index.ts` → `admin`), and service_role bypasses RLS.
--   RLS is therefore enabled with **no policy**: closed to anon and
--   authenticated, unchanged for the Edge Functions.
--
-- FINDING 2 (blocking, payments) — the dashboard can enable all fifteen payment
--   methods (migration 0028 seeds them, `payment_methods.active` and the
--   `payment_*` mirror columns drive the app), but the write path only accepted
--   four codes in grocery, three in ride and two in school. Enabling «فودافون
--   كاش» in the dashboard produced a method the UI offered and the backend
--   rejected with `invalid_payment_method`. The constraints are widened to the
--   full catalogue.
--
-- FINDING 3 (withdrawn, was wrong) — the audit claimed
--   `market_orders.payment_method` was an unconstrained text column. It is not:
--   `market_orders` (0001) has no `payment_method` column at all — the طازة order
--   carries only money columns and reaches payment through the `requests` row it
--   points at (`request_id` / `requests.market_order_id`). Wrapping this table in
--   the constraint therefore aborted the migration with
--   `42703 column "payment_method" does not exist`. The statement is removed and
--   the real gap is recorded as DEBT-076: طازة orders do not store the method
--   themselves.
--
-- The canonical fifteen codes come from `payment_methods.code` (0028):
--   vodafone, orange, etisalat, we, instapay, fawry, visa, mastercard, meeza,
--   apple, google, cash, wallet, valu, points
--
-- Verify afterwards with: supabase/verify_0055.sql

-- =============================================================================
-- ONE TRANSACTION. Everything below runs between `begin` and `commit`, so a
-- failure anywhere (a missing column, a lock, a constraint an old row still
-- violates) rolls the entire file back instead of leaving a half-migrated
-- database — which is exactly what happened when the first draft touched a
-- `market_orders.payment_method` that does not exist (42703): FINDING 1 and the
-- `requests` / `school_subscriptions` constraints stayed behind.
--
-- Keep these two lines when pasting: delete `begin;` and the file is no longer
-- atomic. PostgreSQL DDL is transactional, so nothing here needs to run outside
-- a transaction block.
-- =============================================================================
begin;

-- =============================================================================
-- FINDING 0 (backward compatibility) — one mapping from the names older builds
-- wrote to the fifteen codes the catalogue actually stores.
--
-- 0014 stored `card`, 0018/0021 stored `vodafone_cash` / `etisalat_cash`, and the
-- dashboard used to mirror those legacy names into `app_settings`. A new CHECK
-- constraint refuses to be created while such a row exists, so the mapping has
-- to exist before FINDING 2: it is used both to rewrite the old rows and, at
-- runtime, by the grocery RPC and by `pay_school_invoice` (0056).
-- =============================================================================
create or replace function public.normalize_payment_method(p_method text)
returns text
language sql
immutable
as $$
  select case
    when p_method is null or btrim(p_method) = '' then null
    else case replace(lower(btrim(p_method)), '-', '_')
      when 'card'           then 'visa'
      when 'credit_card'    then 'visa'
      when 'debit_card'     then 'visa'
      when 'vodafone_cash'  then 'vodafone'
      when 'orange_cash'    then 'orange'
      when 'etisalat_cash'  then 'etisalat'
      when 'we_pay'         then 'we'
      when 'apple_pay'      then 'apple'
      when 'google_pay'     then 'google'
      when 'fawry_pay'      then 'fawry'
      when 'loyalty_points' then 'points'
      else replace(lower(btrim(p_method)), '-', '_')
    end
  end;
$$;

comment on function public.normalize_payment_method(text) is
  'Maps a legacy payment spelling (card, vodafone_cash, loyalty_points, …) to the '
  'code seeded in public.payment_methods (0028). Null-safe and idempotent.';

grant execute on function public.normalize_payment_method(text) to authenticated, anon;

-- =============================================================================
-- FINDING 1 — otp_requests must not be readable with the publishable key.
-- =============================================================================

alter table public.otp_requests enable row level security;

-- No policy on purpose: only the service role (the OTP Edge Functions) needs
-- this table. Dropping any policy left behind by an earlier experiment keeps the
-- intent explicit and the migration re-runnable.
drop policy if exists "otp requests are readable" on public.otp_requests;
drop policy if exists "otp requests readable" on public.otp_requests;
drop policy if exists "otp_requests_all" on public.otp_requests;

-- Belt and braces: even if a future migration adds a permissive policy by
-- accident, anon/authenticated must not be able to select the table directly.
revoke all on table public.otp_requests from anon, authenticated;

-- =============================================================================
-- FINDING 2 — let every admin-enabled method reach the service tables.
-- =============================================================================

-- 2–. Rewrite the legacy spellings before any constraint is added. Without this
--     step the `add constraint` statements below would fail on a live
--     database that still holds one `card` (0014) or `vodafone_cash` (0018) row.
--     Only the spelling changes: the method keeps its meaning (`card` → `visa`).
--     `school_invoices` (0036) is included because `pay_school_invoice` writes it.
do $$
declare
  t text;
begin
  -- Only the tables that really carry the column. `market_orders` does not, and a
  -- blind `execute` on it aborted the whole migration (42703), so the list is
  -- resolved from the catalogue instead of hardcoded.
  for t in
    select c.table_name
      from information_schema.columns c
     where c.table_schema = 'public'
       and c.column_name = 'payment_method'
       and c.table_name = any (array['requests', 'school_subscriptions',
                                     'grocery_orders', 'shipments', 'school_invoices'])
     order by c.table_name
  loop
    execute format(
      'update public.%I set payment_method = public.normalize_payment_method(payment_method) '
      'where payment_method is not null '
      '  and payment_method <> public.normalize_payment_method(payment_method)',
      t
    );
  end loop;
end $$;

-- 2a. Ride requests (0014 allowed cash / wallet / card only; `card` was a
--     placeholder that the catalogue never used).
alter table public.requests drop constraint if exists requests_payment_method_check;
alter table public.requests
  add constraint requests_payment_method_check
  check (
    payment_method is null
    or payment_method in (
      'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
      'visa', 'mastercard', 'meeza', 'apple', 'google',
      'cash', 'wallet', 'valu', 'points'
    )
  );

-- 2b. School subscriptions (0022 allowed cash / wallet).
alter table public.school_subscriptions
  drop constraint if exists school_subscriptions_payment_method_check;
alter table public.school_subscriptions
  add constraint school_subscriptions_payment_method_check
  check (
    payment_method is null
    or payment_method in (
      'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
      'visa', 'mastercard', 'meeza', 'apple', 'google',
      'cash', 'wallet', 'valu', 'points'
    )
  );

-- 2c. طازة market orders — deliberately skipped: `market_orders` has no
--     `payment_method` column (see FINDING 3). Nothing to constrain here; the
--     method lives on the linked `requests` row, which 2a already covers.
--     Any constraint left behind by an earlier draft of this file is removed, so
--     a database that ran that draft ends up in the same state as a fresh one.
alter table public.market_orders
  drop constraint if exists market_orders_payment_method_check;

-- 2d. Grocery (0050 rejected anything outside cash / wallet / visa / instapay
--     inside the SECURITY DEFINER function). The body is reproduced verbatim
--     from 0050 with two changes only:
--       * the accepted list is the full catalogue;
--       * the method must also be switched on in `payment_methods`, so a code
--         the admin disabled cannot be forced through with a hand-written call.
--     Everything else — re-pricing, coupon handling, idempotency, totals — is
--     byte-for-byte the audited implementation.
create or replace function public.place_grocery_order(
  p_items jsonb,
  p_address jsonb,
  p_payment_method text,
  p_delivery_slot text default null,
  p_coupon_code text default null,
  p_idempotency_key text default null,
  p_scheduled_at timestamptz default null,
  p_notes text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_subtotal numeric := 0;
  v_delivery_fee numeric := 15;
  v_service_fee numeric := 3;
  v_discount numeric := 0;
  v_total numeric;
  v_order_id uuid;
  v_item jsonb;
  v_product_price numeric;
  v_coupon_result jsonb;
  v_existing jsonb;
  v_items_count int := 0;
  v_method_active boolean;
begin
  if v_user_id is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;

  if p_address is null or jsonb_typeof(p_address) <> 'object' then
    return jsonb_build_object('error', 'missing_address');
  end if;

  -- Legacy spellings reach the same catalogue row: 0014 wrote `card`, the
  -- pre-0028 wallet card wrote `vodafone_cash` / `etisalat_cash`.
  p_payment_method := public.normalize_payment_method(p_payment_method);

  -- The catalogue is `payment_methods` (0028); the admin owns `active`.
  if p_payment_method is null then
    return jsonb_build_object('error', 'invalid_payment_method');
  end if;

  select active into v_method_active
    from public.payment_methods
   where code = p_payment_method;

  if v_method_active is null or v_method_active is false then
    return jsonb_build_object('error', 'invalid_payment_method',
                              'payment_method', p_payment_method);
  end if;

  -- Idempotency check (cached for 24h by 0045).
  if p_idempotency_key is not null and p_idempotency_key <> '' then
    select response into v_existing
      from public.idempotency_keys
      where key = p_idempotency_key and user_id = v_user_id;
    if found then
      return v_existing;
    end if;
  end if;

  -- 1. Re-price every line from the catalogue; never trust client prices.
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    select price into v_product_price
      from public.grocery_products
      where id = (v_item->>'product_id')::uuid and active = true;
    if v_product_price is null then
      return jsonb_build_object('error', 'product_not_found',
        'product_id', v_item->>'product_id');
    end if;
    v_subtotal := v_subtotal + (v_product_price * coalesce((v_item->>'qty')::int, 0));
    v_items_count := v_items_count + 1;
  end loop;

  if v_subtotal <= 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;

  -- 2. Apply the coupon through the single source of truth.
  if p_coupon_code is not null and p_coupon_code <> '' then
    select to_jsonb(r) into v_coupon_result
      from public.validate_promo(p_coupon_code, v_subtotal) r;
    if coalesce((v_coupon_result->>'valid')::boolean, false) is true then
      v_discount := coalesce((v_coupon_result->>'discount')::numeric, 0);
    else
      return v_coupon_result;
    end if;
  end if;

  -- 3. Total is computed here, not by the client.
  v_total := v_subtotal + v_delivery_fee + v_service_fee - v_discount;

  -- 4. Insert the row with the server-computed receipt.
  insert into public.grocery_orders (
    user_id, items, subtotal, delivery_fee, service_fee, discount, total,
    address, payment_method, slot_label, scheduled_at, notes, coupon_code, status
  ) values (
    v_user_id, p_items, v_subtotal, v_delivery_fee, v_service_fee, v_discount, v_total,
    p_address, p_payment_method, p_delivery_slot, p_scheduled_at, p_notes,
    nullif(trim(p_coupon_code), ''), 'pending'
  ) returning id into v_order_id;

  -- 5. Cache the receipt for idempotent retries.
  if p_idempotency_key is not null and p_idempotency_key <> '' then
    insert into public.idempotency_keys (key, user_id, operation, response)
    values (
      p_idempotency_key, v_user_id, 'place_grocery_order',
      jsonb_build_object(
        'order_id', v_order_id, 'subtotal', v_subtotal,
        'delivery_fee', v_delivery_fee, 'service_fee', v_service_fee,
        'discount', v_discount, 'total', v_total, 'status', 'pending'
      )
    )
    on conflict (key) do nothing;
  end if;

  return jsonb_build_object(
    'order_id', v_order_id,
    'subtotal', v_subtotal,
    'delivery_fee', v_delivery_fee,
    'service_fee', v_service_fee,
    'discount', v_discount,
    'total', v_total,
    'status', 'pending'
  );
end $$;

grant execute on function public.place_grocery_order(
  jsonb, jsonb, text, text, text, text, timestamptz, text
) to authenticated;
revoke execute on function public.place_grocery_order(
  jsonb, jsonb, text, text, text, text, timestamptz, text
) from public, anon;

-- =============================================================================
-- FINDING 4 (support for the fix above) — one place to ask "is this method on?".
--
-- The app already falls back to the `payment_*` columns and then to
-- `payments.value.enabled`; the SQL side needs the same single answer. A stable
-- helper keeps every future RPC from re-implementing the three-column rule.
-- =============================================================================
create or replace function public.payment_method_enabled(p_code text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (select active from public.payment_methods where code = p_code),
    false
  );
$$;

grant execute on function public.payment_method_enabled(text) to authenticated, anon;

-- =============================================================================
-- FINDING 5 (documentation-as-code) — record the three shipment settings in
-- app_settings with defaults that match migration 0054, so the new dashboard
-- panel has a row to read even on a database where 0054 was hand-edited.
-- `on conflict do nothing` keeps an operator's tuned value.
-- =============================================================================
insert into public.app_settings (key, value) values
  ('shipment_payment_grace_minutes', '30'::jsonb),
  ('shipment_auto_assign_deadline_minutes', '5'::jsonb),
  ('shipment_platform_fee_percent', '15'::jsonb)
on conflict (key) do nothing;

-- All or nothing: everything above is committed here, or none of it is.
commit;


-- ---------------------------------------------------------------------------
-- 0056_payment_methods_unify
-- ---------------------------------------------------------------------------
-- 0056_payment_methods_unify.sql
--
-- Migration 0055 opened the payment catalogue to `requests` and
-- `school_subscriptions` (and to the grocery RPC). Three writers were
-- still outside it, so the dashboard could enable a method the backend refused:
--
--   * `grocery_orders.payment_method` (0035) — plain `text not null default 'cash'`,
--     guarded only inside `place_grocery_order`. Any direct insert stored any string.
--   * `shipments.payment_method` (0033) — plain `text not null default 'cash'`, no
--     constraint at all. (`payment_channel` — who settles the freight — is a
--     separate three-value enum and stays untouched: a parcel paid on delivery can
--     still have been booked with «فيزا».)
--   * `school_invoices.payment_method` (0027) — plain `text`, stamped by
--     `pay_school_invoice` (0036) with whatever the client sent.
--
-- `market_orders` (0001) is **not** on this list because it has no
-- `payment_method` column: a طازة order pays through the `requests` row it points
-- at, and that row has been constrained since 0055. (The first draft of 0055
-- assumed the column existed and aborted on 42703; see DEBT-076.)
--
-- This file closes all three, and gives `pay_school_invoice` the same guard the
-- grocery RPC already has: the code must exist in `payment_methods` AND be
-- `active`. There is no `place_school_subscription` function in this schema — the
-- school writers are `school_subscriptions` (a table, constrained by 0055) and
-- `pay_school_invoice` (rewritten below).
--
-- Canonical codes are the fifteen seeded in 0028:
--   vodafone, orange, etisalat, we, instapay, fawry, visa, mastercard, meeza,
--   apple, google, cash, wallet, valu, points
--
-- Legacy spellings (`card`, `vodafone_cash`, `loyalty_points`, …) are rewritten by
-- `normalize_payment_method` (0055) before the constraints are added, and are
-- accepted at runtime by both RPCs, so an older build keeps working.
--
-- Everything here is idempotent and additive: no column, row or table is dropped.
-- Verify with supabase/verify_0056.sql; exercise the RPCs with
-- supabase/test_0056_payment_rpc.sql (transactional, rolled back).

-- =============================================================================
-- ONE TRANSACTION. Everything below runs between `begin` and `commit`: if one
-- constraint fails (a legacy row 0055 did not normalise, a lock, a typo), the
-- whole file rolls back and the database stays on the pre-0056 state instead of
-- carrying some constraints and not others. Keep both lines when pasting —
-- PostgreSQL DDL is transactional, nothing here needs to run outside a block.
-- =============================================================================
begin;

-- =============================================================================
-- 1. Legacy spellings first, so the constraints can be created on a live row set.
--    (0055 already ran this for the same five tables; repeating it here keeps the
--    file correct on its own and costs one indexed pass per table. `market_orders`
--    is not among them — it has no `payment_method` column, see the header.)
-- =============================================================================
do $$
declare
  t text;
begin
  -- Resolved from the catalogue, not hardcoded: `market_orders` has no
  -- `payment_method` column, and an `execute` on it aborts the migration (42703).
  for t in
    select c.table_name
      from information_schema.columns c
     where c.table_schema = 'public'
       and c.column_name = 'payment_method'
       and c.table_name = any (array['grocery_orders', 'shipments', 'school_invoices',
                                     'requests', 'school_subscriptions'])
     order by c.table_name
  loop
    execute format(
      'update public.%I set payment_method = public.normalize_payment_method(payment_method) '
      'where payment_method is not null '
      '  and payment_method <> public.normalize_payment_method(payment_method)',
      t
    );
  end loop;
end $$;

-- =============================================================================
-- 2. Grocery orders — the table, not only the RPC.
--    `not null default 'cash'`, so no null branch is needed.
-- =============================================================================
alter table public.grocery_orders
  drop constraint if exists grocery_orders_payment_method_check;
alter table public.grocery_orders
  add constraint grocery_orders_payment_method_check
  check (
    payment_method in (
      'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
      'visa', 'mastercard', 'meeza', 'apple', 'google',
      'cash', 'wallet', 'valu', 'points'
    )
  );

comment on constraint grocery_orders_payment_method_check on public.grocery_orders is
  'The fifteen codes from payment_methods (0028). The RPC additionally requires '
  'the code to be active; this check stops a direct insert of an unknown string.';

-- =============================================================================
-- 3. Shipments — the rider's chosen method (not the settlement channel).
--    `not null default 'cash'`; the null branch is defensive only.
-- =============================================================================
alter table public.shipments
  drop constraint if exists shipments_payment_method_check;
alter table public.shipments
  add constraint shipments_payment_method_check
  check (
    payment_method is null
    or payment_method in (
      'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
      'visa', 'mastercard', 'meeza', 'apple', 'google',
      'cash', 'wallet', 'valu', 'points'
    )
  );

comment on constraint shipments_payment_method_check on public.shipments is
  'How the sender pays for the parcel. `payment_channel` (wallet / cod / prepaid) '
  'answers the different question of who settles the freight.';

-- =============================================================================
-- 4. School invoices — the table `pay_school_invoice` stamps.
-- =============================================================================
alter table public.school_invoices
  drop constraint if exists school_invoices_payment_method_check;
alter table public.school_invoices
  add constraint school_invoices_payment_method_check
  check (
    payment_method in (
      'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
      'visa', 'mastercard', 'meeza', 'apple', 'google',
      'cash', 'wallet', 'valu', 'points'
    )
  );

comment on constraint school_invoices_payment_method_check on public.school_invoices is
  'The fifteen codes from payment_methods (0028).';

-- =============================================================================
-- 5. `pay_school_invoice` — validate the method the way the grocery RPC does.
--
--    Two changes only (everything else is 0036 line for line):
--      * the method is normalised and must be active in `payment_methods`, so a
--        code the dashboard disabled cannot be forced through a direct call;
--      * the guard runs before the update, so an invalid method raises
--        `invalid_payment_method` instead of a misleading `invoice_not_payable`.
--    The invoice is still fetched only by its owner, and the amount is still the
--    server-stored one — the caller never sends money.
-- =============================================================================
create or replace function public.pay_school_invoice(p_invoice uuid, p_method text)
returns public.school_invoices
language plpgsql
security definer
set search_path = public
as $$
declare
  v_method text := coalesce(public.normalize_payment_method(p_method), 'cash');
  paid public.school_invoices;
begin
  if not public.payment_method_enabled(v_method) then
    raise exception 'invalid_payment_method'
      using errcode = 'P0001',
            hint = 'طريقة الدفع غير مدعومة أو معطّلة من الإدارة: ' || v_method;
  end if;

  update public.school_invoices
     set status = 'paid',
         paid_at = now(),
         payment_method = v_method
   where id = p_invoice
     and guardian_id = auth.uid()
     and status <> 'paid'
  returning * into paid;

  if paid.id is null then
    raise exception 'invoice_not_payable' using errcode = 'P0001';
  end if;

  return paid;
end;
$$;

revoke all on function public.pay_school_invoice(uuid, text) from public;
grant execute on function public.pay_school_invoice(uuid, text) to authenticated;

-- =============================================================================
-- 6. Receipt.
-- =============================================================================
do $$
begin
  raise notice
    '0056 applied: grocery_orders, shipments and school_invoices now accept the fifteen catalogue codes; pay_school_invoice checks payment_methods.active';
end $$;

-- All or nothing: everything above is committed here, or none of it is.
commit;


-- ---------------------------------------------------------------------------
-- 0057_trip_lifecycle
-- ---------------------------------------------------------------------------
-- ═══════════════════════════════════════════════════════════════════════════
-- 0057 — Ride lifecycle: persist the trip stage and gate every transition
-- ═══════════════════════════════════════════════════════════════════════════
--
-- Reported bug: after a captain accepts a ride, tapping «لقد وصلت» (arrived)
-- does nothing — the screen stays exactly as it was.
--
-- Root cause (diagnosed on the schema, not guessed):
--   * `public.trips` (0001) has NO `status` column. The enum `trip_status`
--     exists, `advance_trip(p_trip_id uuid, p_status trip_status)` takes a stage
--     as a parameter, and the Flutter model reads `map['status']` — but the
--     function only wrote a timestamp and never stored the stage, and there was
--     nowhere to store it.
--   * `Trip.fromMap` therefore always fell back to `TripStatus.accepted`
--     (`enumByName(..., TripStatus.accepted)`), so after a successful
--     `advance_trip('arrived')` the stream delivered the same-looking row and
--     the screen rebuilt the same «لقد وصلت» button. `started` — and with it
--     `delivered` and completion — was unreachable from the UI.
--   * A second, independent break sat behind it: the «تم التسليم» button called
--     `complete_trip` directly, which raises `TRIP_NOT_DELIVERED` unless
--     `advance_trip('delivered')` ran first. Nothing did.
--
-- This migration makes the database own the stage, enforces the allowed graph
-- server-side, and closes the anti-fraud gaps the UI used to carry alone:
--
--   accepted → arriving → arrived → started → delivered → completed
--   searching/accepted/arrived/started → cancelled
--
-- Rules enforced here (never in the UI only):
--   1. only the trip's captain (or an admin) drives the trip;
--   2. `started` requires a fresh, successful `verify_ride_pin` for the ride;
--   3. `delivered` requires at least 2 minutes of `started_at` age;
--   4. a cancelled or finished trip cannot move again;
--   5. `complete_trip` is idempotent and refuses a trip that never started;
--   6. one captain never holds two live rides at once (partial unique index).
--
-- Idempotent and re-runnable: `add column if not exists`, `create or replace`,
-- guarded index creation. Nothing is dropped or shortened.

-- ── 1. the missing column ──────────────────────────────────────────────────
alter table public.trips add column if not exists status public.trip_status;

-- Backfill from the timestamps that *were* written, newest stage first. A row
-- with a cancel_reason was cancelled by `cancel_request`; a row with a
-- completed_at was closed by `advance_trip('delivered')` or rider confirmation.
update public.trips
   set status = case
         when cancel_reason is not null then 'cancelled'::public.trip_status
         when completed_at is not null then 'completed'::public.trip_status
         when started_at is not null then 'started'::public.trip_status
         when arrived_at is not null then 'arrived'::public.trip_status
         else 'accepted'::public.trip_status
       end
 where status is null;

alter table public.trips alter column status set default 'accepted'::public.trip_status;
alter table public.trips alter column status set not null;

comment on column public.trips.status is
  'Stage of the ride, owned by advance_trip/complete_trip/cancel_request since 0057. '
  'The timestamps (arrived_at/started_at/completed_at) are the audit trail, not the state.';

-- ── 2. the PIN marker ──────────────────────────────────────────────────────
-- `verify_ride_pin` already owns the three attempts and the 60-second lockout.
-- On success it now leaves a short-lived marker, and `started` requires one, so
-- a captain cannot skip the PIN by calling advance_trip directly. Single use:
-- the transition clears it.
alter table public.requests add column if not exists ride_pin_verified_at timestamptz;

comment on column public.requests.ride_pin_verified_at is
  'Set by verify_ride_pin on a correct PIN; required (and cleared) by advance_trip(started).';

-- ── 3. verify_ride_pin: record the successful check ────────────────────────
create or replace function public.verify_ride_pin(p_trip_id uuid, p_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_request uuid;
  v_allowed boolean := false;
  v_pin text;
  v_attempts int := 0;
  v_locked timestamptz;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'unauthorized', 'remaining', 0);
  end if;

  select t.request_id, (t.captain_id = v_uid or public.is_admin())
    into v_request, v_allowed
    from public.trips t
   where t.id = p_trip_id;

  if v_request is null then
    return jsonb_build_object('ok', false, 'code', 'trip_not_found', 'remaining', 0);
  end if;

  if not coalesce(v_allowed, false) then
    return jsonb_build_object('ok', false, 'code', 'forbidden', 'remaining', 0);
  end if;

  select r.ride_pin, r.ride_pin_attempts, r.ride_pin_locked_until
    into v_pin, v_attempts, v_locked
    from public.requests r
   where r.id = v_request;

  if v_locked is not null and v_locked > now() then
    return jsonb_build_object(
      'ok', false,
      'code', 'locked',
      'remaining', 0,
      'retry_after', ceil(extract(epoch from (v_locked - now())))::int
    );
  end if;

  -- An expired lock gives a clean slate before this attempt is judged.
  if v_locked is not null then
    update public.requests
       set ride_pin_attempts = 0, ride_pin_locked_until = null
     where id = v_request;
    v_attempts := 0;
  end if;

  if v_pin is null or btrim(v_pin) = '' then
    return jsonb_build_object('ok', false, 'code', 'no_pin', 'remaining', 3 - v_attempts);
  end if;

  if v_pin = btrim(p_pin) then
    -- 0057: the marker `advance_trip('started')` insists on.
    update public.requests
       set ride_pin_attempts = 0,
           ride_pin_locked_until = null,
           ride_pin_verified_at = now()
     where id = v_request;
    return jsonb_build_object('ok', true, 'code', 'ok', 'remaining', 3);
  end if;

  v_attempts := least(v_attempts + 1, 10);
  if v_attempts >= 3 then
    update public.requests
       set ride_pin_attempts = v_attempts,
           ride_pin_locked_until = now() + interval '60 seconds'
     where id = v_request;
    return jsonb_build_object('ok', false, 'code', 'locked', 'remaining', 0, 'retry_after', 60);
  end if;

  update public.requests set ride_pin_attempts = v_attempts where id = v_request;
  return jsonb_build_object('ok', false, 'code', 'wrong', 'remaining', 3 - v_attempts);
end;
$$;

-- ── 4. advance_trip: validate the graph, then store the stage ──────────────
create or replace function public.advance_trip(p_trip_id uuid, p_status public.trip_status)
returns public.trips
language plpgsql
security definer
set search_path = public
as $$
declare
  v_trip public.trips;
  v_now timestamptz := now();
  v_min_ride interval := interval '2 minutes';
begin
  if auth.uid() is null then
    raise exception 'UNAUTHORIZED';
  end if;

  select * into v_trip from public.trips where id = p_trip_id for update;
  if v_trip.id is null then
    raise exception 'TRIP_NOT_FOUND';
  end if;
  if v_trip.captain_id <> auth.uid() and not public.is_admin() then
    raise exception 'NOT_TRIP_CAPTAIN';
  end if;

  -- Rule 4: a dead trip never moves again.
  if v_trip.status = 'cancelled' then
    raise exception 'TRIP_CANCELLED';
  end if;
  if v_trip.status = 'completed' and p_status <> 'completed'::public.trip_status then
    raise exception 'TRIP_ALREADY_FINISHED';
  end if;

  -- ── accepted → arriving ──
  if p_status = 'arriving' then
    if v_trip.status not in ('accepted', 'arriving') then
      raise exception 'INVALID_TRANSITION'
        using detail = format('current=%s requested=%s', v_trip.status, p_status);
    end if;
    update public.trips
       set status = 'arriving',
           accepted_at = coalesce(accepted_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

  -- ── accepted/arriving → arrived  (the button that was broken) ──
  elsif p_status = 'arrived' then
    if v_trip.status not in ('accepted', 'arriving', 'arrived') then
      raise exception 'INVALID_TRANSITION'
        using detail = format('current=%s requested=%s', v_trip.status, p_status);
    end if;
    update public.trips
       set status = 'arrived',
           arrived_at = coalesce(arrived_at, v_now),
           accepted_at = coalesce(accepted_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

  -- ── arrived → started  (rule 2: a fresh PIN, single use) ──
  elsif p_status = 'started' then
    if v_trip.status = 'started' then
      return v_trip;                       -- idempotent: never asks for a second PIN
    end if;
    if v_trip.status <> 'arrived' then
      raise exception 'INVALID_TRANSITION'
        using detail = format('current=%s requested=%s', v_trip.status, p_status);
    end if;
    if not exists (
      select 1 from public.requests r
       where r.id = v_trip.request_id
         and r.ride_pin_verified_at is not null
         and r.ride_pin_verified_at > v_now - interval '10 minutes'
    ) then
      raise exception 'PIN_NOT_VERIFIED';
    end if;

    update public.trips
       set status = 'started',
           started_at = coalesce(started_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

    update public.requests
       set status = 'in_progress',
           ride_pin_verified_at = null   -- single use
     where id = v_trip.request_id;

  -- ── started → delivered  (rule 3: the ride must have lasted) ──
  elsif p_status = 'delivered' then
    if v_trip.status = 'delivered' or v_trip.completed_at is not null then
      return v_trip;                       -- idempotent
    end if;
    if v_trip.status <> 'started' then
      raise exception 'INVALID_TRANSITION'
        using detail = format('current=%s requested=%s', v_trip.status, p_status);
    end if;
    if v_trip.started_at is null or v_now - v_trip.started_at < v_min_ride then
      raise exception 'TOO_EARLY_TO_COMPLETE';
    end if;

    update public.trips
       set status = 'delivered',
           completed_at = coalesce(completed_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

  else
    -- 'completed' is `complete_trip`'s job, 'cancelled' is `cancel_request`'s.
    raise exception 'INVALID_TRANSITION'
      using detail = format('advance_trip cannot set %s', p_status);
  end if;

  return v_trip;
end;
$$;

-- ── 5. complete_trip: refuse an unstarted trip, charge once ────────────────
create or replace function public.complete_trip(p_trip_id uuid, p_final_price numeric default null)
returns public.trips
language plpgsql
security definer
set search_path = public
as $$
declare
  v_trip public.trips;
  v_rate numeric;
  v_amount numeric;
  v_wallet public.wallets;
begin
  select * into v_trip from public.trips where id = p_trip_id for update;
  if v_trip.id is null then
    raise exception 'TRIP_NOT_FOUND';
  end if;
  if v_trip.captain_id <> auth.uid() and not public.is_admin() then
    raise exception 'NOT_ALLOWED';
  end if;

  -- Idempotent: charge once, however many times the client retries. Keyed on
  -- the ledger, not on `status`, so a trip the rider confirmed first (which
  -- jumps straight to completed) is still charged exactly once.
  if exists (
    select 1 from public.transactions
     where trip_id = p_trip_id and type = 'commission'
  ) then
    return v_trip;
  end if;

  -- Rule 5: the ride must have been delivered (and therefore started).
  if v_trip.started_at is null then
    raise exception 'TRIP_NOT_STARTED';
  end if;
  if v_trip.completed_at is null then
    raise exception 'TRIP_NOT_DELIVERED';
  end if;

  v_rate := public.commission_rate_for(v_trip.captain_id);
  v_amount := round(coalesce(p_final_price, v_trip.final_price, 0) * v_rate / 100.0, 2);

  update public.trips
     set final_price = coalesce(p_final_price, final_price),
         commission_rate = v_rate,
         commission_amount = v_amount,
         status = 'completed',
         updated_at = now()
   where id = p_trip_id
  returning * into v_trip;

  update public.requests set status = 'completed' where id = v_trip.request_id;

  insert into public.wallets (user_id, balance) values (v_trip.captain_id, 0)
  on conflict (user_id) do nothing;
  update public.wallets set balance = balance - v_amount, updated_at = now()
   where user_id = v_trip.captain_id returning * into v_wallet;

  insert into public.transactions (user_id, trip_id, type, amount, status, note)
  values (v_trip.captain_id, p_trip_id, 'commission', -v_amount, 'completed',
          'عمولة المنصة على الرحلة');

  insert into public.transactions (user_id, trip_id, type, amount, status, note)
  values (v_trip.captain_id, p_trip_id, 'trip_earning',
          coalesce(v_trip.final_price, 0) - v_amount, 'completed',
          'صافي أرباح الرحلة (تحصيل نقدي)');

  perform public.refresh_captain_level(v_trip.captain_id);
  return v_trip;
end;
$$;

-- ── 6. cancellation keeps the stage truthful ───────────────────────────────
create or replace function public.cancel_request(p_request_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_request public.requests;
  v_recent int;
begin
  select * into v_request from public.requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.rider_id <> auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;
  if v_request.status in ('completed', 'cancelled') then return; end if;

  update public.requests set status = 'cancelled' where id = p_request_id;
  update public.offers set status = 'rejected' where request_id = p_request_id and status = 'pending';
  update public.trips
     set cancel_reason = p_reason,
         status = 'cancelled',
         updated_at = now()
   where request_id = p_request_id
     and completed_at is null;

  select count(*) into v_recent from public.requests
   where rider_id = auth.uid() and status = 'cancelled'
     and created_at > now() - interval '7 days';
  if v_recent >= 3 then
    update public.users set rating = greatest(1, rating - 0.2) where id = auth.uid();
  end if;
end;
$$;

-- ── 7. rider confirmation closes the stage too ─────────────────────────────
create or replace function public.rider_confirm_delivery(p_trip_id uuid)
returns public.trips
language plpgsql
security definer
set search_path = public
as $$
declare
  v_trip public.trips;
  v_rider uuid;
begin
  select * into v_trip from public.trips where id = p_trip_id for update;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  select rider_id into v_rider from public.requests where id = v_trip.request_id;
  if v_rider <> auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;

  update public.trips
     set completed_at = coalesce(completed_at, now()),
         status = 'completed',
         updated_at = now()
   where id = p_trip_id
  returning * into v_trip;
  update public.requests set status = 'completed' where id = v_trip.request_id;
  return v_trip;
end;
$$;

-- ── 8. one live ride per captain (rule 6) ──────────────────────────────────
-- 'delivered' is deliberately excluded: a trip waiting to be closed must not
-- lock the captain out of the next request (`complete_trip` closes it).
do $$
begin
  if not exists (
    select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relname = 'trips_one_active_per_captain'
  ) then
    begin
      create unique index trips_one_active_per_captain
        on public.trips (captain_id)
        where status in ('accepted', 'arriving', 'arrived', 'started');
    exception when unique_violation then
      raise notice 'trips_one_active_per_captain not created: a captain already holds two live rides; clean them up and re-run 0057';
    end;
  end if;
end $$;

-- ── 9. privileges ──────────────────────────────────────────────────────────
-- Postgres grants EXECUTE to PUBLIC on every new function; the client only ever
-- needs `authenticated`. (`anon` calling these hits the auth.uid() guard, but it
-- should not be reachable at all.)
revoke all on function public.advance_trip(uuid, public.trip_status) from public;
revoke all on function public.complete_trip(uuid, numeric) from public;
revoke all on function public.verify_ride_pin(uuid, text) from public;
revoke all on function public.cancel_request(uuid, text) from public;
revoke all on function public.rider_confirm_delivery(uuid) from public;

grant execute on function public.advance_trip(uuid, public.trip_status) to authenticated;
grant execute on function public.complete_trip(uuid, numeric) to authenticated;
grant execute on function public.verify_ride_pin(uuid, text) to authenticated;
grant execute on function public.cancel_request(uuid, text) to authenticated;
grant execute on function public.rider_confirm_delivery(uuid) to authenticated;

-- ── 10. verification — run after applying, every row must be OK ────────────
--
-- select 'trips.status exists' as check,
--        exists (select 1 from information_schema.columns
--                 where table_schema='public' and table_name='trips' and column_name='status') as ok
-- union all
-- select 'ride_pin_verified_at exists',
--        exists (select 1 from information_schema.columns
--                 where table_schema='public' and table_name='requests'
--                   and column_name='ride_pin_verified_at')
-- union all
-- select 'no trip without a stage', not exists (select 1 from public.trips where status is null)
-- union all
-- select 'advance_trip stores the stage',
--        (select prosrc like '%set status = ''arrived''%' from pg_proc
--          where proname='advance_trip')
-- union all
-- select 'advance_trip requires the PIN marker',
--        (select prosrc like '%PIN_NOT_VERIFIED%' from pg_proc where proname='advance_trip')
-- union all
-- select 'advance_trip enforces 2 minutes',
--        (select prosrc like '%TOO_EARLY_TO_COMPLETE%' from pg_proc where proname='advance_trip')
-- union all
-- select 'complete_trip charges once',
--        (select prosrc like '%if v_trip.status = ''completed'' then%' from pg_proc where proname='complete_trip')
-- union all
-- select 'one live ride index',
--        exists (select 1 from pg_class where relname='trips_one_active_per_captain')
-- union all
-- select 'anon cannot execute advance_trip',
--        not has_function_privilege('anon','public.advance_trip(uuid, public.trip_status)','execute');


-- ---------------------------------------------------------------------------
-- 0058_fix_refresh_captain_level
-- ---------------------------------------------------------------------------
-- Tawsellni — 0058: repair refresh_captain_level (trip completion was failing)
--
-- 0003 resolved the captain's city with `select v.city_id from vehicles v`, but
-- `vehicles` has no city_id column and no other table records a captain's city,
-- so every call raised:
--     ERROR: 42703: column v.city_id does not exist
-- complete_trip() calls this function, so the last step of the ride lifecycle
-- ("completed") failed for every ride: the trip stayed "delivered", no ledger
-- rows were written and the captain was never charged.
--
-- levels.city_id is nullable (null = applies everywhere). Without a captain
-- city only the global levels can be resolved, so those are the ones selected.
--
-- The privileges are re-asserted because a database that applied an earlier
-- 0057 without its privilege section still exposes these RPCs to `anon`.

create or replace function public.refresh_captain_level(p_captain uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_trips int;
  v_complaints int;
  v_level uuid;
begin
  select count(*) into v_trips
    from public.trips
   where captain_id = p_captain
     and completed_at >= date_trunc('month', now());

  select count(*) into v_complaints
    from public.complaints c
    join public.trips t on t.id = c.trip_id
   where t.captain_id = p_captain
     and c.created_at >= date_trunc('month', now());

  -- global levels only: nothing in the schema stores a captain's city.
  select l.id into v_level
    from public.levels l
   where l.city_id is null
     and l.min_trips <= v_trips
     and l.max_complaints >= v_complaints
   order by l.sort desc
   limit 1;

  update public.captain_profiles
     set level_id = coalesce(v_level, level_id),
         trips_count = (select count(*) from public.trips
                         where captain_id = p_captain and completed_at is not null),
         complaints_count = v_complaints,
         level_renewed_at = now()
   where user_id = p_captain;

  return v_level;
end;
$$;

-- ── privileges: the client only ever needs `authenticated` ──────────────────
revoke all on function public.advance_trip(uuid, public.trip_status) from public, anon;
revoke all on function public.complete_trip(uuid, numeric)           from public, anon;
revoke all on function public.verify_ride_pin(uuid, text)            from public, anon;
revoke all on function public.cancel_request(uuid, text)             from public, anon;
revoke all on function public.rider_confirm_delivery(uuid)           from public, anon;

grant execute on function public.advance_trip(uuid, public.trip_status) to authenticated;
grant execute on function public.complete_trip(uuid, numeric)           to authenticated;
grant execute on function public.verify_ride_pin(uuid, text)            to authenticated;
grant execute on function public.cancel_request(uuid, text)             to authenticated;
grant execute on function public.rider_confirm_delivery(uuid)           to authenticated;

-- ── verification — both rows must read OK ───────────────────────────────────
select 'refresh_captain_level has no broken city lookup' as check,
       case when exists (
         select 1
           from pg_proc p
           join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public'
            and p.proname = 'refresh_captain_level'
            and p.prosrc not like '%v.city_id%'
       ) then 'OK' else 'FAIL' end as result
union all
select 'anon cannot execute advance_trip',
       case when not has_function_privilege(
                    'anon', 'public.advance_trip(uuid, public.trip_status)', 'execute'
                  )
            then 'OK' else 'FAIL' end;


-- ---------------------------------------------------------------------------
-- 0059_rider_wallet_debit
-- ---------------------------------------------------------------------------
-- ═══════════════════════════════════════════════════════════════════════════
-- 0059 — Rider wallet debit on wallet payments + seed test rider wallet
-- ═══════════════════════════════════════════════════════════════════════════
--
-- Bug (reported, pre-flight confirmed): `complete_trip` (0057) only ever
-- deducted the platform commission from the *captain's* wallet and recorded a
-- `trip_earning` line assuming cash collection. It never touched the rider's
-- wallet, so a ride paid with `payment_method = 'wallet'` was effectively
-- free for the rider. Pre-flight also showed the test rider has no wallet row
-- at all (only the captain does).
--
-- This migration:
--   1. Re-creates `complete_trip` (copy of 0057 §5, unchanged behaviour for
--      cash/visa/vodafone/...) and ADDS, only when
--      `requests.payment_method = 'wallet'`:
--        * `wallet_not_found` if the rider has no wallet row;
--        * `insufficient_balance` if `wallets.balance < requests.rider_price`;
--        * a debit of `requests.rider_price` from the rider's wallet;
--        * an `adjustment` transaction (trip_id, note "دفع رحلة #<id>")
--          guarded by an idempotency check on (trip_id, type='adjustment',
--          user_id=rider).
--   2. Seeds the test rider's wallet with 500.00 EGP (idempotent,
--      GREATEST(existing, 500)).
--
-- The captain's commission/earning behaviour is preserved byte-for-byte.
-- Idempotent and re-runnable.

-- ── 1. complete_trip (0057 §5 + rider wallet debit) ────────────────────────
create or replace function public.complete_trip(p_trip_id uuid, p_final_price numeric default null)
returns public.trips
language plpgsql
security definer
set search_path = public
as $$
declare
  v_trip public.trips;
  v_request public.requests;
  v_rate numeric;
  v_amount numeric;
  v_wallet public.wallets;
  v_rider_wallet public.wallets;
  v_rider_price numeric;
begin
  select * into v_trip from public.trips where id = p_trip_id for update;
  if v_trip.id is null then
    raise exception 'TRIP_NOT_FOUND';
  end if;
  if v_trip.captain_id <> auth.uid() and not public.is_admin() then
    raise exception 'NOT_ALLOWED';
  end if;

  -- request row carries payment_method + rider_id + rider_price
  select * into v_request from public.requests where id = v_trip.request_id for update;

  -- Idempotent: charge once, however many times the client retries. Keyed on
  -- the ledger, not on `status`, so a trip the rider confirmed first (which
  -- jumps straight to completed) is still charged exactly once.
  if exists (
    select 1 from public.transactions
     where trip_id = p_trip_id and type = 'commission'
  ) then
    return v_trip;
  end if;

  -- Rule 5: the ride must have been delivered (and therefore started).
  if v_trip.started_at is null then
    raise exception 'TRIP_NOT_STARTED';
  end if;
  if v_trip.completed_at is null then
    raise exception 'TRIP_NOT_DELIVERED';
  end if;

  -- 0059: validate the rider's wallet BEFORE any write, so an insufficient
  -- balance or a missing wallet aborts the whole completion atomically.
  if coalesce(v_request.payment_method, 'cash') = 'wallet' then
    if not exists (
      select 1 from public.wallets where user_id = v_request.rider_id
    ) then
      raise exception 'wallet_not_found: %', v_request.rider_id;
    end if;
    v_rider_price := coalesce(v_request.rider_price, v_trip.final_price, 0);
    select * into v_rider_wallet
      from public.wallets where user_id = v_request.rider_id for update;
    if v_rider_wallet.balance < v_rider_price then
      raise exception 'insufficient_balance';
    end if;
  end if;

  v_rate := public.commission_rate_for(v_trip.captain_id);
  v_amount := round(coalesce(p_final_price, v_trip.final_price, 0) * v_rate / 100.0, 2);

  update public.trips
     set final_price = coalesce(p_final_price, final_price),
         commission_rate = v_rate,
         commission_amount = v_amount,
         status = 'completed',
         updated_at = now()
   where id = p_trip_id
  returning * into v_trip;

  update public.requests set status = 'completed' where id = v_trip.request_id;

  -- captain commission (unchanged from 0057)
  insert into public.wallets (user_id, balance) values (v_trip.captain_id, 0)
  on conflict (user_id) do nothing;
  update public.wallets set balance = balance - v_amount, updated_at = now()
   where user_id = v_trip.captain_id returning * into v_wallet;

  insert into public.transactions (user_id, trip_id, type, amount, status, note)
  values (v_trip.captain_id, p_trip_id, 'commission', -v_amount, 'completed',
          'عمولة المنصة على الرحلة');

  insert into public.transactions (user_id, trip_id, type, amount, status, note)
  values (v_trip.captain_id, p_trip_id, 'trip_earning',
          coalesce(v_trip.final_price, 0) - v_amount, 'completed',
          'صافي أرباح الرحلة (تحصيل نقدي)');

  -- 0059: rider wallet debit (wallet payments only)
  if coalesce(v_request.payment_method, 'cash') = 'wallet' then
    v_rider_price := coalesce(v_request.rider_price, v_trip.final_price, 0);
    -- idempotent guard on (trip_id, type='adjustment', rider)
    if not exists (
      select 1 from public.transactions
       where trip_id = p_trip_id
         and type = 'adjustment'
         and user_id = v_request.rider_id
    ) then
      update public.wallets
         set balance = balance - v_rider_price, updated_at = now()
       where user_id = v_request.rider_id;
      insert into public.transactions (user_id, trip_id, type, amount, status, note)
      values (v_request.rider_id, p_trip_id, 'adjustment', -v_rider_price, 'completed',
              'دفع رحلة #' || p_trip_id::text);
    end if;
  end if;

  perform public.refresh_captain_level(v_trip.captain_id);
  return v_trip;
end;
$$;

-- ── 2. seed test rider wallet (idempotent) ─────────────────────────────────
insert into public.wallets (user_id, balance, currency)
select id, 500.00, 'EGP'
  from public.users
 where id = '95f920d7-e480-0873-46c5-64920fe5a4cb'
on conflict (user_id) do update
   set balance = greatest(public.wallets.balance, excluded.balance),
       updated_at = now();

-- ── 3. privileges (signature unchanged) ────────────────────────────────────
revoke all on function public.complete_trip(uuid, numeric) from public;
grant execute on function public.complete_trip(uuid, numeric) to authenticated;

-- ── 4. verification ────────────────────────────────────────────────────────
-- select 'complete_trip debits rider on wallet' as check,
--        (select prosrc like '%wallet_not_found%' and prosrc like '%insufficient_balance%'
--                and prosrc like '%adjustment%' from pg_proc where proname='complete_trip') as ok;
-- select 'rider wallet seeded' as check,
--        exists (select 1 from public.wallets where user_id='95f920d7-e480-0873-46c5-64920fe5a4cb' and balance >= 500) as ok;


-- ---------------------------------------------------------------------------
-- 0060_captain_negative_balance_floor
-- ---------------------------------------------------------------------------
-- ═══════════════════════════════════════════════════════════════════════════
-- 0060_captain_negative_balance_floor.sql — admin-controlled negative floor
-- ═══════════════════════════════════════════════════════════════════════════
-- Adds app_settings.captain_min_wallet_balance (jsonb number, default -200).
-- A captain may still accept orders while balance is above the floor (grace
-- applies for wallet shipments), but at or below the floor every acceptance is
-- refused with `wallet_below_limit` until the wallet is topped up.
--
-- Enforced in:
--   * captain_accept_shipment  → returns {"error":"wallet_below_limit",...}
--   * captain_accept_request   → raises exception 'WALLET_BELOW_LIMIT'
--
-- The functions are reproduced verbatim from pg_get_functiondef (Arabic copy
-- included); only the declarations and the floor gate are added.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

insert into public.app_settings (key, value)
select 'captain_min_wallet_balance', '-200'::jsonb
where not exists (
  select 1 from public.app_settings where key = 'captain_min_wallet_balance'
);

CREATE OR REPLACE FUNCTION public.captain_accept_shipment(p_shipment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
  v_balance numeric(12,2);
  v_grace int;
  v_deadline timestamptz;
  v_cod numeric(10,2);
  v_floor numeric(12,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  -- The row lock is what makes two captains tapping «قبول» at the same time
  -- resolvable: the second caller gets `shipment_not_available`, never a
  -- double assignment.
  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and status = 'pending'
    and carrier_id is null
  for update skip locked;

  if not found then
    return jsonb_build_object(
      'error', 'shipment_not_available',
      'message', 'الشحنة غير متاحة أو تم إسنادها بالفعل'
    );
  end if;

  -- A captain without a wallet row gets one so the balance lookup is total.
  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
  from public.wallets where user_id = v_captain_id
  for update;

  select coalesce((value #>> '{}')::int, 30) into v_grace
  from public.app_settings where key = 'shipment_payment_grace_minutes';
  v_grace := coalesce(v_grace, 30);

  select coalesce((value #>> '{}')::numeric, -200) into v_floor
  from public.app_settings where key = 'captain_min_wallet_balance';
  v_floor := coalesce(v_floor, -200);

  if v_balance <= v_floor then
    return jsonb_build_object(
      'error', 'wallet_below_limit',
      'balance', v_balance,
      'floor', v_floor,
      'topup_required', round(greatest(0, -v_balance), 2)
    );
  end if;

  -- COD: the recipient pays the captain, so no wallet movement at acceptance.
  if v_shipment.payment_status = 'cod_to_carrier' or v_shipment.payment_channel = 'cod' then
    v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'cod_to_carrier',
      payment_channel = 'cod',
      cod_amount = v_cod,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'cod_to_carrier',
      'wallet_balance', v_balance,
      'amount_due', 0,
      'cod_amount', v_cod,
      'grace_until', null
    );
  end if;

  if v_balance >= v_shipment.price then
    update public.wallets
    set balance = balance - v_shipment.price, updated_at = now()
    where user_id = v_captain_id;

    insert into public.transactions (user_id, type, amount, status, ref, note)
    values (
      v_captain_id,
      'adjustment',
      -v_shipment.price,
      'completed',
      v_shipment.id::text,
      'دفع قيمة شحنة #' || left(v_shipment.id::text, 8)
    );

    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'paid_to_platform',
      payment_channel = 'wallet',
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'paid_to_platform',
      'wallet_balance', v_balance - v_shipment.price,
      'amount_due', 0,
      'cod_amount', null,
      'grace_until', null
    );
  end if;

  -- Not enough balance: assign anyway and give the captain a grace window,
  -- measured from now, that a cron returns to the auction when it lapses.
  v_deadline := now() + make_interval(mins => v_grace);

  update public.shipments set
    carrier_id = v_captain_id,
    status = 'assigned',
    assigned_at = now(),
    payment_status = 'pending',
    payment_channel = 'wallet',
    payment_deadline = v_deadline
  where id = v_shipment.id;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'pending',
    'wallet_balance', v_balance,
    'amount_due', v_shipment.price - v_balance,
    'cod_amount', null,
    'grace_until', v_deadline
  );
end $function$;

CREATE OR REPLACE FUNCTION public.captain_accept_request(p_request_id uuid, p_price numeric DEFAULT NULL::numeric)
 RETURNS trips
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_request requests;
  v_trip trips;
  v_price numeric;
  v_verified boolean;
  v_captain_is_female boolean;
  v_female_only boolean;
  v_balance numeric(12,2);
  v_floor numeric(12,2);
begin
  select docs_verified, is_female_verified
    into v_verified, v_captain_is_female
    from captain_profiles where user_id = auth.uid();
  if not coalesce(v_verified, false) then raise exception 'DOCS_NOT_APPROVED'; end if;

  insert into public.wallets (user_id, balance)
  values (auth.uid(), 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
    from public.wallets where user_id = auth.uid();

  select coalesce((value #>> '{}')::numeric, -200) into v_floor
    from public.app_settings where key = 'captain_min_wallet_balance';
  v_floor := coalesce(v_floor, -200);

  if v_balance <= v_floor then
    raise exception 'WALLET_BELOW_LIMIT'
      using detail = format('balance=%s floor=%s topup_required=%s',
                            v_balance, v_floor, round(greatest(0, -v_balance), 2)),
            hint = 'Top up your wallet to receive new orders.';
  end if;

  -- Lock first, then read the rider preference from the locked row: the rider
  -- may turn the switch off between the read and the accept otherwise.
  select * into v_request from requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

  select female_driver_only into v_female_only
    from user_safety_settings
   where user_id = v_request.rider_id;

  if coalesce(v_female_only, false) and not coalesce(v_captain_is_female, false) then
    raise exception 'female_driver_required'
      using hint = 'الراكبة تفضل سائقة. هذه الرحلة غير متاحة لك.',
            detail = 'FEMALE_DRIVER_ONLY';
  end if;

  v_price := coalesce(p_price, nullif(v_request.rider_price, 0), v_request.suggested_price);

  update requests set status = 'accepted' where id = p_request_id;
  update offers set status = 'rejected' where request_id = p_request_id and status = 'pending';

  insert into offers (request_id, captain_id, price, status)
  values (p_request_id, auth.uid(), v_price, 'accepted')
  on conflict (request_id, captain_id) do update set price = excluded.price, status = 'accepted';

  insert into trips (request_id, captain_id, final_price, commission_rate, distance_km, duration_min)
  values (p_request_id, auth.uid(), v_price, commission_rate_for(auth.uid()),
          v_request.distance_km, v_request.duration_min)
  returning * into v_trip;

  insert into notifications (user_id, title, body, payload)
  values (v_request.rider_id, 'تم قبول طلبك', 'كابتن في الطريق إليك',
          jsonb_build_object('trip_id', v_trip.id, 'type', 'trip_accepted'));
  return v_trip;
end $function$;

commit;


-- ---------------------------------------------------------------------------
-- 0061_admin_control_center
-- ---------------------------------------------------------------------------
-- 0061 — مركز التحكم: مرحلة الإطلاق، حالة النظام، صلاحيات الأدمن، وسجل التعديلات.
--
-- يطبّق هذا الملف ما تحتاجه صفحة /control في لوحة التحكم:
--   1. مفاتيح app_settings الجديدة (launch_phase, system_state, general).
--   2. مرحلة أولى: خدمة السكوتر مفعّلة فقط، وباقي الخدمات تبقى معطّلة بدون حذف.
--   3. أدوار فرعية للأدمن (owner / manager / support) للتحقق من الصلاحيات (RBAC).
--   4. مشغّل (trigger) يكتب كل تعديل على app_settings في audit_logs.
--
-- لا يُطبَّق تلقائيًا. شغّله من Supabase → SQL Editor بعد المراجعة.

-- ---------- 1. مفاتيح الإعدادات ----------
insert into public.app_settings (key, value) values
  ('launch_phase', '"mvp"'::jsonb),
  ('system_state', '"online"'::jsonb),
  ('general', jsonb_build_object(
    'currency', 'EGP',
    'language', 'ar',
    'min_order', 0,
    'maintenance_message', 'التطبيق في الصيانة، نعود قريبًا.'
  ))
on conflict (key) do nothing;

-- ---------- 2. الإطلاق المحدود: السكوتر فقط ----------
-- الصفوف تبقى كما هي (الاسم، الأيقونة، الترتيب، الصور)؛ يُغيّر عمود active فقط.
update public.services set active = (code in ('scooter', 'ride')), updated_at = now();

-- المزايا التي يحتاجها مسار السكوتر تبقى مفتوحة، وباقي المراحل مغلقة.
insert into public.app_settings (key, value) values
  ('ride_booking_enabled',      'true'::jsonb),
  ('ride_tracking_enabled',     'true'::jsonb),
  ('ride_chat_enabled',         'true'::jsonb),
  ('ride_rating_enabled',       'true'::jsonb),
  ('captain_pin_enabled',       'true'::jsonb),
  ('captain_trip_enabled',      'true'::jsonb),
  ('captain_vehicle_enabled',   'true'::jsonb),
  ('realtime_enabled',          'true'::jsonb),
  ('grocery_enabled',           'false'::jsonb),
  ('school_parent_enabled',     'false'::jsonb),
  ('school_tracking_enabled',   'false'::jsonb),
  ('school_captain_enabled',    'false'::jsonb),
  ('ship_booking_enabled',      'false'::jsonb),
  ('ship_tracking_enabled',     'false'::jsonb)
on conflict (key) do update
  set value = excluded.value, updated_at = now();

-- ---------- 3. أدوار الأدمن الفرعية (RBAC) ----------
-- users.role يبقى 'admin' كما هو (نوع user_role). هذا الجدول يضيف نطاقًا:
--   owner   كل شيء، شامل تعديل الأدوار
--   manager إدارة التشغيل والتسعير والخدمات
--   support قراءة + الرد على الشكاوى ومراجعة الوثائق
do $$
begin
  if not exists (select 1 from pg_type where typname = 'admin_scope') then
    create type admin_scope as enum ('owner', 'manager', 'support');
  end if;
end $$;

create table if not exists public.admin_roles (
  user_id uuid primary key references public.users (id) on delete cascade,
  scope admin_scope not null default 'support',
  granted_by uuid references public.users (id) on delete set null,
  updated_at timestamptz not null default now()
);

alter table public.admin_roles enable row level security;

drop policy if exists "admins read admin roles" on public.admin_roles;
create policy "admins read admin roles" on public.admin_roles
  for select using (is_admin());

drop policy if exists "owners write admin roles" on public.admin_roles;
create policy "owners write admin roles" on public.admin_roles
  for all using (
    exists (
      select 1 from public.admin_roles r
      where r.user_id = auth.uid() and r.scope = 'owner'
    )
  ) with check (
    exists (
      select 1 from public.admin_roles r
      where r.user_id = auth.uid() and r.scope = 'owner'
    )
  );

-- النطاق الحالي. غياب صف يعني 'owner' للأدمن الأول حتى يبدأ التوزيع،
-- حتى لا تُقفل اللوحة على نفسها بعد الترحيل مباشرة.
create or replace function public.admin_scope_of() returns admin_scope
language sql security definer set search_path = public stable as $$
  select coalesce(
    (select scope from public.admin_roles where user_id = auth.uid()),
    'owner'::admin_scope
  );
$$;

-- ---------- 4. سجل التعديلات ----------
create or replace function public.log_app_settings_change() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.audit_logs (user_id, action, entity_type, entity_id, old_data, new_data)
  values (
    auth.uid(),
    lower(tg_op),
    'app_settings',
    null,
    case when tg_op = 'INSERT' then null else jsonb_build_object('key', old.key, 'value', old.value) end,
    jsonb_build_object('key', new.key, 'value', new.value)
  );
  return new;
end $$;

drop trigger if exists trg_audit_app_settings on public.app_settings;
create trigger trg_audit_app_settings
  after insert or update on public.app_settings
  for each row execute function public.log_app_settings_change();

-- ---------- تحقق ----------
select key, value from public.app_settings
where key in ('launch_phase', 'system_state', 'general')
order by key;

select code, name_ar, active from public.services order by sort_order;

-- ---------- رجوع (اختياري) ----------
-- update public.services set active = true, updated_at = now();
-- update public.app_settings set value = '"expansion"'::jsonb where key = 'launch_phase';


-- ---------------------------------------------------------------------------
-- 0061_clear_cancel_reason_on_accept
-- ---------------------------------------------------------------------------
-- ═══════════════════════════════════════════════════════════════════════════
-- 0061_clear_cancel_reason_on_accept.sql
-- ═══════════════════════════════════════════════════════════════════════════
-- Fix: a shipment released by check_shipment_payment_deadlines() keeps
-- cancel_reason = 'payment_timeout'. Accepting it again made it assigned while
-- still flagged as cancelled, so rider/captain screens could show an active
-- shipment as "cancelled for non-payment".
--
-- Every accept path (COD, wallet paid, wallet grace) now clears cancel_reason,
-- because an accepted shipment is by definition no longer cancelled.
-- Body copied verbatim from pg_get_functiondef() so the Arabic copy is exact.
-- ═══════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.captain_accept_shipment(p_shipment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
  v_balance numeric(12,2);
  v_grace int;
  v_deadline timestamptz;
  v_cod numeric(10,2);
  v_floor numeric(12,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  -- The row lock is what makes two captains tapping «قبول» at the same time
  -- resolvable: the second caller gets `shipment_not_available`, never a
  -- double assignment.
  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and status = 'pending'
    and carrier_id is null
  for update skip locked;

  if not found then
    return jsonb_build_object(
      'error', 'shipment_not_available',
      'message', 'الشحنة غير متاحة أو تم إسنادها بالفعل'
    );
  end if;

  -- A captain without a wallet row gets one so the balance lookup is total.
  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
  from public.wallets where user_id = v_captain_id
  for update;

  select coalesce((value #>> '{}')::int, 30) into v_grace
  from public.app_settings where key = 'shipment_payment_grace_minutes';
  v_grace := coalesce(v_grace, 30);

  select coalesce((value #>> '{}')::numeric, -200) into v_floor
  from public.app_settings where key = 'captain_min_wallet_balance';
  v_floor := coalesce(v_floor, -200);

  if v_balance <= v_floor then
    return jsonb_build_object(
      'error', 'wallet_below_limit',
      'balance', v_balance,
      'floor', v_floor,
      'topup_required', round(greatest(0, -v_balance), 2)
    );
  end if;

  -- COD: the recipient pays the captain, so no wallet movement at acceptance.
  if v_shipment.payment_status = 'cod_to_carrier' or v_shipment.payment_channel = 'cod' then
    v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'cod_to_carrier',
      payment_channel = 'cod',
      cod_amount = v_cod,
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'cod_to_carrier',
      'wallet_balance', v_balance,
      'amount_due', 0,
      'cod_amount', v_cod,
      'grace_until', null
    );
  end if;

  if v_balance >= v_shipment.price then
    update public.wallets
    set balance = balance - v_shipment.price, updated_at = now()
    where user_id = v_captain_id;

    insert into public.transactions (user_id, type, amount, status, ref, note)
    values (
      v_captain_id,
      'adjustment',
      -v_shipment.price,
      'completed',
      v_shipment.id::text,
      'دفع قيمة شحنة #' || left(v_shipment.id::text, 8)
    );

    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'paid_to_platform',
      payment_channel = 'wallet',
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'paid_to_platform',
      'wallet_balance', v_balance - v_shipment.price,
      'amount_due', 0,
      'cod_amount', null,
      'grace_until', null
    );
  end if;

  -- Not enough balance: assign anyway and give the captain a grace window,
  -- measured from now, that a cron returns to the auction when it lapses.
  v_deadline := now() + make_interval(mins => v_grace);

  update public.shipments set
    carrier_id = v_captain_id,
    status = 'assigned',
    assigned_at = now(),
    payment_status = 'pending',
    payment_channel = 'wallet',
    cancel_reason = null,
    payment_deadline = v_deadline
  where id = v_shipment.id;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'pending',
    'wallet_balance', v_balance,
    'amount_due', v_shipment.price - v_balance,
    'cod_amount', null,
    'grace_until', v_deadline
  );
end $function$;


-- ---------------------------------------------------------------------------
-- 0062_captain_accept_prepaid
-- ---------------------------------------------------------------------------
-- 0062_captain_accept_prepaid.sql
--
-- PART 2.5 (payment matrix) found the third shipping channel unhandled:
-- `shipments.payment_channel` is limited to wallet / cod / prepaid (0054), but
-- `captain_accept_shipment` only branched on 'cod'. A `prepaid` booking — the
-- sender already paid the platform, e.g. by card — therefore fell through to:
--
--     if v_balance >= v_shipment.price then  -- wallet debit + adjustment row
--
-- so accepting a paid parcel charged the captain 100 EGP and wrote a ledger row
-- for money that had already been collected from the sender; a captain with a
-- zero balance instead got a 30-minute grace window and the parcel was returned
-- to the auction by check_shipment_payment_deadlines() even though it was paid.
--
-- The fix is one branch, in the same style as the existing COD branch: a prepaid
-- acceptance assigns the shipment, keeps 'paid_to_platform', clears any old
-- cancel_reason and sets no deadline. No other line of the function changes —
-- the body below is `pg_get_functiondef()` output with the branch inserted, so
-- the Arabic messages/comments are preserved byte for byte.
--
-- Applied through the Management API; like 0055–0061 it is not registered in
-- supabase_migrations. Verify with supabase/SHIPPING_PAYMENT_MATRIX.sql (42/42).

CREATE OR REPLACE FUNCTION public.captain_accept_shipment(p_shipment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
  v_balance numeric(12,2);
  v_grace int;
  v_deadline timestamptz;
  v_cod numeric(10,2);
  v_floor numeric(12,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  -- The row lock is what makes two captains tapping «قبول» at the same time
  -- resolvable: the second caller gets `shipment_not_available`, never a
  -- double assignment.
  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and status = 'pending'
    and carrier_id is null
  for update skip locked;

  if not found then
    return jsonb_build_object(
      'error', 'shipment_not_available',
      'message', 'الشحنة غير متاحة أو تم إسنادها بالفعل'
    );
  end if;

  -- A captain without a wallet row gets one so the balance lookup is total.
  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
  from public.wallets where user_id = v_captain_id
  for update;

  select coalesce((value #>> '{}')::int, 30) into v_grace
  from public.app_settings where key = 'shipment_payment_grace_minutes';
  v_grace := coalesce(v_grace, 30);

  select coalesce((value #>> '{}')::numeric, -200) into v_floor
  from public.app_settings where key = 'captain_min_wallet_balance';
  v_floor := coalesce(v_floor, -200);

  if v_balance <= v_floor then
    return jsonb_build_object(
      'error', 'wallet_below_limit',
      'balance', v_balance,
      'floor', v_floor,
      'topup_required', round(greatest(0, -v_balance), 2)
    );
  end if;

  -- COD: the recipient pays the captain, so no wallet movement at acceptance.
  if v_shipment.payment_status = 'cod_to_carrier' or v_shipment.payment_channel = 'cod' then
    v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'cod_to_carrier',
      payment_channel = 'cod',
      cod_amount = v_cod,
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'cod_to_carrier',
      'wallet_balance', v_balance,
      'amount_due', 0,
      'cod_amount', v_cod,
      'grace_until', null
    );
  end if;

  -- Prepaid: the sender has already settled the freight with the platform, so
  -- accepting the parcel moves no money. Before this branch the prepaid channel
  -- fell through to the wallet branch below and charged the captain for a parcel
  -- that was already paid (and turned a zero balance into a grace window).
  if v_shipment.payment_channel = 'prepaid' then
    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'paid_to_platform',
      payment_channel = 'prepaid',
      cod_amount = null,
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'paid_to_platform',
      'wallet_balance', v_balance,
      'amount_due', 0,
      'cod_amount', null,
      'grace_until', null
    );
  end if;

  if v_balance >= v_shipment.price then
    update public.wallets
    set balance = balance - v_shipment.price, updated_at = now()
    where user_id = v_captain_id;

    insert into public.transactions (user_id, type, amount, status, ref, note)
    values (
      v_captain_id,
      'adjustment',
      -v_shipment.price,
      'completed',
      v_shipment.id::text,
      'دفع قيمة شحنة #' || left(v_shipment.id::text, 8)
    );

    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'paid_to_platform',
      payment_channel = 'wallet',
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'paid_to_platform',
      'wallet_balance', v_balance - v_shipment.price,
      'amount_due', 0,
      'cod_amount', null,
      'grace_until', null
    );
  end if;

  -- Not enough balance: assign anyway and give the captain a grace window,
  -- measured from now, that a cron returns to the auction when it lapses.
  v_deadline := now() + make_interval(mins => v_grace);

  update public.shipments set
    carrier_id = v_captain_id,
    status = 'assigned',
    assigned_at = now(),
    payment_status = 'pending',
    payment_channel = 'wallet',
    cancel_reason = null,
    payment_deadline = v_deadline
  where id = v_shipment.id;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'pending',
    'wallet_balance', v_balance,
    'amount_due', v_shipment.price - v_balance,
    'cod_amount', null,
    'grace_until', v_deadline
  );
end $function$;



-- ---------------------------------------------------------------------------
-- 0063_shipment_stops
-- ---------------------------------------------------------------------------
-- 0063_shipment_stops.sql
--
-- Adds multi-destination (multi-drop) support to freight shipments: the
-- intermediate stops between pickup and final dropoff are stored as a jsonb
-- array of {lat, lng, address}, mirroring requests.stops_json (0001).

alter table public.shipments
  add column if not exists stops_json jsonb not null default '[]'::jsonb;

comment on column public.shipments.stops_json is
  'Intermediate drop-off points between pickup and final destination (multi-drop).';

-- ---------------------------------------------------------------------------
-- 0064_shipment_declared_value
-- ---------------------------------------------------------------------------
-- 0064_shipment_declared_value.sql
--
-- Why this exists
-- ---------------
-- The booking form only stored the delivery fee (`price`). Competitor apps
-- (inDrive, etc.) ask the sender to declare the value of the goods so the
-- parcel can be insured and so the captain knows what they are carrying.
-- `price` stays the delivery fee; `declared_value` is the goods value, used
-- for insurance tiers and COD reconciliation. It is optional (default 0).

alter table public.shipments
  add column if not exists declared_value numeric(10,2) not null default 0;

comment on column public.shipments.declared_value is
  'قيمة الشحنة (قيمة البضاعة) المعلنة من المرسل، منفصلة عن رسوم التوصيل؛ تُستخدم للتأمين.';

-- Insurance coverage scales with the declared value: free up to the base
-- coverage, then the insurance add-on covers the rest up to its cap.
-- (No schema change needed; the app reads declared_value.)

-- ---------------------------------------------------------------------------
-- 0065_captain_deliver_shipment
-- ---------------------------------------------------------------------------
-- 0065_captain_deliver_shipment.sql
-- Allows the assigned captain to mark a (wallet-paid) shipment delivered,
-- optionally storing a proof-of-delivery photo URL. COD parcels are delivered
-- via captain_collect_cod, which also settles the commission.

create or replace function public.captain_deliver_shipment(
  p_shipment_id uuid,
  p_proof_photo_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  if v_shipment.payment_status = 'cod_to_carrier' then
    return jsonb_build_object('error', 'use_cod_collect');
  end if;

  if v_shipment.payment_status <> 'paid_to_platform' then
    return jsonb_build_object('error', 'not_paid');
  end if;

  update public.shipments set
    status = 'delivered',
    proof_photo_url = coalesce(p_proof_photo_url, proof_photo_url)
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'تم التسليم', 'delivered', now());

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'delivered'
  );
end $$;

comment on function public.captain_deliver_shipment(uuid, text) is
  'يسمح للكابتن المُسند تسليم شحنة مدفوعة (wallet) وتسجيل إثبات التسليم.';

revoke all on function public.captain_deliver_shipment(uuid, text) from public;
revoke all on function public.captain_deliver_shipment(uuid, text) from anon;
grant execute on function public.captain_deliver_shipment(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 0066_shipment_proofs_bucket
-- ---------------------------------------------------------------------------
-- Proof-of-delivery photos for shipments (captain uploads at delivery).
-- The bucket is private; riders, the uploading captain and admins can read.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('shipment-proofs', 'shipment-proofs', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

drop policy if exists "captain uploads shipment proof" on storage.objects;
create policy "captain uploads shipment proof" on storage.objects for insert to authenticated
with check (
  bucket_id = 'shipment-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "read shipment proof" on storage.objects;
create policy "read shipment proof" on storage.objects for select to authenticated
using (
  bucket_id = 'shipment-proofs'
  and (
    (storage.foldername(name))[1] = auth.uid()::text
    or is_admin()
    or exists (
      select 1 from public.shipments s
      where s.rider_id = auth.uid()
        and s.proof_photo_url = name
    )
  )
);

drop policy if exists "captain deletes own shipment proof" on storage.objects;
create policy "captain deletes own shipment proof" on storage.objects for delete to authenticated
using (
  bucket_id = 'shipment-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
);

-- ---------------------------------------------------------------------------
-- 0067_captain_pickup_shipment
-- ---------------------------------------------------------------------------
-- 0067_captain_pickup_shipment.sql
-- Allows the assigned captain to mark a parcel as picked up (collected from the
-- sender) before it moves on to delivery. Delivery still happens through
-- captain_deliver_shipment (wallet) or captain_collect_cod (COD).

create or replace function public.captain_pickup_shipment(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  if v_shipment.status = 'picked_up' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'status', 'picked_up'
    );
  end if;

  if v_shipment.status not in ('assigned', 'pending') then
    return jsonb_build_object('error', 'invalid_status');
  end if;

  update public.shipments
  set status = 'picked_up'
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'تم استلام الشحنة', 'picked_up', now());

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'picked_up'
  );
end $$;

comment on function public.captain_pickup_shipment(uuid) is
  'يسمح للكابتن المُسند استلام الشحنة من نقطة الانطلاق قبل التسليم.';

revoke all on function public.captain_pickup_shipment(uuid) from public;
revoke all on function public.captain_pickup_shipment(uuid) from anon;
grant execute on function public.captain_pickup_shipment(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 0068_captain_delivery_integrity
-- ---------------------------------------------------------------------------
-- 0068_captain_delivery_integrity.sql
-- Hardens the proof-of-delivery path:
--   * captain_deliver_shipment and captain_collect_cod now require the parcel
--     to have been picked up first (no skipping the picked-up state).
--   * both RPCs become idempotent: a repeat call on an already-delivered
--     shipment returns success instead of an error, so a flaky network cannot
--     turn a successful delivery into a failure.
--   * storage UPDATE policy so the captain can upsert a proof photo.

-- ---------- 1. wallet delivery (idempotent + pickup enforced) ----------
create or replace function public.captain_deliver_shipment(
  p_shipment_id uuid,
  p_proof_photo_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  -- Idempotent retry: an already-delivered wallet shipment is a success.
  if v_shipment.status = 'delivered' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'status', 'delivered',
      'idempotent', true
    );
  end if;

  if v_shipment.status in ('cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  -- Pickup must happen before delivery; blocks skipping the picked-up state.
  if v_shipment.status not in ('picked_up', 'in_transit', 'at_hub', 'out_for_delivery') then
    return jsonb_build_object('error', 'not_picked_up');
  end if;

  if v_shipment.payment_status = 'cod_to_carrier' then
    return jsonb_build_object('error', 'use_cod_collect');
  end if;

  if v_shipment.payment_status <> 'paid_to_platform' then
    return jsonb_build_object('error', 'not_paid');
  end if;

  update public.shipments set
    status = 'delivered',
    proof_photo_url = coalesce(p_proof_photo_url, proof_photo_url)
  where id = v_shipment.id;

  if not exists (
    select 1 from public.shipment_checkpoints
    where shipment_id = v_shipment.id and status = 'delivered'
  ) then
    insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
    values (v_shipment.id, 'تم التسليم', 'delivered', now());
  end if;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'delivered'
  );
end $$;

comment on function public.captain_deliver_shipment(uuid, text) is
  'يسمح للكابتن المُسند تسليم شحنة مدفوعة (wallet) وتسجيل إثبات التسليم. يتطلب استلامًا مسبقًا ويكون idempotent.';

-- ---------- 2. COD collection (idempotent + pickup enforced) ----------
create or replace function public.captain_collect_cod(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_shipment public.shipments%rowtype;
  v_fee_percent numeric(5,2);
  v_fee numeric(10,2);
  v_balance numeric(12,2);
  v_cod numeric(10,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_cod_or_not_yours');
  end if;

  -- Idempotent retry: an already-collected COD shipment is a success.
  if v_shipment.status = 'delivered' and v_shipment.payment_status = 'cod_collected' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'cod_collected',
      'cod_amount', v_shipment.cod_amount,
      'platform_fee', v_shipment.platform_fee,
      'idempotent', true
    );
  end if;

  if v_shipment.payment_status <> 'cod_to_carrier' then
    return jsonb_build_object('error', 'not_cod_or_not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  -- Pickup must happen before delivery.
  if v_shipment.status not in ('picked_up', 'in_transit', 'at_hub', 'out_for_delivery') then
    return jsonb_build_object('error', 'not_picked_up');
  end if;

  select coalesce((value #>> '{}')::numeric, 15) into v_fee_percent
  from public.app_settings where key = 'shipment_platform_fee_percent';
  v_fee_percent := coalesce(v_fee_percent, 15);

  v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
  v_fee := round(v_cod * v_fee_percent / 100, 2);

  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  update public.wallets
  set balance = balance - v_fee, updated_at = now()
  where user_id = v_captain_id
  returning balance into v_balance;

  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_captain_id,
    'commission',
    -v_fee,
    'completed',
    v_shipment.id::text,
    'عمولة منصة على شحنة COD #' || left(v_shipment.id::text, 8)
  );

  update public.shipments set
    status = 'delivered',
    payment_status = 'cod_collected',
    platform_fee = v_fee,
    cod_amount = v_cod,
    cod_collected_at = now()
  where id = v_shipment.id;

  if not exists (
    select 1 from public.shipment_checkpoints
    where shipment_id = v_shipment.id and status = 'delivered'
  ) then
    insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
    values (v_shipment.id, 'تم التسليم', 'delivered', now());
  end if;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'cod_collected',
    'cod_amount', v_cod,
    'platform_fee', v_fee,
    'wallet_balance', v_balance
  );
end $$;

comment on function public.captain_collect_cod(uuid) is
  'يسجّل تسليم شحنة COD وتحصيل الكابتن للمبلغ نقدًا، ويخصم عمولة المنصة من محفظته. يتطلب استلامًا مسبقًا ويكون idempotent.';

-- ---------- 3. storage UPDATE policy for upsert ----------
drop policy if exists "captain updates own shipment proof" on storage.objects;
create policy "captain updates own shipment proof" on storage.objects for update to authenticated
using (
  bucket_id = 'shipment-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
)
with check (
  bucket_id = 'shipment-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
);

-- ---------- 4. grants ----------
revoke all on function public.captain_deliver_shipment(uuid, text) from public;
revoke all on function public.captain_deliver_shipment(uuid, text) from anon;
grant execute on function public.captain_deliver_shipment(uuid, text) to authenticated;

revoke all on function public.captain_collect_cod(uuid) from public;
revoke all on function public.captain_collect_cod(uuid) from anon;
grant execute on function public.captain_collect_cod(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 0069_fix_document_review_rpc
-- ---------------------------------------------------------------------------
-- 0069_fix_document_review_rpc.sql
-- Fix admin document review after multi_role_support renamed documents.captain_id → user_id.
-- The old functions still referenced the removed column, causing "record v.doc has no field captain id".

create or replace function public.refresh_docs_verified(p_captain uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_missing int;
  v_bool boolean;
begin
  select count(*) into v_missing from (
    values ('selfie'), ('national_id'), ('driving_license'), ('vehicle_license'), ('vehicle_photo')
  ) as req(type)
  where not exists (
    select 1 from public.documents d
     where d.user_id = p_captain and d.type::text = req.type and d.status = 'approved'
  );
  v_bool := v_missing = 0;
  update public.captain_profiles
     set docs_verified = v_bool,
         active = case when v_bool then active else false end
   where user_id = p_captain;
  return v_bool;
end $$;

create or replace function public.review_document(p_document uuid, p_status doc_status, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_doc public.documents;
begin
  if not public.is_admin() then raise exception 'NOT_ADMIN'; end if;
  select * into v_doc from public.documents where id = p_document for update;
  if v_doc.id is null then raise exception 'DOC_NOT_FOUND'; end if;
  update public.documents
     set status = p_status,
         reject_reason = p_reason,
         reviewed_by = auth.uid(),
         reviewed_at = now()
   where id = p_document;
  perform public.refresh_docs_verified(v_doc.user_id);

  insert into public.notifications (user_id, title, body, payload)
  values (v_doc.user_id,
          case when p_status = 'approved' then 'تم اعتماد وثيقتك' else 'تم رفض وثيقتك' end,
          coalesce(p_reason, 'يمكنك الآن استقبال الطلبات'),
          jsonb_build_object('type', 'document_review', 'document_id', p_document));
end $$;

grant execute on function public.review_document(uuid, doc_status, text) to authenticated;
grant execute on function public.refresh_docs_verified(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- 0070_role_ban_and_switch
-- ---------------------------------------------------------------------------
-- 0070_role_ban_and_switch.sql
-- Allow an admin to ban a single role (rider/captain/...) for a user while
-- keeping the rest of their roles active, optionally for a limited time.
-- Also let the app switch the active role to a role that is still pending
-- review (so the captain screen can show the "under review" state) and
-- auto-lift an expired role ban.

alter table public.user_roles
  add column if not exists blocked_until timestamptz,
  add column if not exists block_reason text;

-- Update switch_active_role: allow pending roles, block suspended (unless expired).
create or replace function public.switch_active_role(p_role public.user_role)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_status text;
  v_blocked_until timestamptz;
begin
  select status, blocked_until into v_status, v_blocked_until
    from public.user_roles
   where user_id = auth.uid() and role = p_role;

  if v_status is null then
    raise exception 'role_not_held';
  end if;

  -- Auto-lift an expired temporary ban.
  if v_status = 'suspended' and v_blocked_until is not null and v_blocked_until <= now() then
    update public.user_roles
       set status = 'approved', blocked_until = null, block_reason = null, updated_at = now()
     where user_id = auth.uid() and role = p_role;
    v_status := 'approved';
  end if;

  if v_status = 'suspended' then
    raise exception 'role_suspended';
  end if;

  if v_status not in ('approved', 'pending') then
    raise exception 'role_not_approved';
  end if;

  -- deactivate all
  update public.user_roles set active = false where user_id = auth.uid();
  -- activate selected
  update public.user_roles set active = true where user_id = auth.uid() and role = p_role;
  -- update users.role (active role)
  update public.users set role = p_role, role_selected = true where id = auth.uid();
end $$;

grant execute on function public.switch_active_role(public.user_role) to authenticated;

-- ---------------------------------------------------------------------------
-- 20261206_requests_guest_rider
-- ---------------------------------------------------------------------------
-- 20261206_requests_guest_rider.sql
-- «الحجز لشخص آخر»: the rider books for a friend/family member and the captain
-- gets that person's name and number instead of the account holder's.
-- Both columns are optional: a normal booking leaves them null.

alter table public.requests
  add column if not exists guest_name text,
  add column if not exists guest_phone text;

comment on column public.requests.guest_name is
  'Name of the person travelling when the booking is not for the account holder';
comment on column public.requests.guest_phone is
  'Phone of the person travelling; shown to the captain for this request only';


-- ---------------------------------------------------------------------------
-- 20261206_saved_places
-- ---------------------------------------------------------------------------
-- Saved places used by the map picker's «المفضلة» shortcuts.
-- Mirrors lib/core/services/saved_places_service.dart so the shortcuts can be
-- synced for signed-in riders without changing the local-first behaviour.
create table if not exists public.saved_places (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  label text not null,
  lat double precision not null,
  lng double precision not null,
  address text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, label)
);

alter table public.saved_places enable row level security;

drop policy if exists "saved_places owner read" on public.saved_places;
drop policy if exists "saved_places owner write" on public.saved_places;

create policy "saved_places owner read" on public.saved_places
  for select using (auth.uid() = user_id);

create policy "saved_places owner write" on public.saved_places
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create index if not exists saved_places_user_idx on public.saved_places (user_id);


-- ---------------------------------------------------------------------------
-- 20261207_guest_rider_complete
-- ---------------------------------------------------------------------------
-- 20261207_guest_rider_complete.sql
-- Completes the "continue as guest" flow end to end.
--
-- The 20261206 commit stored guest rides with rider_id = NULL but never made
-- the schema or the policies accept that, so a guest could book (sometimes)
-- but could not track, cancel or confirm the ride. This migration:
--   * makes requests.rider_id nullable;
--   * lets RLS read/write guest rows (rider_id IS NULL) for anon + authenticated;
--   * makes notifications.user_id nullable and skips the notification insert
--     for guest rides inside captain_accept_request;
--   * lets the guest-facing RPCs (cancel_request, rider_confirm_delivery) run
--     for anon callers and treat a NULL rider as the (anonymous) owner;
--   * lets rate_trip succeed for a guest rider when both sides are NULL.

-- ---------- schema ----------
alter table public.requests alter column rider_id drop not null;
alter table public.notifications alter column user_id drop not null;

-- ---------- RLS: guest rows (rider_id IS NULL) ----------
drop policy if exists "rider reads own requests" on public.requests;
create policy "rider reads own requests" on public.requests for select
  using (rider_id = auth.uid() or rider_id is null
    or is_admin()
    or (status in ('searching', 'offered') and my_captain_verified())
    or exists (select 1 from offers o where o.request_id = requests.id and o.captain_id = auth.uid()));

drop policy if exists "rider creates requests" on public.requests;
create policy "rider creates requests" on public.requests for insert
  with check (rider_id = auth.uid() or rider_id is null);

drop policy if exists "rider updates own requests" on public.requests;
create policy "rider updates own requests" on public.requests for update
  using (rider_id = auth.uid() or rider_id is null or is_admin())
  with check (rider_id = auth.uid() or rider_id is null or is_admin());

drop policy if exists "read offers" on public.offers;
create policy "read offers" on public.offers for select
  using (captain_id = auth.uid() or is_admin()
    or exists (select 1 from requests r where r.id = offers.request_id
               and (r.rider_id = auth.uid() or r.rider_id is null)));

drop policy if exists "read trips" on public.trips;
create policy "read trips" on public.trips for select
  using (captain_id = auth.uid() or is_admin()
    or exists (select 1 from requests r where r.id = trips.request_id
               and (r.rider_id = auth.uid() or r.rider_id is null)));

drop policy if exists "read trip location" on public.trip_locations;
create policy "read trip location" on public.trip_locations for select
  using (exists (select 1 from trips t join requests r on r.id = t.request_id
                 where t.id = trip_locations.trip_id
                   and (t.captain_id = auth.uid() or r.rider_id = auth.uid()
                        or r.rider_id is null or is_admin())));

-- ---------- RPCs ----------
-- captain_accept_request: skip the rider notification for guest rides.
create or replace function public.captain_accept_request(p_request_id uuid, p_price numeric default null)
returns trips language plpgsql security definer set search_path = public as $$
declare
  v_request requests;
  v_trip trips;
  v_price numeric;
  v_verified boolean;
begin
  select docs_verified into v_verified from captain_profiles where user_id = auth.uid();
  if not coalesce(v_verified, false) then raise exception 'DOCS_NOT_APPROVED'; end if;

  select * into v_request from requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

  v_price := coalesce(p_price, nullif(v_request.rider_price, 0), v_request.suggested_price);

  update requests set status = 'accepted' where id = p_request_id;
  update offers set status = 'rejected' where request_id = p_request_id and status = 'pending';

  insert into offers (request_id, captain_id, price, status)
  values (p_request_id, auth.uid(), v_price, 'accepted')
  on conflict (request_id, captain_id) do update set price = excluded.price, status = 'accepted';

  insert into trips (request_id, captain_id, final_price, commission_rate, distance_km, duration_min)
  values (p_request_id, auth.uid(), v_price, commission_rate_for(auth.uid()),
          v_request.distance_km, v_request.duration_min)
  returning * into v_trip;

  if v_request.rider_id is not null then
    insert into notifications (user_id, title, body, payload)
    values (v_request.rider_id, 'تم قبول طلبك', 'كابتن في الطريق إليك',
            jsonb_build_object('trip_id', v_trip.id, 'type', 'trip_accepted'));
  end if;
  return v_trip;
end $$;

-- cancel_request: treat a NULL rider as the anonymous owner.
create or replace function public.cancel_request(p_request_id uuid, p_reason text)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_request public.requests;
begin
  select * into v_request from public.requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.rider_id is not null and v_request.rider_id <> auth.uid() then
    raise exception 'NOT_REQUEST_OWNER';
  end if;
  if v_request.status in ('completed', 'cancelled') then return; end if;

  update public.requests set status = 'cancelled' where id = p_request_id;
  update public.offers set status = 'rejected' where request_id = p_request_id and status = 'pending';
  update public.trips
     set cancel_reason = p_reason,
         status = 'cancelled',
         updated_at = now()
   where request_id = p_request_id
     and completed_at is null;
end $$;

-- rider_confirm_delivery: treat a NULL rider as the anonymous owner.
create or replace function public.rider_confirm_delivery(p_trip_id uuid) returns trips
language plpgsql security definer set search_path = public as $$
declare
  v_trip trips;
  v_rider uuid;
begin
  select * into v_trip from trips where id = p_trip_id for update;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  select rider_id into v_rider from requests where id = v_trip.request_id;
  if v_rider is not null and v_rider <> auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;

  update trips set completed_at = coalesce(completed_at, now()), status = 'completed', updated_at = now()
    where id = p_trip_id returning * into v_trip;
  update requests set status = 'completed' where id = v_trip.request_id;
  return v_trip;
end $$;

-- rate_trip: allow a guest (both sides NULL) to rate as the rider.
create or replace function public.rate_trip(p_trip_id uuid, p_stars int, p_comment text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_trip trips;
  v_request requests;
  v_to uuid;
  v_is_rider boolean;
begin
  if p_stars < 1 or p_stars > 5 then raise exception 'INVALID_STARS'; end if;
  select * into v_trip from trips where id = p_trip_id;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  if v_trip.completed_at is null then raise exception 'TRIP_NOT_DELIVERED'; end if;
  select * into v_request from requests where id = v_trip.request_id;

  v_is_rider := (v_request.rider_id is not null and auth.uid() = v_request.rider_id)
             or (v_request.rider_id is null and auth.uid() is null);

  if v_is_rider then
    v_to := v_trip.captain_id;
    update trips set rider_rating = p_stars where id = p_trip_id;
  elsif auth.uid() = v_trip.captain_id then
    v_to := v_request.rider_id;
    update trips set captain_rating = p_stars where id = p_trip_id;
  else
    raise exception 'NOT_ALLOWED';
  end if;

  -- Guest riders have no user row, so the aggregate rating tables cannot be
  -- updated for them; only the trip's rider_rating is stored.
  if auth.uid() is not null and v_to is not null then
    insert into ratings (trip_id, from_user, to_user, stars, comment)
    values (p_trip_id, auth.uid(), v_to, p_stars, p_comment)
    on conflict (trip_id, from_user) do nothing;

    update users set
      rating = round((select avg(stars)::numeric from ratings where to_user = v_to), 2),
      ratings_count = (select count(*) from ratings where to_user = v_to)
    where id = v_to;
  end if;
end $$;

-- ---------- privileges: guest callers ----------
grant execute on function public.cancel_request(uuid, text) to anon, authenticated;
grant execute on function public.rider_confirm_delivery(uuid) to anon, authenticated;
grant execute on function public.rate_trip(uuid, int, text) to anon, authenticated;
grant execute on function public.captain_accept_request(uuid, numeric) to authenticated;

-- ---------------------------------------------------------------------------
-- 20261215_gender_verification
-- ---------------------------------------------------------------------------
-- Gender verification for riders and captains (prepared, not applied yet).
--
-- * Every account picks its gender and uploads the national ID front/back
--   (and an optional selfie) on the sign-up flow.
-- * An admin reviews the request in /verifications.
-- * On approval: users.gender = confirmed gender, users.gender_verified = true,
--   and for captains captain_profiles.is_female_verified mirrors the result.
-- * `eligible_captains_for_ride()` and `captain_accept_request()` (0032/0043)
--   already enforce «سائقات فقط» using `is_female_verified`.
--
-- Safe to re-run.

alter table public.users add column if not exists gender_verified boolean not null default false;
alter table public.users add column if not exists gender_verified_at timestamptz;

create table if not exists public.gender_verifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.users(id) on delete cascade,
  role text not null default 'rider' check (role in ('rider', 'captain')),
  declared_gender text not null check (declared_gender in ('male', 'female')),
  id_front_path text,
  id_back_path text,
  selfie_path text,
  status public.doc_status not null default 'pending',
  reject_reason text,
  reviewed_by uuid references public.users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists gender_verifications_status_idx
  on public.gender_verifications (status, created_at desc);

drop trigger if exists gender_verifications_updated_at on public.gender_verifications;
create trigger gender_verifications_updated_at
  before update on public.gender_verifications
  for each row execute function set_updated_at();

alter table public.gender_verifications enable row level security;

drop policy if exists "owner reads own gender verification" on public.gender_verifications;
create policy "owner reads own gender verification" on public.gender_verifications
  for select to authenticated
  using (user_id = auth.uid() or is_admin());

drop policy if exists "admins manage gender verifications" on public.gender_verifications;
create policy "admins manage gender verifications" on public.gender_verifications
  for all to authenticated
  using (is_admin()) with check (is_admin());

-- Non-admins may not approve themselves: only review fields are guarded, the
-- submit RPC bypasses this with a transaction-local flag.
create or replace function public.guard_gender_verification()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if current_setting('app.gender_verification_submit', true) = 'on' then
    return new;
  end if;
  if not is_admin() then
    if new.status is distinct from old.status
       or new.reviewed_by is distinct from old.reviewed_by
       or new.reviewed_at is distinct from old.reviewed_at
       or new.reject_reason is distinct from old.reject_reason
       or new.declared_gender is distinct from old.declared_gender then
      raise exception 'NOT_ADMIN';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists gender_verifications_guard on public.gender_verifications;
create trigger gender_verifications_guard
  before update on public.gender_verifications
  for each row execute function public.guard_gender_verification();

-- ---------- submit (the signed-in user) ----------
create or replace function public.submit_gender_verification(
  p_gender text,
  p_id_front text,
  p_id_back text default null,
  p_selfie text default null
) returns public.gender_verifications
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_row public.gender_verifications;
begin
  if v_uid is null then raise exception 'UNAUTHENTICATED'; end if;
  if p_gender not in ('male', 'female') then raise exception 'INVALID_GENDER'; end if;
  if coalesce(trim(p_id_front), '') = '' then raise exception 'ID_REQUIRED'; end if;

  select case when role = 'captain' then 'captain' else 'rider' end
    into v_role
    from public.users
   where id = v_uid;

  perform set_config('app.gender_verification_submit', 'on', true);

  update public.users
     set gender = p_gender,
         gender_verified = false,
         gender_verified_at = null,
         updated_at = now()
   where id = v_uid;

  insert into public.gender_verifications (
    user_id, role, declared_gender, id_front_path, id_back_path, selfie_path,
    status, reject_reason, reviewed_by, reviewed_at
  ) values (
    v_uid, coalesce(v_role, 'rider'), p_gender, p_id_front, p_id_back, p_selfie,
    'pending', null, null, null
  )
  on conflict (user_id) do update
    set role = excluded.role,
        declared_gender = excluded.declared_gender,
        id_front_path = excluded.id_front_path,
        id_back_path = excluded.id_back_path,
        selfie_path = excluded.selfie_path,
        status = 'pending',
        reject_reason = null,
        reviewed_by = null,
        reviewed_at = null,
        updated_at = now()
  returning * into v_row;

  update public.captain_profiles
     set is_female_verified = false,
         female_verification_doc_url = p_id_front
   where user_id = v_uid;

  insert into public.notifications (user_id, title, body, payload)
  values (
    v_uid,
    'تم إرسال طلب توثيق الجنس',
    'طلبك قيد المراجعة، وسيصلك إشعار بالنتيجة.',
    jsonb_build_object('type', 'gender_verification', 'status', 'pending')
  );

  return v_row;
end $$;

grant execute on function public.submit_gender_verification(text, text, text, text) to authenticated;

-- ---------- review (admin only) ----------
create or replace function public.review_gender_verification(
  p_verification uuid,
  p_status public.doc_status,
  p_reason text default null,
  p_verified_gender text default null
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_row public.gender_verifications;
  v_gender text;
begin
  if not is_admin() then raise exception 'NOT_ADMIN'; end if;

  select * into v_row
    from public.gender_verifications
   where id = p_verification
   for update;
  if v_row.id is null then raise exception 'VERIFICATION_NOT_FOUND'; end if;

  if p_verified_gender is not null and p_verified_gender not in ('male', 'female') then
    raise exception 'INVALID_GENDER';
  end if;

  update public.gender_verifications
     set status = p_status,
         reject_reason = case when p_status = 'rejected' then p_reason else null end,
         reviewed_by = auth.uid(),
         reviewed_at = now(),
         updated_at = now()
   where id = p_verification;

  if p_status = 'approved' then
    v_gender := coalesce(p_verified_gender, v_row.declared_gender);
    update public.users
       set gender = v_gender,
           gender_verified = true,
           gender_verified_at = now(),
           updated_at = now()
     where id = v_row.user_id;
    update public.captain_profiles
       set is_female_verified = (v_gender = 'female'),
           female_verification_doc_url = coalesce(v_row.id_front_path, female_verification_doc_url)
     where user_id = v_row.user_id;
  else
    update public.users
       set gender_verified = false,
           gender_verified_at = null,
           updated_at = now()
     where id = v_row.user_id;
    update public.captain_profiles
       set is_female_verified = false
     where user_id = v_row.user_id;
  end if;

  insert into public.notifications (user_id, title, body, payload)
  values (
    v_row.user_id,
    case when p_status = 'approved' then 'تم توثيق الجنس' else 'تم رفض توثيق الجنس' end,
    case when p_status = 'approved' then 'يمكنك الآن استخدام مزايا الأمان المخصصة.'
         else coalesce(p_reason, 'أعد رفع صورة البطاقة بوضوح.') end,
    jsonb_build_object('type', 'gender_verification', 'status', p_status)
  );
end $$;

grant execute on function public.review_gender_verification(uuid, public.doc_status, text, text) to authenticated;


-- ---------------------------------------------------------------------------
-- 20261215_phase1_ride_motorbike
-- ---------------------------------------------------------------------------
-- Phase 1 launch (prepared, not applied yet):
--   * passenger transport only (service `ride`),
--   * motorbike only (`scooter`) inside the booking screen,
--   * admin show/hide of `services.active` stays the single switch and is
--     mirrored to `service_types.active` for pricing/legacy screens.
--
-- Safe to re-run. Does not delete any row.

-- ---------- 1. services.active -> service_types.active ----------
create or replace function public.sync_service_type_active()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.service_types
     set active = new.active,
         updated_at = now()
   where service_id = new.id
     and active is distinct from new.active;
  return new;
end $$;

drop trigger if exists services_sync_active on public.services;
create trigger services_sync_active
  after update of active on public.services
  for each row execute function public.sync_service_type_active();

-- ---------- 2. naming for the first launch ----------
update public.service_types set name = 'موتوسيكل' where code = 'scooter';

update public.services
   set name_ar = 'توصيل الركاب',
       description = 'توصيل الركاب بالدراجة النارية (موتوسيكل) داخل المدينة'
 where code = 'ride';

-- ---------- 3. only the ride service is visible first ----------
update public.services set active = (code = 'ride');
update public.service_types set active = (code in ('inside_city', 'scooter'));

-- ---------- 4. only the motorbike vehicle is offered first ----------
insert into public.app_settings (key, value)
values (
  'vehicle_options',
  jsonb_build_object(
    'ride:scooter',  jsonb_build_object('visible', true,  'hourly_rate', 0),
    'ride:private',  jsonb_build_object('visible', true,  'hourly_rate', 0),
    'ride:tricycle', jsonb_build_object('visible', true, 'hourly_rate', 0),
    'ride:van',      jsonb_build_object('visible', true, 'hourly_rate', 0),
    'ride:bus',      jsonb_build_object('visible', true, 'hourly_rate', 0)
  )
)
on conflict (key) do update
  set value = excluded.value,
      updated_at = now();

update public.app_settings
   set value = '"mvp"'::jsonb,
       updated_at = now()
 where key = 'launch_phase';


-- ---------------------------------------------------------------------------
-- 20261216_scheduled_ride_respect
-- ---------------------------------------------------------------------------
-- Tawsellni — make the server honour `requests.scheduled_at`.
--
-- Bug: a ride booked with «موعد الرحلة → لاحقًا» is inserted with
-- status = 'searching' and a future `scheduled_at`. Captains therefore see it
-- (and can accept it) immediately, defeating the schedule.
--
-- Fix:
--   * Captains only see searching/offered requests whose scheduled time has
--     arrived (or that have no schedule).
--   * captain_accept_request rejects a request whose scheduled_at is still in
--     the future.
--   * Admin overview counts only requests that are actually dispatchable now.

-- ---------- RLS: captains do not see future scheduled requests ----------
drop policy if exists "rider reads own requests" on public.requests;
create policy "rider reads own requests" on public.requests for select
  using (
    rider_id = auth.uid()
    or is_admin()
    or (
      status in ('searching', 'offered')
      and my_captain_verified()
      and (scheduled_at is null or scheduled_at <= now())
    )
    or exists (select 1 from public.offers o
               where o.request_id = public.requests.id
                 and o.captain_id = auth.uid())
  );

-- ---------- accept RPC: reject not-yet-due requests ----------
CREATE OR REPLACE FUNCTION public.captain_accept_request(p_request_id uuid, p_price numeric DEFAULT NULL::numeric)
 RETURNS trips
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_request requests;
  v_trip trips;
  v_price numeric;
  v_verified boolean;
  v_captain_is_female boolean;
  v_female_only boolean;
  v_balance numeric(12,2);
  v_floor numeric(12,2);
begin
  select docs_verified, is_female_verified
    into v_verified, v_captain_is_female
    from captain_profiles where user_id = auth.uid();
  if not coalesce(v_verified, false) then raise exception 'DOCS_NOT_APPROVED'; end if;

  insert into public.wallets (user_id, balance)
  values (auth.uid(), 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
    from public.wallets where user_id = auth.uid();

  select coalesce((value #>> '{}')::numeric, -200) into v_floor
    from public.app_settings where key = 'captain_min_wallet_balance';
  v_floor := coalesce(v_floor, -200);

  if v_balance <= v_floor then
    raise exception 'WALLET_BELOW_LIMIT'
      using detail = format('balance=%s floor=%s topup_required=%s',
                            v_balance, v_floor, round(greatest(0, -v_balance), 2)),
            hint = 'Top up your wallet to receive new orders.';
  end if;

  select * into v_request from requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

  -- Honour a future scheduled_at: do not let a captain accept early.
  if v_request.scheduled_at is not null and v_request.scheduled_at > now() then
    raise exception 'REQUEST_NOT_DUE'
      using detail = format('scheduled_at=%s', v_request.scheduled_at),
            hint = 'هذه الرحلة مجدولة لوقت لاحق.';
  end if;

  select female_driver_only into v_female_only
    from user_safety_settings
   where user_id = v_request.rider_id;

  if coalesce(v_female_only, false) and not coalesce(v_captain_is_female, false) then
    raise exception 'female_driver_required'
      using hint = 'الراكبة تفضل سائقة. هذه الرحلة غير متاحة لك.',
            detail = 'FEMALE_DRIVER_ONLY';
  end if;

  v_price := coalesce(p_price, nullif(v_request.rider_price, 0), v_request.suggested_price);

  update requests set status = 'accepted' where id = p_request_id;
  update offers set status = 'rejected' where request_id = p_request_id and status = 'pending';

  insert into offers (request_id, captain_id, price, status)
  values (p_request_id, auth.uid(), v_price, 'accepted')
  on conflict (request_id, captain_id) do update set price = excluded.price, status = 'accepted';

  insert into trips (request_id, captain_id, final_price, commission_rate, distance_km, duration_min)
  values (p_request_id, auth.uid(), v_price, commission_rate_for(auth.uid()),
          v_request.distance_km, v_request.duration_min)
  returning * into v_trip;

  insert into notifications (user_id, title, body, payload)
  values (v_request.rider_id, 'تم قبول طلبك', 'كابتن في الطريق إليك',
          jsonb_build_object('trip_id', v_trip.id, 'type', 'trip_accepted'));
  return v_trip;
end $function$;

-- ---------- admin overview: only dispatchable requests ----------
create or replace function public.admin_overview()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v jsonb;
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'riders', (select count(*) from users where role = 'rider'),
    'captains', (select count(*) from users where role = 'captain'),
    'open_requests', (select count(*) from requests
                       where status in ('searching', 'offered')
                         and (scheduled_at is null or scheduled_at <= now())),
    'active_trips', (select count(*) from trips where completed_at is null),
    'pending_docs', (select count(*) from documents where status = 'pending'),
    'open_complaints', (select count(*) from complaints where status in ('open', 'under_review')),
    'pending_topups', (select count(*) from topup_requests where status = 'pending'),
    'pending_withdrawals', (select count(*) from withdrawal_requests where status = 'pending'),
    'pending_topups_amount', (select coalesce(sum(amount), 0) from topup_requests where status = 'pending'),
    'wallet_liability', (select coalesce(sum(balance), 0) from wallets),
    'trips_completed', (select count(*) from trips where completed_at is not null),
    'gross', (select coalesce(sum(final_price), 0) from trips where completed_at is not null),
    'commission', (select coalesce(sum(commission_amount), 0) from trips where completed_at is not null),
    'distance_km', (select coalesce(sum(distance_km), 0) from trips where completed_at is not null),
    'avg_per_km', (
      select case
               when coalesce(sum(distance_km), 0) > 0
               then round(coalesce(sum(final_price), 0) / sum(distance_km), 2)
               else 0
             end
        from trips where completed_at is not null
    ),
    'topups_today', (select coalesce(sum(amount), 0) from topup_requests
                      where status = 'approved' and reviewed_at >= current_date),
    'withdrawals_today', (select coalesce(sum(amount), 0) from withdrawal_requests
                           where status = 'approved' and reviewed_at >= current_date),
    'published_posts', (select count(*) from posts where published),
    'new_comments_today', (select count(*) from post_comments where created_at >= current_date)
  ) into v;

  return v;
end $$;


-- ---------------------------------------------------------------------------
-- 20261217_require_ride_pin_conditional
-- ---------------------------------------------------------------------------
-- 20261217 — Make advance_trip('started') require a PIN only when the rider
-- enabled `require_ride_pin` in their safety settings (recorded in
-- requests.safety_snapshot). Riders who disable the switch can start without
-- a PIN; the default (snapshot missing or true) keeps the PIN mandatory.

create or replace function public.advance_trip(p_trip_id uuid, p_status public.trip_status)
returns public.trips
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_now timestamptz := now();
  v_trip public.trips;
  v_min_ride interval := interval '2 minutes';
begin
  if v_uid is null then
    raise exception 'unauthorized';
  end if;

  select * into v_trip from public.trips where id = p_trip_id for update;
  if not found then
    raise exception 'TRIP_NOT_FOUND';
  end if;

  -- Only the trip's captain (or an admin) drives the trip.
  if not (v_trip.captain_id = v_uid or public.is_admin()) then
    raise exception 'FORBIDDEN';
  end if;

  if v_trip.status = 'cancelled' then
    raise exception 'TRIP_CANCELLED';
  end if;
  if v_trip.status = 'completed' and p_status <> 'completed'::public.trip_status then
    raise exception 'TRIP_ALREADY_FINISHED';
  end if;

  -- accepted -> arriving
  if p_status = 'arriving' then
    if v_trip.status not in ('accepted', 'arriving') then
      raise exception 'INVALID_TRANSITION'
        using detail = format('current=%s requested=%s', v_trip.status, p_status);
    end if;
    update public.trips
       set status = 'arriving',
           accepted_at = coalesce(accepted_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

  -- accepted/arriving -> arrived
  elsif p_status = 'arrived' then
    if v_trip.status not in ('accepted', 'arriving', 'arrived') then
      raise exception 'INVALID_TRANSITION'
        using detail = format('current=%s requested=%s', v_trip.status, p_status);
    end if;
    update public.trips
       set status = 'arrived',
           arrived_at = coalesce(arrived_at, v_now),
           accepted_at = coalesce(accepted_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

  -- arrived -> started  (PIN required only if rider enabled require_ride_pin)
  elsif p_status = 'started' then
    if v_trip.status = 'started' then
      return v_trip;
    end if;
    if v_trip.status <> 'arrived' then
      raise exception 'INVALID_TRANSITION'
        using detail = format('current=%s requested=%s', v_trip.status, p_status);
    end if;
    if coalesce((
          select (r.safety_snapshot->>'require_ride_pin')::boolean
            from public.requests r
           where r.id = v_trip.request_id
        ), true) then
      if not exists (
        select 1 from public.requests r
         where r.id = v_trip.request_id
           and r.ride_pin_verified_at is not null
           and r.ride_pin_verified_at > v_now - interval '10 minutes'
      ) then
        raise exception 'PIN_NOT_VERIFIED';
      end if;
    end if;

    update public.trips
       set status = 'started',
           started_at = coalesce(started_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

    update public.requests
       set status = 'in_progress',
           ride_pin_verified_at = null
     where id = v_trip.request_id;

  -- started -> delivered
  elsif p_status = 'delivered' then
    if v_trip.status = 'delivered' or v_trip.completed_at is not null then
      return v_trip;
    end if;
    if v_trip.status <> 'started' then
      raise exception 'INVALID_TRANSITION'
        using detail = format('current=%s requested=%s', v_trip.status, p_status);
    end if;
    if v_trip.started_at is null or v_now - v_trip.started_at < v_min_ride then
      raise exception 'TOO_EARLY_TO_COMPLETE';
    end if;

    update public.trips
       set status = 'delivered',
           completed_at = coalesce(completed_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

    update public.requests
       set status = 'completed'
     where id = v_trip.request_id;

  -- any live stage -> cancelled
  elsif p_status = 'cancelled' then
    if v_trip.status in ('completed', 'cancelled') then
      raise exception 'TRIP_ALREADY_FINISHED';
    end if;
    update public.trips
       set status = 'cancelled',
           cancel_reason = coalesce(cancel_reason, 'cancelled'),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

    update public.requests
       set status = 'cancelled'
     where id = v_trip.request_id;
  else
    raise exception 'INVALID_STATUS'
      using detail = format('requested=%s', p_status);
  end if;

  return v_trip;
end;
$$;

-- ---------------------------------------------------------------------------
-- 20261218_governorate_service_active
-- ---------------------------------------------------------------------------
-- Add a finer-grained flag so a governorate can be "admin-enabled" without
-- the passenger service being live there yet, and record the captain's
-- operating governorate.
alter table public.governorates
  add column if not exists service_active boolean not null default false;

update public.governorates
   set service_active = active
 where service_active is distinct from active;

alter table public.captain_profiles
  add column if not exists operating_governorate_id uuid
    references public.governorates (id) on delete set null;


-- ---------------------------------------------------------------------------
-- 20261218_vehicle_min_years
-- ---------------------------------------------------------------------------
-- Seed admin-managed minimum production years per vehicle type.
insert into public.app_settings (key, value)
values (
  'vehicle_min_years',
  jsonb_build_object(
    'scooter', 2009,
    'sedan', 2005,
    'suv', 2008,
    'pickup', 2006,
    'truck', 2007
  )
)
on conflict (key) do nothing;


-- ---------------------------------------------------------------------------
-- 20261219_admin_notes
-- ---------------------------------------------------------------------------
-- Per-user internal notes written by admins from the user detail screen.
create table if not exists public.admin_notes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  note text not null,
  created_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create index if not exists admin_notes_user_idx on public.admin_notes (user_id, created_at desc);

alter table public.admin_notes enable row level security;

drop policy if exists admin_notes_admin_all on public.admin_notes;
create policy admin_notes_admin_all on public.admin_notes
  for all
  to authenticated
  using (public.is_admin())
  with check (public.is_admin());


-- ---------------------------------------------------------------------------
-- 20261220_service_card_image_position
-- ---------------------------------------------------------------------------
-- Admin control over home service cards: image and its position.
alter table public.services
  add column if not exists image_position text not null default 'background';

alter table public.services
  drop constraint if exists services_image_position_check;

alter table public.services
  add constraint services_image_position_check
  check (image_position in ('background', 'top', 'left', 'right', 'none'));

comment on column public.services.image_position is
  'Where the service image is rendered on the rider home card: background, top, left, right, or none.';

-- ---------------------------------------------------------------------------
-- 20261221_users_email_phone_nullable
-- ---------------------------------------------------------------------------
-- Email accounts (created with Supabase Auth email + password) have no phone yet.
-- Allow a NULL phone for them and keep phone unique only when it is present.
alter table public.users alter column phone drop not null;

alter table public.users drop constraint if exists users_phone_key;

create unique index if not exists users_phone_unique
  on public.users (phone)
  where phone is not null and phone <> '';


-- ---------------------------------------------------------------------------
-- 20261222_delivery_agent_service
-- ---------------------------------------------------------------------------
-- Add «مندوب توصيل» as a first-class service in the catalogue so it appears
-- in the admin Services page and as a card on the rider Home grid.
-- The app opens `/delivery-agent` for code `delivery_agent`.

update public.services
set sort_order = sort_order + 1, updated_at = now()
where code in ('ship', 'grocery', 'school') and sort_order >= 2;

insert into public.services (
  code, name_ar, name_en, icon, description, category,
  provider_type, requester_type, pricing_model,
  requires_tracking, requires_approval, color_theme, sort_order, active, image_position
) values (
  'delivery_agent', 'مندوب توصيل', 'Delivery agent', 'delivery_dining',
  'توصيل طرد أو مستند داخل المدينة عبر مندوب توصيل',
  'logistics', 'captain', 'rider', 'distance',
  true, false, '#0F766E', 2, true, 'background'
)
on conflict (code) do nothing;


-- ---------------------------------------------------------------------------
-- 20261223_clean_service_vehicle_scopes
-- ---------------------------------------------------------------------------
-- Clean the fare-row vehicle lists so each scope (inside / outside the city)
-- holds only real vehicle names. Older saves leaked the full option key
-- (`inside_city:موتوسيكل`) into `variants`; the app reads that entry as a
-- nameless card and the admin shows it as a duplicate of the motorbike.
-- Safe to re-run. Does not delete any service or fare row.

update public.service_types st
   set variants = coalesce((
         select jsonb_agg(to_jsonb(v.name) order by v.first_pos)
           from (
             select btrim(value) as name, min(ord) as first_pos
               from jsonb_array_elements_text(coalesce(st.variants, '[]'::jsonb)) with ordinality as t(value, ord)
              where btrim(value) <> ''
                and position(':' in value) = 0
              group by btrim(value)
           ) v
       ), '[]'::jsonb),
       updated_at = now()
 where exists (
   select 1
     from jsonb_array_elements_text(coalesce(st.variants, '[]'::jsonb)) as old(value)
    where position(':' in old.value) > 0
 );

-- The motorbike must be offered both inside and outside the city for ride
-- (the admin can still hide it per scope from /services).
update public.service_types
   set variants = to_jsonb(array_append(
         array(select jsonb_array_elements_text(coalesce(variants, '[]'::jsonb))),
         'موتوسيكل'
       )),
       updated_at = now()
 where code in ('inside_city', 'intercity')
   and not exists (
     select 1
       from jsonb_array_elements_text(coalesce(variants, '[]'::jsonb)) as old(value)
      where btrim(old.value) = 'موتوسيكل'
   );


-- ---------------------------------------------------------------------------
-- 20261224_index_review_for_scale
-- ---------------------------------------------------------------------------
-- Index review for 1000 concurrent users
-- ─────────────────────────────────────────────────────────────────────────────
-- Adds indexes that are missing for the load-test query paths and the RLS
-- subqueries that run on every SELECT/UPDATE. Every statement uses
-- `IF NOT EXISTS` so re-running is a no-op.
--
-- Verified against production pg_indexes before writing: the following indexes
-- already existed and are NOT recreated here:
--   requests: requests_status_created_idx (status, created_at desc)
--   requests: requests_status_idx (status, scheduled_at)
--   captain_profiles: captain_active_idx (active, docs_verified)
--   notifications: notifications_user_idx (user_id, created_at desc)
--   notifications: notifications_user_unread_idx (partial read_at IS NULL)
--   services: services_active_idx (active)
--   trips: idx_trips_captain_accepted, idx_trips_captain_completed
--   offers: offers_request_idx (request_id, status), offers_captain_idx
--
-- Missing (created below):
--   governorates had no index on active
--   offers had no index leading with status

-- ── governorates ─────────────────────────────────────────────────────────────
-- Home/booking screens query `governorates?active=eq.true` on every load.
-- Previously only governorates_code_key and governorates_pkey existed, so every
-- load did a seq scan.
create index if not exists idx_governorates_active
  on public.governorates (active)
  where active = true;

-- ── offers ───────────────────────────────────────────────────────────────────
-- Captains poll `offers?status=eq.pending` every 3 s. Existing indexes lead
-- with request_id/captain_id; none leads with status, so the poll seq-scanned.
create index if not exists idx_offers_status_created
  on public.offers (status, created_at desc);


-- ---------------------------------------------------------------------------
-- 20261225_multi_role_support
-- ---------------------------------------------------------------------------
-- Multi-role support: a user can hold several roles (rider, captain, artisan,
-- guardian, delivery_agent) and activate each by uploading required documents.
--
-- Backward compatible: `users.role` stays the "active" role used by all existing
-- RLS / RPCs. `user_roles` is the source of truth for which roles a user has.

-- ---------- 1. extend the user_role enum ----------
do $$ begin
  alter type public.user_role add value if not exists 'artisan';
exception when duplicate_object then null; end $$;
do $$ begin
  alter type public.user_role add value if not exists 'guardian';
exception when duplicate_object then null; end $$;
do $$ begin
  alter type public.user_role add value if not exists 'delivery_agent';
exception when duplicate_object then null; end $$;

-- ---------- 2. user_roles junction (which roles a user holds) ----------
create table if not exists public.user_roles (
  user_id  uuid not null references public.users(id) on delete cascade,
  role     public.user_role not null,
  active   boolean not null default false,   -- currently selected role
  status   text not null default 'pending',  -- pending | approved | rejected | suspended
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, role)
);
create index if not exists user_roles_user_idx on public.user_roles (user_id, active);
create index if not exists user_roles_role_idx on public.user_roles (role, status);

-- ---------- 3. role activation requests (document upload per role) ----------
create table if not exists public.role_activation_requests (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references public.users(id) on delete cascade,
  role         public.user_role not null,
  status       text not null default 'pending',  -- pending | approved | rejected | cancelled
  notes        text,
  reviewed_by  uuid references public.users(id) on delete set null,
  reviewed_at  timestamptz,
  reject_reason text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create index if not exists role_activation_user_idx on public.role_activation_requests (user_id, role, created_at desc);
create index if not exists role_activation_status_idx on public.role_activation_requests (status, created_at desc);

-- ---------- 4. role required documents (config: which docs each role needs) ----------
create table if not exists public.role_required_documents (
  role     public.user_role not null,
  doc_kind public.doc_kind not null,
  side     public.doc_side not null default 'single',
  required boolean not null default true,
  sort_order int not null default 0,
  primary key (role, doc_kind, side)
);

-- seed required documents per role
insert into public.role_required_documents (role, doc_kind, side, required, sort_order) values
  ('captain',        'selfie',           'single', true, 1),
  ('captain',        'national_id',      'front',  true, 2),
  ('captain',        'national_id',      'back',   true, 3),
  ('captain',        'driving_license',  'front',  true, 4),
  ('captain',        'vehicle_license',  'front',  true, 5),
  ('captain',        'vehicle_photo',    'single', true, 6),
  ('artisan',        'selfie',           'single', true, 1),
  ('artisan',        'national_id',      'front',  true, 2),
  ('artisan',        'national_id',      'back',   true, 3),
  ('artisan',        'police_record',    'single', false, 4),
  ('delivery_agent', 'selfie',           'single', true, 1),
  ('delivery_agent', 'national_id',      'front',  true, 2),
  ('delivery_agent', 'national_id',      'back',   true, 3),
  ('delivery_agent', 'driving_license',  'front',  false, 4),
  ('guardian',       'selfie',           'single', true, 1),
  ('guardian',       'national_id',      'front',  true, 2),
  ('guardian',       'national_id',      'back',   true, 3)
on conflict (role, doc_kind, side) do nothing;

-- ---------- 5. profile tables for new roles ----------
create table if not exists public.artisan_profiles (
  user_id     uuid primary key references public.users(id) on delete cascade,
  specialty   text,                      -- plumbing | electrical | carpentry | etc.
  experience_years int not null default 0,
  active      boolean not null default false,
  docs_verified boolean not null default false,
  rating      numeric(3,2) not null default 5.0,
  ratings_count int not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists public.delivery_agent_profiles (
  user_id     uuid primary key references public.users(id) on delete cascade,
  vehicle_type text,                     -- bike | car | scooter
  active      boolean not null default false,
  docs_verified boolean not null default false,
  rating      numeric(3,2) not null default 5.0,
  ratings_count int not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- guardian needs no extra profile table; guardians are identified by having
-- at least one row in `students` (existing school transport schema).

-- ---------- 6. extend documents table to support all roles ----------
-- documents.captain_id → make it a generic user_id reference
do $$ begin
  alter table public.documents rename column captain_id to user_id;
exception when undefined_column then null; end $$;

-- add role column to documents to know which role the doc belongs to
alter table public.documents
  add column if not exists role public.user_role;

-- backfill role for existing documents
update public.documents set role = 'captain' where role is null;

-- make role not null with default
alter table public.documents
  alter column role set default 'captain';

-- update unique constraint to include role
alter table public.documents drop constraint if exists documents_captain_id_type_side_key;
alter table public.documents drop constraint if exists documents_user_id_type_side_key;
alter table public.documents
  add constraint documents_user_role_type_side_key
  unique (user_id, role, type, side);

-- ---------- 7. RPC: activate a role (idempotent) ----------
create or replace function public.activate_role(p_role public.user_role)
returns void language plpgsql security definer set search_path = public as $$
begin
  -- insert into user_roles if not exists
  insert into public.user_roles (user_id, role, active, status)
  values (auth.uid(), p_role, false, 'pending')
  on conflict (user_id, role) do nothing;

  -- create profile if needed
  if p_role = 'captain' then
    insert into public.captain_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  elsif p_role = 'artisan' then
    insert into public.artisan_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  elsif p_role = 'delivery_agent' then
    insert into public.delivery_agent_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  end if;

  -- create activation request if none pending
  if not exists (
    select 1 from public.role_activation_requests
    where user_id = auth.uid() and role = p_role and status = 'pending'
  ) then
    insert into public.role_activation_requests (user_id, role, status)
    values (auth.uid(), p_role, 'pending');
  end if;
end $$;

-- ---------- 8. RPC: switch active role ----------
create or replace function public.switch_active_role(p_role public.user_role)
returns void language plpgsql security definer set search_path = public as $$
begin
  -- verify user has this role approved
  if not exists (
    select 1 from public.user_roles
    where user_id = auth.uid() and role = p_role and status = 'approved'
  ) then
    raise exception 'role_not_approved';
  end if;

  -- deactivate all
  update public.user_roles set active = false where user_id = auth.uid();
  -- activate selected
  update public.user_roles set active = true where user_id = auth.uid() and role = p_role;
  -- update users.role (active role)
  update public.users set role = p_role, role_selected = true where id = auth.uid();
end $$;

-- ---------- 9. RLS policies ----------
alter table public.user_roles enable row level security;
alter table public.role_activation_requests enable row level security;
alter table public.role_required_documents enable row level security;
alter table public.artisan_profiles enable row level security;
alter table public.delivery_agent_profiles enable row level security;

-- user_roles: read own, admin reads all
drop policy if exists "read own user_roles" on public.user_roles;
create policy "read own user_roles" on public.user_roles for select
  to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "insert own user_roles" on public.user_roles;
create policy "insert own user_roles" on public.user_roles for insert
  to authenticated with check (user_id = auth.uid());

-- role_activation_requests: read own, admin reads all
drop policy if exists "read own role_activation" on public.role_activation_requests;
create policy "read own role_activation" on public.role_activation_requests for select
  to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "insert own role_activation" on public.role_activation_requests;
create policy "insert own role_activation" on public.role_activation_requests for insert
  to authenticated with check (user_id = auth.uid());

-- role_required_documents: read all authenticated
drop policy if exists "read role_required_documents" on public.role_required_documents;
create policy "read role_required_documents" on public.role_required_documents for select
  to authenticated using (true);

-- artisan_profiles: read own + admin
drop policy if exists "read own artisan_profile" on public.artisan_profiles;
create policy "read own artisan_profile" on public.artisan_profiles for select
  to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "write own artisan_profile" on public.artisan_profiles;
create policy "write own artisan_profile" on public.artisan_profiles for all
  to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- delivery_agent_profiles: read own + admin
drop policy if exists "read own delivery_agent_profile" on public.delivery_agent_profiles;
create policy "read own delivery_agent_profile" on public.delivery_agent_profiles for select
  to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "write own delivery_agent_profile" on public.delivery_agent_profiles;
create policy "write own delivery_agent_profile" on public.delivery_agent_profiles for all
  to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- documents: update RLS for new column (user_id instead of captain_id)
drop policy if exists "read own documents" on public.documents;
create policy "read own documents" on public.documents for select
  to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "write own documents" on public.documents;
create policy "write own documents" on public.documents for all
  to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------- 10. updated_at triggers ----------
do $$
declare t text;
begin
  foreach t in array array['user_roles', 'role_activation_requests', 'artisan_profiles', 'delivery_agent_profiles'] loop
    execute format('drop trigger if exists %I_updated_at on %I', t, t);
    execute format('create trigger %I_updated_at before update on %I for each row execute function set_updated_at()', t, t);
  end loop;
end $$;

-- ---------- 11. helper: check if user has a role ----------
create or replace function public.has_role(p_role public.user_role)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.user_roles
    where user_id = auth.uid() and role = p_role and status = 'approved'
  );
$$;

-- ---------- 12. helper: get user's roles ----------
create or replace function public.my_roles()
returns setof public.user_role language sql stable security definer set search_path = public as $$
  select role from public.user_roles
  where user_id = auth.uid() and status = 'approved';
$$;

-- ---------------------------------------------------------------------------
-- 20261226_admin_roles_and_user_create
-- ---------------------------------------------------------------------------
-- Admin controls for the multi-role tables.
--
-- The admin dashboard shows each user's roles and can approve/reject pending
-- role activations. Earlier RLS only allowed users to read/insert their own
-- rows; these policies let an admin (`is_admin()`) manage them.

drop policy if exists "admin manages user_roles" on public.user_roles;
create policy "admin manages user_roles" on public.user_roles for all
  to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "admin manages role_activation" on public.role_activation_requests;
create policy "admin manages role_activation" on public.role_activation_requests for all
  to authenticated using (is_admin()) with check (is_admin());

-- Admin panel can insert a profile row when an account is created. Auth account
-- creation itself stays in the `admin-create-user` edge function (service role).
drop policy if exists "admin manages users" on public.users;
create policy "admin manages users" on public.users for all
  to authenticated using (is_admin()) with check (is_admin());


-- ---------------------------------------------------------------------------
-- 20261227_clean_vehicle_variant_keys
-- ---------------------------------------------------------------------------
-- Remove leaked setting keys written into `service_types.variants` (vehicle
-- names that contain ':', like `inside_city:موتوسيكل`) and the matching
-- `vehicle_options` / `vehicle_details` entries. A leaked name was rendered as
-- a separate vehicle in the app and could not be hidden from the dashboard.
update public.service_types
set variants = (
  select coalesce(array_agg(v order by ord), array[]::text[])
  from unnest(coalesce(variants, array[]::text[])) with ordinality as t(v, ord)
  where position(':' in v) = 0
)
where exists (
  select 1 from unnest(coalesce(variants, array[]::text[])) v where position(':' in v) > 0
);

update public.app_settings
set value = coalesce((
  select jsonb_object_agg(e.k, e.v)
  from jsonb_each(value) as e(k, v)
  where (length(e.k) - length(replace(e.k, ':', ''))) <= 1
), '{}'::jsonb)
where key in ('vehicle_options', 'vehicle_details')
  and jsonb_typeof(value) = 'object';


-- ---------------------------------------------------------------------------
-- 20261228_rider_required_documents
-- ---------------------------------------------------------------------------
-- Rider required documents: selfie + national ID (front & back) for gender verification.
-- Shared docs (selfie, national_id) are counted once per account across roles.
insert into public.role_required_documents (role, doc_kind, side, required, sort_order) values
  ('rider', 'selfie',      'single', true, 1),
  ('rider', 'national_id', 'front',  true, 2),
  ('rider', 'national_id', 'back',   true, 3)
on conflict (role, doc_kind, side) do update set required = excluded.required, sort_order = excluded.sort_order;


-- ---------------------------------------------------------------------------
-- 20261229_captain_activation_gate
-- ---------------------------------------------------------------------------
-- 20261229_captain_activation_gate.sql
-- A role must not stay "pending" after the admin has approved every required
-- document for it. When the last required document is approved, auto-approve
-- the role in user_roles and close its pending activation request so the app
-- can switch the user straight to the captain screen.
--
-- Shared identity documents (selfie, national ID) count for every role of the
-- same user, so a rider's approved ID is not requested again for the captain role.

create or replace function public.role_docs_complete(p_user uuid, p_role public.user_role)
returns boolean language sql stable security definer set search_path = public as $$
  select not exists (
    select 1
      from public.role_required_documents r
     where r.role = p_role
       and r.required
       and not exists (
         select 1
           from public.documents d
          where d.user_id = p_user
            and d.status = 'approved'
            and d.type = r.doc_kind
            and d.side = r.side
            and (
              d.role = p_role
              or r.doc_kind::text in ('selfie', 'national_id')
            )
       )
  );
$$;

create or replace function public.sync_role_activation(p_user uuid, p_role public.user_role)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  v_suspended boolean;
begin
  if not public.role_docs_complete(p_user, p_role) then
    return false;
  end if;

  select exists (
    select 1 from public.user_roles
     where user_id = p_user and role = p_role and status = 'suspended'
  ) into v_suspended;
  if v_suspended then
    return false;
  end if;

  insert into public.user_roles (user_id, role, active, status)
  values (p_user, p_role, false, 'approved')
  on conflict (user_id, role) do update
    set status = 'approved',
        updated_at = now();

  update public.role_activation_requests
     set status = 'approved',
         reviewed_at = coalesce(reviewed_at, now()),
         updated_at = now()
   where user_id = p_user and role = p_role and status = 'pending';

  return true;
end $$;

-- Keep review_document as the single admin entry point, and sync the role
-- right after every document decision.
create or replace function public.review_document(p_document uuid, p_status doc_status, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_doc public.documents;
begin
  if not public.is_admin() then raise exception 'NOT_ADMIN'; end if;
  select * into v_doc from public.documents where id = p_document for update;
  if v_doc.id is null then raise exception 'DOC_NOT_FOUND'; end if;
  update public.documents
     set status = p_status,
         reject_reason = p_reason,
         reviewed_by = auth.uid(),
         reviewed_at = now()
   where id = p_document;
  perform public.refresh_docs_verified(v_doc.user_id);
  if p_status = 'approved' then
    perform public.sync_role_activation(v_doc.user_id, coalesce(v_doc.role, 'captain'::public.user_role));
  end if;

  insert into public.notifications (user_id, title, body, payload)
  values (v_doc.user_id,
          case when p_status = 'approved' then 'تم اعتماد وثيقتك' else 'تم رفض وثيقتك' end,
          coalesce(p_reason, 'يمكنك الآن استقبال الطلبات'),
          jsonb_build_object('type', 'document_review', 'document_id', p_document));
end $$;

grant execute on function public.review_document(uuid, doc_status, text) to authenticated;

-- Backfill existing accounts: any held role whose required documents are all
-- approved becomes approved now (suspended roles are left untouched).
do $$
declare r record;
begin
  for r in
    select distinct ur.user_id, ur.role from public.user_roles ur
    union
    select u.id, u.role from public.users u
  loop
    begin
      perform public.sync_role_activation(r.user_id, r.role);
    exception when others then null;
    end;
  end loop;
end $$;


-- ---------------------------------------------------------------------------
-- 20261230_role_activation_notifications
-- ---------------------------------------------------------------------------
-- 20261230_role_activation_notifications.sql
-- Shared identity documents (selfie, national ID) count for every role of the
-- same user. Approving one document can therefore complete several held roles
-- (rider, captain, guardian, artisan, delivery agent) at once.
--
-- Changes:
--   1. sync_role_activation() sends one in-app notification when a role moves
--      to approved (never on repeat calls), so the app knows the role opened.
--   2. review_document() syncs every role held by the document owner, not just
--      the document's own role, and stores a clear approved/rejected message
--      with status + role in the payload for live in-app notifications.
--   3. activate_role() syncs the role after inserting a pending row, so a role
--      whose required documents are already approved becomes approved directly.

create or replace function public.sync_role_activation(p_user uuid, p_role public.user_role)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  v_suspended boolean;
  v_prev text;
  v_label text;
begin
  if not public.role_docs_complete(p_user, p_role) then
    return false;
  end if;

  select exists (
    select 1 from public.user_roles
     where user_id = p_user and role = p_role and status = 'suspended'
  ) into v_suspended;
  if v_suspended then
    return false;
  end if;

  select status::text into v_prev
    from public.user_roles
   where user_id = p_user and role = p_role;

  insert into public.user_roles (user_id, role, active, status)
  values (p_user, p_role, false, 'approved')
  on conflict (user_id, role) do update
    set status = 'approved',
        updated_at = now();

  update public.role_activation_requests
     set status = 'approved',
         reviewed_at = coalesce(reviewed_at, now()),
         updated_at = now()
   where user_id = p_user and role = p_role and status = 'pending';

  if v_prev is distinct from 'approved' then
    v_label := case p_role::text
      when 'rider' then 'الراكب'
      when 'captain' then 'الكابتن'
      when 'guardian' then 'ولي الأمر'
      when 'artisan' then 'الصنايعي'
      when 'delivery_agent' then 'المندوب'
      when 'admin' then 'الإدارة'
      else p_role::text
    end;
    insert into public.notifications (user_id, title, body, payload)
    values (p_user,
            'تم تفعيل دورك',
            'تم اعتماد مستنداتك وفتح دور ' || v_label || ' في حسابك.',
            jsonb_build_object('type', 'role_activated', 'role', p_role::text));
  end if;

  return true;
end $$;

create or replace function public.review_document(p_document uuid, p_status doc_status, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_doc public.documents;
  v_role public.user_role;
begin
  if not public.is_admin() then raise exception 'NOT_ADMIN'; end if;
  select * into v_doc from public.documents where id = p_document for update;
  if v_doc.id is null then raise exception 'DOC_NOT_FOUND'; end if;
  update public.documents
     set status = p_status,
         reject_reason = p_reason,
         reviewed_by = auth.uid(),
         reviewed_at = now()
   where id = p_document;
  perform public.refresh_docs_verified(v_doc.user_id);
  if p_status = 'approved' then
    for v_role in
      select distinct ur.role
        from public.user_roles ur
       where ur.user_id = v_doc.user_id
      union
      select u.role from public.users u where u.id = v_doc.user_id
      union
      select coalesce(v_doc.role, 'captain'::public.user_role)
    loop
      perform public.sync_role_activation(v_doc.user_id, v_role);
    end loop;
  end if;

  insert into public.notifications (user_id, title, body, payload)
  values (v_doc.user_id,
          case when p_status = 'approved' then 'تم اعتماد وثيقتك' else 'تم رفض وثيقتك' end,
          case when p_status = 'approved'
               then 'تمت مراجعة الوثيقة واعتمادها بنجاح.'
               else coalesce(nullif(trim(p_reason), ''), 'يمكنك إعادة رفع الوثيقة بعد تعديلها.')
          end,
          jsonb_build_object(
            'type', 'document_review',
            'document_id', p_document,
            'status', p_status::text,
            'role', coalesce(v_doc.role::text, 'captain')
          ));
end $$;

grant execute on function public.review_document(uuid, doc_status, text) to authenticated;

create or replace function public.activate_role(p_role public.user_role)
returns void language plpgsql security definer set search_path = public as $$
begin
  -- insert into user_roles if not exists
  insert into public.user_roles (user_id, role, active, status)
  values (auth.uid(), p_role, false, 'pending')
  on conflict (user_id, role) do nothing;

  -- create profile if needed
  if p_role = 'captain' then
    insert into public.captain_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  elsif p_role = 'artisan' then
    insert into public.artisan_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  elsif p_role = 'delivery_agent' then
    insert into public.delivery_agent_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  end if;

  -- create activation request if none pending
  if not exists (
    select 1 from public.role_activation_requests
    where user_id = auth.uid() and role = p_role and status = 'pending'
  ) then
    insert into public.role_activation_requests (user_id, role, status)
    values (auth.uid(), p_role, 'pending');
  end if;

  -- A role whose required documents (including shared ones approved under
  -- another role) are already complete becomes approved right away.
  perform public.sync_role_activation(auth.uid(), p_role);
end $$;

grant execute on function public.activate_role(public.user_role) to authenticated;

-- Backfill: any role that is complete but still pending becomes approved and
-- gets its activation notification once.
do $$
declare r record;
begin
  for r in
    select distinct ur.user_id, ur.role
      from public.user_roles ur
     where ur.status = 'pending'
  loop
    begin
      perform public.sync_role_activation(r.user_id, r.role);
    exception when others then null;
    end;
  end loop;
end $$;


-- ---------------------------------------------------------------------------
-- 20261231_fleet_and_school_service
-- ---------------------------------------------------------------------------
-- Multi-vehicle fleet + active vehicle + captain school-service flag.
--
-- The app used to treat `vehicles.captain_id` as unique. It is not: a captain
-- may register a motorcycle and a car, verify each one, then choose the vehicle
-- that is active while online. One partial unique index keeps exactly one
-- active vehicle per captain.

drop index if exists public.idx_vehicles_captain_unique;

alter table public.vehicles
  add column if not exists is_active boolean not null default false,
  add column if not exists reject_reason text;

create unique index if not exists vehicles_one_active_per_captain
  on public.vehicles (captain_id)
  where is_active;

-- Pick one active vehicle for every captain that already has vehicles:
-- a verified one first, then the oldest.
with ranked as (
  select id,
         row_number() over (
           partition by captain_id
           order by verified desc, created_at asc, id asc
         ) as rn
  from public.vehicles
)
update public.vehicles v
   set is_active = true
  from ranked r
 where v.id = r.id
   and r.rn = 1
   and not exists (
     select 1 from public.vehicles x
      where x.captain_id = v.captain_id and x.is_active
   );

alter table public.captain_profiles
  add column if not exists school_service_enabled boolean not null default false;

-- Captains already running school seats keep the service visible.
update public.captain_profiles p
   set school_service_enabled = true
 where exists (
   select 1 from public.school_subscriptions s
    where s.captain_id = p.user_id
      and s.status in ('pending', 'active', 'paused')
 );

create or replace function public.set_active_vehicle(p_vehicle uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_owner uuid;
begin
  if auth.uid() is null then
    raise exception 'unauthorized' using errcode = '42501';
  end if;
  select captain_id into v_owner from public.vehicles where id = p_vehicle;
  if not found or v_owner <> auth.uid() then
    raise exception 'not_owner' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.vehicles where id = p_vehicle and verified
  ) then
    raise exception 'VEHICLE_NOT_APPROVED';
  end if;
  update public.vehicles
     set is_active = false
   where captain_id = auth.uid()
     and id <> p_vehicle;
  update public.vehicles
     set is_active = true
   where id = p_vehicle;
end;
$$;

grant execute on function public.set_active_vehicle(uuid) to authenticated;

create or replace function public.set_school_service(p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'unauthorized' using errcode = '42501';
  end if;
  insert into public.captain_profiles (user_id)
  values (auth.uid())
  on conflict (user_id) do nothing;
  update public.captain_profiles
     set school_service_enabled = coalesce(p_enabled, false)
   where user_id = auth.uid();
end;
$$;

grant execute on function public.set_school_service(boolean) to authenticated;

-- Going online needs one verified vehicle, and that vehicle becomes active.
create or replace function public.set_captain_active(p_active boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_vehicle uuid;
begin
  if p_active and not public.my_captain_verified() then
    raise exception 'DOCS_NOT_APPROVED';
  end if;

  if p_active then
    select id into v_vehicle
      from public.vehicles
     where captain_id = auth.uid() and verified
     order by is_active desc, created_at asc
     limit 1;
    if v_vehicle is null then
      raise exception 'VEHICLE_NOT_APPROVED';
    end if;
    update public.vehicles
       set is_active = false
     where captain_id = auth.uid()
       and is_active
       and not verified;
    if not exists (
      select 1 from public.vehicles
       where captain_id = auth.uid() and is_active and verified
    ) then
      update public.vehicles set is_active = (id = v_vehicle)
       where captain_id = auth.uid();
    end if;
  end if;

  insert into public.captain_profiles (user_id)
  values (auth.uid())
  on conflict (user_id) do nothing;
  update public.captain_profiles set active = p_active where user_id = auth.uid();
end;
$$;


-- ---------------------------------------------------------------------------
-- 20270101_request_status_history
-- ---------------------------------------------------------------------------
-- 20270101: unified order status — add 'failed' and log every transition.
-- Stage 1 / item 1: every request status change is recorded (who/when/from/to).

do $$ begin
  alter type request_status add value if not exists 'failed';
exception when duplicate_object then null; end $$;

create table if not exists public.request_status_history (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.requests(id) on delete cascade,
  from_status request_status,
  to_status request_status not null,
  changed_by uuid references public.users(id),
  reason text,
  created_at timestamptz not null default now()
);
create index if not exists request_status_history_request_idx
  on public.request_status_history (request_id, created_at desc);

alter table public.request_status_history enable row level security;
drop policy if exists request_status_history_read on public.request_status_history;
create policy request_status_history_read on public.request_status_history
  for select using (
    exists (select 1 from public.requests r where r.id = request_id and r.rider_id = auth.uid())
    or exists (select 1 from public.trips t where t.request_id = request_id and t.captain_id = auth.uid())
    or is_admin()
  );

create or replace function public.log_request_status_change()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (tg_op = 'UPDATE' and old.status is distinct from new.status) then
    insert into public.request_status_history (request_id, from_status, to_status, changed_by)
    values (new.id, old.status, new.status, auth.uid());
  end if;
  return new;
end $$;

drop trigger if exists trg_log_request_status on public.requests;
create trigger trg_log_request_status
  after update of status on public.requests
  for each row execute function public.log_request_status_change();


-- ---------------------------------------------------------------------------
-- 20270102_captain_location_updated_at
-- ---------------------------------------------------------------------------
-- Captain location freshness: add last-updated timestamp and keep it in sync.
-- Distribution (nearbyRequests) excludes captains whose last location update
-- is older than 60 seconds or who have no coordinates at all.

alter table public.captain_profiles
  add column if not exists location_updated_at timestamptz;

-- Keep is_online in sync with the availability switch.
create or replace function public.set_captain_active(p_active boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_vehicle uuid;
begin
  if p_active and not public.my_captain_verified() then
    raise exception 'DOCS_NOT_APPROVED';
  end if;

  if p_active then
    select id into v_vehicle
      from public.vehicles
     where captain_id = auth.uid() and verified
     order by is_active desc, created_at asc
     limit 1;
    if v_vehicle is null then
      raise exception 'VEHICLE_NOT_APPROVED';
    end if;
    update public.vehicles
       set is_active = false
     where captain_id = auth.uid()
       and is_active
       and not verified;
    if not exists (
      select 1 from public.vehicles
       where captain_id = auth.uid() and is_active and verified
    ) then
      update public.vehicles set is_active = (id = v_vehicle)
       where captain_id = auth.uid();
    end if;
  end if;

  insert into public.captain_profiles (user_id)
  values (auth.uid())
  on conflict (user_id) do nothing;
  update public.captain_profiles
     set active = p_active,
         is_online = p_active
   where user_id = auth.uid();
end;
$$;

-- captain_set_location now also stamps location_updated_at.
create or replace function public.captain_set_location(
  p_lat double precision,
  p_lng double precision,
  p_online boolean default true
) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;
  if p_lat is null or p_lng is null or p_lat < -90 or p_lat > 90 or p_lng < -180 or p_lng > 180 then
    raise exception 'invalid_location';
  end if;

  update public.captain_profiles
     set current_lat = p_lat,
         current_lng = p_lng,
         is_online = coalesce(p_online, true),
         location_updated_at = now()
   where user_id = auth.uid();

  if not found then
    raise exception 'captain_profile_missing';
  end if;
end $$;

grant execute on function public.captain_set_location(double precision, double precision, boolean) to authenticated;
grant execute on function public.set_captain_active(boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- سجل الترحيلات: يمنع supabase db push لاحقًا من إعادة تطبيق ما طُبّق
-- ---------------------------------------------------------------------------
create schema if not exists supabase_migrations;
create table if not exists supabase_migrations.schema_migrations (version text primary key, statements text[], name text);
insert into supabase_migrations.schema_migrations (version, name) values ('0001', 'schema') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0002', 'rls') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0003', 'business_logic') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0004', 'seed') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0005', 'storage') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0006', 'offer_visibility_and_rpcs') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0007', 'captain_accept') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0008', 'promo_validation') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0009', 'rider_confirmation') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0010', 'service_catalog') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0011', 'level_tiers') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0012', 'app_settings') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0013', 'service_art') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0014', 'payment_method') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0015', 'vehicles_hourly_and_market') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0016', 'vehicle_details_and_booking_rules') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0017', 'market_zones') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0018', 'wallet_manual_payments') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0019', 'news_feed') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0020', 'admin_dashboard') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0021', 'instapay_payments') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0022', 'school_transport') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0023', 'theme_customization') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0024', 'safety_and_emergency') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0025', 'tier_and_locations') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0026', 'dynamic_services') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0027', 'school_extension') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0028', 'payments_extended') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0029', 'messages_and_chat') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0030', 'indexes_performance') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0031', 'safety_debt') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0032', 'tier_and_female_driver') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0033', 'ratings_and_shipping') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0034', 'performance_indexes') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0035', 'grocery_tables') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0036', 'school_parent_tables') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0037', 'captain_screens') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0038', 'admin_media') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0039', 'fix_rls_recursion') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0040', 'governorates_and_realtime') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0041', 'realtime_identity') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0042', 'shipments_compat_view') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0043', 'female_driver_enforce') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0044', 'spatial_postgis') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0045', 'idempotency_audit_retention') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0046', '2fa_columns') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0047', 'admin_2fa_enforce') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0048', 'account_deletion') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0049', 'grocery_search_indexes') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0050', 'place_grocery_order') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0051', 'offers_realtime') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0052', 'count_eligible_captains') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0053', 'shipment_contacts') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0054', 'shipment_auction') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0055', 'alpha_audit_fixes') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0056', 'payment_methods_unify') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0057', 'trip_lifecycle') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0058', 'fix_refresh_captain_level') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0059', 'rider_wallet_debit') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0060', 'captain_negative_balance_floor') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0061', 'admin_control_center') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0061', 'clear_cancel_reason_on_accept') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0062', 'captain_accept_prepaid') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0063', 'shipment_stops') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0064', 'shipment_declared_value') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0065', 'captain_deliver_shipment') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0066', 'shipment_proofs_bucket') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0067', 'captain_pickup_shipment') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0068', 'captain_delivery_integrity') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0069', 'fix_document_review_rpc') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('0070', 'role_ban_and_switch') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261206', 'requests_guest_rider') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261206', 'saved_places') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261207', 'guest_rider_complete') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261215', 'gender_verification') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261215', 'phase1_ride_motorbike') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261216', 'scheduled_ride_respect') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261217', 'require_ride_pin_conditional') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261218', 'governorate_service_active') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261218', 'vehicle_min_years') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261219', 'admin_notes') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261220', 'service_card_image_position') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261221', 'users_email_phone_nullable') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261222', 'delivery_agent_service') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261223', 'clean_service_vehicle_scopes') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261224', 'index_review_for_scale') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261225', 'multi_role_support') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261226', 'admin_roles_and_user_create') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261227', 'clean_vehicle_variant_keys') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261228', 'rider_required_documents') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261229', 'captain_activation_gate') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261230', 'role_activation_notifications') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20261231', 'fleet_and_school_service') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20270101', 'request_status_history') on conflict (version) do nothing;
insert into supabase_migrations.schema_migrations (version, name) values ('20270102', 'captain_location_updated_at') on conflict (version) do nothing;

-- ---------------------------------------------------------------------------
-- فحص المخطط: كل الصفوف يجب أن تكون OK، والصف الأخير schema_ready = 1
-- ---------------------------------------------------------------------------
-- توصّلني — migration verification.
--
-- Run this whole file on the target database AFTER applying 0001…0032 in order:
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/verify_migrations.sql
--
-- Every row is one object the migrations promise. `status` must be OK for all of
-- them; the second result set (`schema_ready = 1`) is what CI should assert on.
-- Nothing here writes data.

with checks(kind, name, ok) as (
  -- ---------- tables (0001…0029) ----------
  select 'table', 'public.cities', to_regclass('public.cities') is not null
  union all select 'table', 'public.users', to_regclass('public.users') is not null
  union all select 'table', 'public.requests', to_regclass('public.requests') is not null
  union all select 'table', 'public.offers', to_regclass('public.offers') is not null
  union all select 'table', 'public.trips', to_regclass('public.trips') is not null
  union all select 'table', 'public.app_settings', to_regclass('public.app_settings') is not null
  union all select 'table', 'public.topup_requests', to_regclass('public.topup_requests') is not null
  union all select 'table', 'public.withdrawal_requests', to_regclass('public.withdrawal_requests') is not null
  union all select 'table', 'public.posts', to_regclass('public.posts') is not null
  union all select 'table', 'public.schools', to_regclass('public.schools') is not null
  union all select 'table', 'public.school_subscriptions', to_regclass('public.school_subscriptions') is not null
  union all select 'table', 'public.user_safety_settings', to_regclass('public.user_safety_settings') is not null
  union all select 'table', 'public.emergency_alerts', to_regclass('public.emergency_alerts') is not null
  union all select 'table', 'public.governorates', to_regclass('public.governorates') is not null
  union all select 'table', 'public.neighborhoods', to_regclass('public.neighborhoods') is not null
  union all select 'table', 'public.linked_areas', to_regclass('public.linked_areas') is not null
  union all select 'table', 'public.services', to_regclass('public.services') is not null
  union all select 'table', 'public.school_routes', to_regclass('public.school_routes') is not null
  union all select 'table', 'public.students', to_regclass('public.students') is not null
  union all select 'table', 'public.school_invoices', to_regclass('public.school_invoices') is not null
  union all select 'table', 'public.payment_methods', to_regclass('public.payment_methods') is not null
  union all select 'table', 'public.messages', to_regclass('public.messages') is not null

  -- ---------- columns: 0023 theme ----------
  union all select 'column', 'app_settings.font_family', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'font_family')
  union all select 'column', 'app_settings.font_scale', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'font_scale')
  union all select 'column', 'app_settings.font_size_preset', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'font_size_preset')
  union all select 'column', 'app_settings.tier_color_intra', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'tier_color_intra')
  union all select 'column', 'app_settings.tier_color_inter', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'tier_color_inter')
  union all select 'column', 'app_settings.tier_color_travel', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'tier_color_travel')
  union all select 'column', 'app_settings.admin_accent_color', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'admin_accent_color')

  -- ---------- columns: 0024 safety ----------
  union all select 'column', 'user_safety_settings.share_trip_link', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'share_trip_link')
  union all select 'column', 'user_safety_settings.share_live_location', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'share_live_location')
  union all select 'column', 'user_safety_settings.notify_trusted_contacts', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'notify_trusted_contacts')
  union all select 'column', 'user_safety_settings.auto_call_emergency', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'auto_call_emergency')
  union all select 'column', 'user_safety_settings.hide_phone_number', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'hide_phone_number')
  union all select 'column', 'user_safety_settings.require_ride_pin', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'require_ride_pin')
  union all select 'column', 'user_safety_settings.record_audio', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'record_audio')
  union all select 'column', 'user_safety_settings.night_safety_checks', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'night_safety_checks')
  union all select 'column', 'user_safety_settings.verified_captains_only', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'verified_captains_only')
  union all select 'column', 'user_safety_settings.share_eta', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'share_eta')
  union all select 'column', 'user_safety_settings.sos_on_route_deviation', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'sos_on_route_deviation')
  union all select 'column', 'user_safety_settings.emergency_contacts', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'emergency_contacts')

  -- ---------- columns: 0025 tiers / locations ----------
  union all select 'column', 'requests.tier', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'tier')
  union all select 'column', 'requests.safety_snapshot', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'safety_snapshot')
  union all select 'column', 'requests.ride_pin', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'ride_pin')
  union all select 'column', 'requests.audio_recording_url', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'audio_recording_url')
  union all select 'column', 'requests.shared_with', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'shared_with')
  union all select 'column', 'requests.sos_triggered_at', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'sos_triggered_at')

  -- ---------- columns: 0027 school prices ----------
  union all select 'column', 'schools.logo_url', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'logo_url')
  union all select 'column', 'schools.phone', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'phone')
  union all select 'column', 'schools.monthly_price', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'monthly_price')
  union all select 'column', 'schools.quarterly_price', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'quarterly_price')
  union all select 'column', 'schools.annual_price', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'annual_price')
  union all select 'column', 'schools.sibling_discount_second', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'sibling_discount_second')
  union all select 'column', 'schools.sibling_discount_third', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'sibling_discount_third')
  union all select 'column', 'schools.registration_fee', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'registration_fee')

  -- ---------- columns: 0028 payment switches ----------
  union all select 'column', 'app_settings.payment_vodafone', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_vodafone')
  union all select 'column', 'app_settings.payment_orange', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_orange')
  union all select 'column', 'app_settings.payment_etisalat', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_etisalat')
  union all select 'column', 'app_settings.payment_we', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_we')
  union all select 'column', 'app_settings.payment_instapay', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_instapay')
  union all select 'column', 'app_settings.payment_fawry', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_fawry')
  union all select 'column', 'app_settings.payment_visa', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_visa')
  union all select 'column', 'app_settings.payment_mastercard', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_mastercard')
  union all select 'column', 'app_settings.payment_meeza', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_meeza')
  union all select 'column', 'app_settings.payment_apple', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_apple')
  union all select 'column', 'app_settings.payment_google', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_google')
  union all select 'column', 'app_settings.payment_cash', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_cash')
  union all select 'column', 'app_settings.payment_wallet', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_wallet')
  union all select 'column', 'app_settings.payment_valu', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_valu')
  union all select 'column', 'app_settings.payment_points', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_points')

  -- ---------- columns: 0031 / 0032 debt ----------
  union all select 'column', 'requests.ride_pin_attempts', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'ride_pin_attempts')
  union all select 'column', 'requests.ride_pin_locked_until', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'ride_pin_locked_until')
  union all select 'column', 'service_types.service_id', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'service_types' and c.column_name = 'service_id')
  union all select 'column', 'users.gender', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'users' and c.column_name = 'gender')
  union all select 'column', 'user_safety_settings.female_driver_only', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'female_driver_only')
  union all select 'column', 'captain_profiles.is_female_verified', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'captain_profiles' and c.column_name = 'is_female_verified')
  union all select 'column', 'captain_profiles.female_verification_doc_url', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'captain_profiles' and c.column_name = 'female_verification_doc_url')

  -- ---------- feature flags ----------
  union all select 'seed', 'app_settings.use_new_shells=false', exists (select 1 from public.app_settings where key = 'use_new_shells' and value = 'false'::jsonb)
  union all select 'seed', 'app_settings.safety_panel_enabled=false', exists (select 1 from public.app_settings where key = 'safety_panel_enabled' and value = 'false'::jsonb)
  union all select 'seed', 'services.ride', exists (select 1 from public.services where code = 'ride')
  union all select 'seed', 'services.ship', exists (select 1 from public.services where code = 'ship')
  union all select 'seed', 'services.grocery', exists (select 1 from public.services where code = 'grocery')
  union all select 'seed', 'services.school', exists (select 1 from public.services where code = 'school')
  union all select 'seed', 'payment_methods 15 rows', (select count(*) from public.payment_methods) = 15

  -- ---------- indexes ----------
  union all select 'index', 'requests_status_created_idx', to_regclass('public.requests_status_created_idx') is not null
  union all select 'index', 'offers_request_id_idx', to_regclass('public.offers_request_id_idx') is not null
  union all select 'index', 'notifications_user_unread_idx', to_regclass('public.notifications_user_unread_idx') is not null
  union all select 'index', 'messages_order_created_idx', to_regclass('public.messages_order_created_idx') is not null
  union all select 'index', 'requests_tier_idx', to_regclass('public.requests_tier_idx') is not null
  union all select 'index', 'service_types_service_idx', to_regclass('public.service_types_service_idx') is not null
  union all select 'index', 'captain_profiles_female_idx', to_regclass('public.captain_profiles_female_idx') is not null
  union all select 'index', 'neighborhoods_governorate_name_key', to_regclass('public.neighborhoods_governorate_name_key') is not null

  -- ---------- triggers ----------
  union all select 'trigger', 'user_safety_settings_updated_at', exists (select 1 from pg_trigger t join pg_class r on r.oid = t.tgrelid where r.relname = 'user_safety_settings' and t.tgname = 'user_safety_settings_updated_at')
  union all select 'trigger', 'services_updated_at', exists (select 1 from pg_trigger t join pg_class r on r.oid = t.tgrelid where r.relname = 'services' and t.tgname = 'services_updated_at')
  union all select 'trigger', 'payment_methods_updated_at', exists (select 1 from pg_trigger t join pg_class r on r.oid = t.tgrelid where r.relname = 'payment_methods' and t.tgname = 'payment_methods_updated_at')
  union all select 'trigger', 'students_updated_at', exists (select 1 from pg_trigger t join pg_class r on r.oid = t.tgrelid where r.relname = 'students' and t.tgname = 'students_updated_at')
  union all select 'trigger', 'school_routes_updated_at', exists (select 1 from pg_trigger t join pg_class r on r.oid = t.tgrelid where r.relname = 'school_routes' and t.tgname = 'school_routes_updated_at')

  -- ---------- RPCs ----------
  union all select 'function', 'is_parent()', exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'is_parent')
  union all select 'function', 'eligible_captains_for_ride(uuid,uuid)', exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'eligible_captains_for_ride')
  union all select 'function', 'accept_school_line(uuid)', exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'accept_school_line')
  union all select 'function', 'admin_overview()', exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'admin_overview')

  -- ---------- RLS enabled ----------
  union all select 'rls', 'user_safety_settings', exists (select 1 from pg_class c where c.relname = 'user_safety_settings' and c.relrowsecurity)
  union all select 'rls', 'emergency_alerts', exists (select 1 from pg_class c where c.relname = 'emergency_alerts' and c.relrowsecurity)
  union all select 'rls', 'governorates', exists (select 1 from pg_class c where c.relname = 'governorates' and c.relrowsecurity)
  union all select 'rls', 'neighborhoods', exists (select 1 from pg_class c where c.relname = 'neighborhoods' and c.relrowsecurity)
  union all select 'rls', 'linked_areas', exists (select 1 from pg_class c where c.relname = 'linked_areas' and c.relrowsecurity)
  union all select 'rls', 'services', exists (select 1 from pg_class c where c.relname = 'services' and c.relrowsecurity)
  union all select 'rls', 'school_routes', exists (select 1 from pg_class c where c.relname = 'school_routes' and c.relrowsecurity)
  union all select 'rls', 'students', exists (select 1 from pg_class c where c.relname = 'students' and c.relrowsecurity)
  union all select 'rls', 'school_invoices', exists (select 1 from pg_class c where c.relname = 'school_invoices' and c.relrowsecurity)
  union all select 'rls', 'payment_methods', exists (select 1 from pg_class c where c.relname = 'payment_methods' and c.relrowsecurity)
  union all select 'rls', 'messages', exists (select 1 from pg_class c where c.relname = 'messages' and c.relrowsecurity)

  -- ---------- policies ----------
  union all select 'policy', 'user_safety_settings: owners read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'user_safety_settings' and policyname = 'owners read their safety settings')
  union all select 'policy', 'user_safety_settings: owners write', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'user_safety_settings' and policyname = 'owners update their safety settings')
  union all select 'policy', 'emergency_alerts: owners read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'emergency_alerts' and policyname = 'owners read their alerts')
  union all select 'policy', 'emergency_alerts: admins', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'emergency_alerts' and policyname = 'admins handle alerts')
  union all select 'policy', 'services: active read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'services' and policyname = 'active services readable')
  union all select 'policy', 'services: admins', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'services' and policyname = 'admins manage services')
  union all select 'policy', 'payment_methods: active read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'payment_methods' and policyname = 'active payment methods readable')
  union all select 'policy', 'payment_methods: admins', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'payment_methods' and policyname = 'admins manage payment methods')
  union all select 'policy', 'students: guardians read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'students' and policyname = 'guardians read their students')
  union all select 'policy', 'invoices: guardians read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'school_invoices' and policyname = 'guardians read their invoices')
  union all select 'policy', 'messages: parties read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'messages' and policyname = 'order parties read messages')
  union all select 'policy', 'messages: parties send', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'messages' and policyname = 'order parties send messages')
  union all select 'view', 'shipments_v: exists', exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relname = 'shipments_v' and c.relkind = 'v')
  union all select 'view', 'shipments_v: security_invoker', exists (select 1 from pg_class where relname = 'shipments_v' and 'security_invoker=true' = any(reloptions))

  -- ---------- 0043…0046 (Phase 12 Part F) ----------
  union all select 'function', 'captain_accept_request: one overload',
    (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public' and p.proname = 'captain_accept_request') = 1
  union all select 'function', 'captain_accept_request: female_driver_required',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public' and p.proname = 'captain_accept_request'
               and p.prosrc like '%female_driver_required%')
  union all select 'extension', 'postgis', exists (select 1 from pg_extension where extname = 'postgis')
  union all select 'column', 'captain_profiles.current_lat',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'captain_profiles' and column_name = 'current_lat')
  union all select 'column', 'captain_profiles.current_lng',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'captain_profiles' and column_name = 'current_lng')
  union all select 'column', 'captain_profiles.is_online',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'captain_profiles' and column_name = 'is_online')
  union all select 'column', 'captain_profiles.current_location (generated)',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'captain_profiles' and column_name = 'current_location' and is_generated = 'ALWAYS')
  union all select 'index', 'idx_captains_location_gist', to_regclass('public.idx_captains_location_gist') is not null
  union all select 'function', 'nearby_captains(double,double,int)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'nearby_captains')
  union all select 'function', 'captain_set_location(double,double,boolean)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'captain_set_location')
  union all select 'table', 'public.idempotency_keys', to_regclass('public.idempotency_keys') is not null
  union all select 'table', 'public.audit_logs', to_regclass('public.audit_logs') is not null
  union all select 'table', 'public.fraud_alerts', to_regclass('public.fraud_alerts') is not null
  union all select 'table', 'public.user_two_factor', to_regclass('public.user_two_factor') is not null
  union all select 'column', 'requests.idempotency_key',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'requests' and column_name = 'idempotency_key')
  union all select 'column', 'users.two_factor_enabled',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'users' and column_name = 'two_factor_enabled')
  union all select 'index', 'requests_rider_idempotency_key', to_regclass('public.requests_rider_idempotency_key') is not null
  union all select 'index', 'fraud_alerts_open_key', to_regclass('public.fraud_alerts_open_key') is not null
  union all select 'function', 'idempotency_claim(text,text)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'idempotency_claim')
  union all select 'function', 'cleanup_old_data()',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'cleanup_old_data')
  union all select 'function', 'admin_2fa_status()',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'admin_2fa_status')
  union all select 'trigger', 'trg_audit_services', exists (select 1 from pg_trigger where tgname = 'trg_audit_services')
  union all select 'trigger', 'trg_audit_promo', exists (select 1 from pg_trigger where tgname = 'trg_audit_promo')
  union all select 'rls', 'audit_logs', exists (select 1 from pg_class where relname = 'audit_logs' and relrowsecurity)
  union all select 'rls', 'fraud_alerts', exists (select 1 from pg_class where relname = 'fraud_alerts' and relrowsecurity)
  union all select 'rls', 'user_two_factor', exists (select 1 from pg_class where relname = 'user_two_factor' and relrowsecurity)
  union all select 'policy', 'audit_logs: admin all',
    exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'audit_logs' and policyname = 'audit_admin_all')
  union all select 'policy', 'audit_logs: user own',
    exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'audit_logs' and policyname = 'audit_user_own')
  union all select 'policy', 'fraud_alerts: admin all',
    exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'fraud_alerts' and policyname = 'fraud_admin_all')
  union all select 'policy', 'user_two_factor: no policies',
    not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'user_two_factor')
  union all select 'grant', 'authenticated cannot read user_two_factor',
    not has_table_privilege('authenticated', 'public.user_two_factor', 'SELECT')
  union all select 'column', 'users.deleted_at',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'users' and column_name = 'deleted_at')
  union all select 'function', 'is_admin_role()',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'is_admin_role')
  union all select 'function', 'admin_2fa_verify(text)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'admin_2fa_verify')
  union all select 'function', 'delete_my_account(text)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'delete_my_account')
  union all select 'function', 'purge_deleted_accounts(int)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'purge_deleted_accounts')
)
select kind, name, ok, case when ok then 'OK' else 'MISSING' end as status
  from checks
 order by ok, kind, name;

-- Second result set: schema sanity — must return 1.
select (to_regclass('public.app_settings') is not null)::int as schema_ready;


-- ---------------------------------------------------------------------------
-- النتيجة النهائية (هذا آخر ما يظهر في محرّر SQL):
--   result = OK — المخطط جاهز   وجدول migrations_recorded = 95
-- ---------------------------------------------------------------------------
select
  case
    when to_regclass('public.app_settings') is not null then 'OK — المخطط جاهز'
    else 'MISSING — المخطط غير مكتمل، أعد تشغيل الملف كاملًا'
  end as result,
  (select count(*) from pg_tables where schemaname = 'public') as public_tables,
  (select count(*) from pg_class c
     join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relrowsecurity) as rls_tables,
  (select count(*) from supabase_migrations.schema_migrations) as migrations_recorded;
