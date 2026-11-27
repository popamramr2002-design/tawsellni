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
