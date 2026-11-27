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
