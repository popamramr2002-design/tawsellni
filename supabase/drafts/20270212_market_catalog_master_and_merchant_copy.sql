-- ---------------------------------------------------------------------------
-- DRAFT — not applied, not in replay_order.txt, not in supabase/migrations/.
--
-- Handed to the database agent, which owns migrations, the replay order and
-- behaviour.sql. It answers one rule from the owner:
--
--   A catalog item is a master. A merchant's item is a copy.
--   Master: name, brand, size, unit, reference image. No merchant edits it.
--   Copy: the merchant's own photo, price, stock, availability, pointing at
--   the master. Changing the copy changes nothing for anyone else.
--
-- Today neither table can express that. Both are flat rows with no owner:
--
--   market_products  (0001, +description in 0015)
--     id, category_id, name, image_url, price, unit, discount, stock, active
--   grocery_products (0035)
--     id, category_id, sku unique, name_ar, description, image_url, price,
--     unit, stock, active
--
-- There is no merchant_id, store_id, vendor_id, master_id or catalog_item_id
-- anywhere in the migrations. A merchant's price and photo are the only price
-- and photo, so one merchant's edit rewrites the item for every merchant.
--
-- BEFORE THIS RUNS, two decisions belong to the owner:
--   1. Which table survives. Both are live: `market_products` is what
--      lib/features/market/data/market_repository.dart reads for /market, and
--      `grocery_products` is what supabase_grocery_repository.dart reads for the
--      grocery flow (promo, slots, idempotent orders). Two tables for one
--      concept is the same fault as two rows for one number; the catalog must
--      not be seeded into both.
--   2. Who a "merchant" is. `kitchens` carries no owner column; the link is
--      `kitchen_members (kitchen_id, user_id, role)` from 20270110. The policies
--      below use it. Confirm that a member with role 'owner' is the merchant. There is no merchants table; kitchens are the only
--      seller-shaped entity (`kitchens.id`). If merchants are kitchens, the FK
--      below is right. If they are a new entity, it has to exist first.
--
-- The shape below assumes `grocery_products` survives as the master, because it
-- carries a `sku` — a real catalog identity — and it is the table the newer
-- order pipeline prices from. Say so if the other one wins; the mapping is
-- symmetric.
-- ---------------------------------------------------------------------------

begin;

-- ── 1. The master. What a catalog is: no merchant owns it. ──────────────────
create table if not exists public.catalog_items (
  id            uuid primary key default gen_random_uuid(),
  -- Nullable: the seed can create a master before anyone sorts it.
  category_id   uuid references public.grocery_categories(id) on delete restrict,
  brand         text,
  name_ar       text not null check (length(trim(name_ar)) >= 2),
  size          text,                       -- «1 كجم», «500 جم»
  unit          text not null,
  reference_image_url text,
  active        boolean not null default true,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

comment on table public.catalog_items is
  'The master catalog. A merchant never writes here; a merchant copy points at it.';

-- ── 2. The merchant's copy. Everything a merchant owns lives here. ──────────
create table if not exists public.merchant_products (
  id              uuid primary key default gen_random_uuid(),
  -- The seller. Kitchens are the only seller-shaped table today.
  merchant_id     uuid not null references public.kitchens(id) on delete cascade,
  catalog_item_id uuid not null references public.catalog_items(id) on delete restrict,
  -- Their own photo. Null means "use the master's reference image".
  image_url       text,
  price           numeric(10, 2) not null check (price >= 0),
  stock           integer not null default 0 check (stock >= 0),
  active          boolean not null default true,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  -- One copy per merchant per master: two rows for one item is the same fault
  -- as two rows for one number.
  unique (merchant_id, catalog_item_id)
);

create index if not exists merchant_products_merchant_idx
  on public.merchant_products (merchant_id, active);
create index if not exists merchant_products_catalog_idx
  on public.merchant_products (catalog_item_id);

-- ── 3. RLS: a merchant writes only their own copies. ────────────────────────
alter table public.catalog_items     enable row level security;
alter table public.merchant_products enable row level security;

-- The catalog is readable by everyone who can shop; written by the service role
-- (the admin panel) only.
drop policy if exists catalog_items_read on public.catalog_items;
create policy catalog_items_read on public.catalog_items
  for select using (active);

drop policy if exists catalog_items_admin_write on public.catalog_items;
create policy catalog_items_admin_write on public.catalog_items
  for all using (public.is_admin()) with check (public.is_admin());

-- A copy is readable when it is on sale, and writable only by its own merchant.
drop policy if exists merchant_products_read on public.merchant_products;
create policy merchant_products_read on public.merchant_products
  for select using (active);

drop policy if exists merchant_products_own_write on public.merchant_products;
create policy merchant_products_own_write on public.merchant_products
  for all
  using (exists (
    select 1 from public.kitchen_members m
     where m.kitchen_id = merchant_products.merchant_id
       and m.user_id = auth.uid()
       and m.role = 'owner'))
  with check (exists (
    select 1 from public.kitchen_members m
     where m.kitchen_id = merchant_products.merchant_id
       and m.user_id = auth.uid()
       and m.role = 'owner'));

-- ── 4. The rows that already exist. ─────────────────────────────────────────
-- The migration has to MOVE the flat rows, not just add empty tables. Both
-- existing tables are kept as they are until the screens are repointed: a
-- migration that drops the table the market screen reads is a broken screen,
-- not a fixed schema.
--
-- grocery_products -> catalog_items + merchant_products, when the row's seller
-- is known. A row with no seller cannot become a copy and is left behind on
-- purpose; the report at the end of this file counts it.
--
-- insert into public.catalog_items (id, category_id, name_ar, unit, reference_image_url, active)
--   select g.id, g.category_id, g.name_ar, g.unit, g.image_url, g.active
--     from public.grocery_products g
--    where not exists (select 1 from public.catalog_items c where c.id = g.id);
--
-- insert into public.merchant_products (merchant_id, catalog_item_id, image_url, price, stock, active)
--   select g.merchant_id, g.id, g.image_url, g.price, g.stock, g.active
--     from public.grocery_products g
--    where g.merchant_id is not null
--   on conflict (merchant_id, catalog_item_id) do nothing;

-- The commented block above does not run: `grocery_products` has no
-- `merchant_id` column, so there is no way to say whose copy a row is. That is
-- the defect, stated plainly — the data cannot be mapped until the owner says
-- who the merchants are.

commit;
