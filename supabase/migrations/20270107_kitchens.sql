-- ═══════════════════════════════════════════════════════════════════════════
-- 20270107_kitchens.sql — home kitchens: storefront, cook applications, admin
-- ═══════════════════════════════════════════════════════════════════════════
-- THIS IS THE REVIEWED VERSION. Applied to production myptlgscewojxsisulwt on
-- 2026-12-23 and verified against it: five tables with RLS on, kitchen_cards
-- view present, kitchen-photos bucket public at 5 MB, services row
-- kitchens | أكل | Food | sort_order 6.
--
-- Three things here are load-bearing and were each reverted once by a rebuild
-- from an older base. Do not let an edit drop them:
--   * no SELECT policy on the kitchen-photos bucket — a public bucket serves
--     objects without one, and a SELECT policy only adds LISTING, which on this
--     project let anon enumerate every cook's application photos;
--   * `from public, anon` on every revoke, not `from anon` — a fresh function
--     carries EXECUTE for PUBLIC, so revoking anon alone leaves the door open;
--   * the 500-character cap on a kitchen description.
-- ═══════════════════════════════════════════════════════════════════════════
-- Four tables and one view behind the «أكل» service:
--   kitchen_applications  a woman applying to open a kitchen (public form)
--   kitchens              an approved kitchen (operator-owned catalogue row)
--   kitchen_pickup        the cook's real address — never readable by a customer
--   kitchen_dishes        one dish, its price and its availability
--   kitchen_orders        one checkout, lines stored as a JSONB snapshot
--   kitchen_cards         the ONLY customer-facing projection of `kitchens`
--
-- THE HARD RULE OF THIS PRODUCT: a customer never learns where a kitchen is.
-- That is enforced structurally, not by a screen: `kitchens` carries the area
-- and nothing finer, the street address lives in `kitchen_pickup` which has no
-- customer policy at all, and the customer app reads `kitchen_cards`, a view
-- that does not select the phone, the commission or anything else internal.
--
-- Money is computed server-side in `place_kitchen_order`, the same shape as
-- `place_grocery_order` (0050): every line is re-priced from `kitchen_dishes`,
-- the coupon goes through `validate_promo`, and the receipt is written by the
-- function, never by the client.
--
-- Idempotent: every object is `if not exists`, every policy is dropped before it
-- is created, and the seed uses `where not exists`.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── Applications ───────────────────────────────────────────────────────────

create table if not exists public.kitchen_applications (
  id uuid primary key default gen_random_uuid(),
  full_name text not null check (length(trim(full_name)) >= 2),
  phone text not null check (phone ~ '^[0-9]{10,15}$'),
  area text not null check (length(trim(area)) >= 2),
  city text not null default 'الجيزة',
  cooks text not null check (length(trim(cooks)) >= 2),
  photo_urls text[] not null default '{}',
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  admin_note text,
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create index if not exists idx_kitchen_applications_status
  on public.kitchen_applications (status, created_at desc);

-- ── Kitchens ───────────────────────────────────────────────────────────────

create table if not exists public.kitchens (
  id uuid primary key default gen_random_uuid(),
  application_id uuid references public.kitchen_applications(id) on delete set null,
  name text not null check (length(trim(name)) >= 2),
  cook_name text not null default '',
  phone text,
  -- The coarsest thing a customer may ever see: a neighbourhood, not a street.
  area text not null,
  city text not null default 'الجيزة',
  description text not null default '',
  cover_url text,
  photo_urls text[] not null default '{}',
  status text not null default 'active' check (status in ('active', 'paused', 'blocked')),
  is_open boolean not null default true,
  min_order numeric(10, 2) not null default 0 check (min_order >= 0),
  delivery_fee numeric(10, 2) not null default 15 check (delivery_fee >= 0),
  service_fee numeric(10, 2) not null default 3 check (service_fee >= 0),
  -- The platform's cut of the food subtotal, kept on the kitchen row so the
  -- operator can change it per cook without a release.
  commission_pct numeric(5, 2) not null default 0
    check (commission_pct >= 0 and commission_pct <= 50),
  prep_minutes integer not null default 45 check (prep_minutes >= 0),
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_kitchens_area_status
  on public.kitchens (area, status, sort_order);

-- ── The cook's address (operator only) ─────────────────────────────────────

create table if not exists public.kitchen_pickup (
  kitchen_id uuid primary key references public.kitchens(id) on delete cascade,
  street_address text not null,
  landmark text,
  lat double precision,
  lng double precision,
  notes text,
  updated_at timestamptz not null default now()
);

-- ── Dishes ─────────────────────────────────────────────────────────────────

create table if not exists public.kitchen_dishes (
  id uuid primary key default gen_random_uuid(),
  kitchen_id uuid not null references public.kitchens(id) on delete cascade,
  name text not null check (length(trim(name)) >= 2),
  description text,
  -- Which section of the kitchen's page the dish sits in («رئيسي»، «حلو» …).
  section text not null default '',
  price numeric(10, 2) not null check (price >= 0),
  photo_url text,
  available boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists idx_kitchen_dishes_kitchen
  on public.kitchen_dishes (kitchen_id, sort_order);

-- ── Orders ─────────────────────────────────────────────────────────────────

create table if not exists public.kitchen_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kitchen_id uuid not null references public.kitchens(id) on delete restrict,
  items jsonb not null default '[]'::jsonb,
  subtotal numeric(10, 2) not null default 0 check (subtotal >= 0),
  delivery_fee numeric(10, 2) not null default 15 check (delivery_fee >= 0),
  service_fee numeric(10, 2) not null default 3 check (service_fee >= 0),
  discount numeric(10, 2) not null default 0 check (discount >= 0),
  total numeric(10, 2) not null default 0 check (total >= 0),
  -- Frozen at purchase time: changing the kitchen's rate later must not
  -- rewrite what this order owes the platform.
  commission_pct numeric(5, 2) not null default 0,
  commission_amount numeric(10, 2) not null default 0,
  address jsonb not null default '{}'::jsonb,
  payment_method text not null default 'cash'
    check (payment_method in ('cash', 'wallet', 'visa', 'instapay')),
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'preparing', 'on_the_way', 'delivered', 'cancelled', 'rejected')),
  slot_label text,
  scheduled_at timestamptz,
  notes text,
  coupon_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_kitchen_orders_user
  on public.kitchen_orders (user_id, created_at desc);
create index if not exists idx_kitchen_orders_kitchen
  on public.kitchen_orders (kitchen_id, created_at desc);

-- ── The customer projection ────────────────────────────────────────────────
-- A view, not a policy: it is the one place that decides which kitchen columns
-- a customer may see, and it deliberately leaves out phone, commission, the
-- application link and the pickup table entirely.

create or replace view public.kitchen_cards as
select
  k.id,
  k.name,
  k.area,
  k.city,
  k.description,
  k.cover_url,
  k.photo_urls,
  k.is_open,
  k.min_order,
  k.delivery_fee,
  k.prep_minutes,
  k.sort_order,
  k.created_at
from public.kitchens k
where k.status = 'active';

grant select on public.kitchen_cards to anon, authenticated;

-- ── RLS ────────────────────────────────────────────────────────────────────

alter table public.kitchen_applications enable row level security;
alter table public.kitchens enable row level security;
alter table public.kitchen_pickup enable row level security;
alter table public.kitchen_dishes enable row level security;
alter table public.kitchen_orders enable row level security;

-- Applications: written only through `submit_kitchen_application`, read and
-- judged by the operator. No anon policy at all, so a browser cannot list them.
drop policy if exists "admin reads kitchen applications" on public.kitchen_applications;
create policy "admin reads kitchen applications" on public.kitchen_applications
  for select using (is_admin());
drop policy if exists "admin updates kitchen applications" on public.kitchen_applications;
create policy "admin updates kitchen applications" on public.kitchen_applications
  for update using (is_admin()) with check (is_admin());

-- Kitchens: the operator owns the row; a customer reaches it only through the
-- `kitchen_cards` view.
drop policy if exists "admin writes kitchens" on public.kitchens;
create policy "admin writes kitchens" on public.kitchens
  for all using (is_admin()) with check (is_admin());

-- Pickup addresses: operator only. There is no customer policy and no captain
-- policy yet; the dispatch path will read it through a definer function.
drop policy if exists "admin writes kitchen pickup" on public.kitchen_pickup;
create policy "admin writes kitchen pickup" on public.kitchen_pickup
  for all using (is_admin()) with check (is_admin());

-- Dishes: readable by anyone while the kitchen is live, written by the operator.
drop policy if exists "dishes of a live kitchen are readable" on public.kitchen_dishes;
create policy "dishes of a live kitchen are readable" on public.kitchen_dishes
  for select using (
    exists (
      select 1 from public.kitchens k
      where k.id = kitchen_dishes.kitchen_id and k.status = 'active'
    )
  );
drop policy if exists "admin writes kitchen dishes" on public.kitchen_dishes;
create policy "admin writes kitchen dishes" on public.kitchen_dishes
  for all using (is_admin()) with check (is_admin());

-- Orders: the customer sees their own, the operator sees everything. Inserts
-- go through `place_kitchen_order` (security definer), so no insert policy.
drop policy if exists "read own kitchen orders" on public.kitchen_orders;
create policy "read own kitchen orders" on public.kitchen_orders
  for select using (user_id = auth.uid() or is_admin());
drop policy if exists "admin updates kitchen orders" on public.kitchen_orders;
create policy "admin updates kitchen orders" on public.kitchen_orders
  for update using (is_admin()) with check (is_admin());

-- ── updated_at ─────────────────────────────────────────────────────────────

create or replace function public.touch_kitchen_updated_at() returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trg_kitchens_updated_at on public.kitchens;
create trigger trg_kitchens_updated_at
  before update on public.kitchens
  for each row execute function public.touch_kitchen_updated_at();

drop trigger if exists trg_kitchen_orders_updated_at on public.kitchen_orders;
create trigger trg_kitchen_orders_updated_at
  before update on public.kitchen_orders
  for each row execute function public.touch_kitchen_updated_at();

-- ── RPC: submit an application (public form, no account needed) ────────────

create or replace function public.submit_kitchen_application(
  p_full_name text,
  p_phone text,
  p_area text,
  p_cooks text,
  p_photo_urls text[] default '{}',
  p_city text default 'الجيزة'
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_id uuid;
begin
  if length(trim(coalesce(p_full_name, ''))) < 2 then
    return jsonb_build_object('error', 'missing_name');
  end if;
  if length(v_phone) < 10 then
    return jsonb_build_object('error', 'invalid_phone');
  end if;
  if length(trim(coalesce(p_area, ''))) < 2 then
    return jsonb_build_object('error', 'missing_area');
  end if;
  if length(trim(coalesce(p_cooks, ''))) < 2 then
    return jsonb_build_object('error', 'missing_cooks');
  end if;

  -- One open application per phone per day: a double tap on a slow connection
  -- must not queue two kitchens for the operator to review.
  if exists (
    select 1 from public.kitchen_applications a
    where a.phone = v_phone
      and a.status = 'pending'
      and a.created_at > now() - interval '1 day'
  ) then
    return jsonb_build_object('error', 'already_pending');
  end if;

  insert into public.kitchen_applications (
    full_name, phone, area, city, cooks, photo_urls
  ) values (
    trim(p_full_name), v_phone, trim(p_area), coalesce(nullif(trim(p_city), ''), 'الجيزة'),
    trim(p_cooks), coalesce(p_photo_urls, '{}')
  ) returning id into v_id;

  return jsonb_build_object('application_id', v_id, 'status', 'pending');
end $$;

grant execute on function public.submit_kitchen_application(text, text, text, text, text[], text)
  to anon, authenticated;

-- ── RPC: approve / reject an application (operator) ────────────────────────

-- Re-running this file after an older 5-argument version would leave both
-- signatures in place and make every call ambiguous. Dropping the old one is a
-- no-op on a fresh database.
drop function if exists public.approve_kitchen_application(uuid, text, numeric, numeric, text);

create or replace function public.approve_kitchen_application(
  p_application_id uuid,
  p_name text default null,
  p_commission_pct numeric default 0,
  p_delivery_fee numeric default 15,
  p_street_address text default null,
  -- What the customer will read. The operator sees the cook's own words in the
  -- approve dialog and may correct them there; anything she wrote that is
  -- public under her name — including an address — passes a person first.
  p_description text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_app public.kitchen_applications%rowtype;
  v_kitchen_id uuid;
begin
  if not is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_app from public.kitchen_applications where id = p_application_id;
  if not found then
    return jsonb_build_object('error', 'application_not_found');
  end if;
  if v_app.status = 'approved' then
    return jsonb_build_object('error', 'already_approved');
  end if;

  insert into public.kitchens (
    application_id, name, cook_name, phone, area, city, description,
    photo_urls, cover_url, commission_pct, delivery_fee
  ) values (
    v_app.id,
    coalesce(nullif(trim(p_name), ''), v_app.full_name),
    v_app.full_name,
    v_app.phone,
    v_app.area,
    v_app.city,
    -- Silent truncation: a storefront blurb is a sentence or two, and an
    -- approver pasting a page should publish 500 characters, not the page.
    left(coalesce(nullif(trim(p_description), ''), v_app.cooks), 500),
    v_app.photo_urls,
    case when array_length(v_app.photo_urls, 1) > 0 then v_app.photo_urls[1] else null end,
    coalesce(p_commission_pct, 0),
    coalesce(p_delivery_fee, 15)
  ) returning id into v_kitchen_id;

  if p_street_address is not null and length(trim(p_street_address)) > 0 then
    insert into public.kitchen_pickup (kitchen_id, street_address)
    values (v_kitchen_id, trim(p_street_address))
    on conflict (kitchen_id) do update set street_address = excluded.street_address;
  end if;

  update public.kitchen_applications
    set status = 'approved', reviewed_at = now(), reviewed_by = auth.uid()
    where id = p_application_id;

  return jsonb_build_object('kitchen_id', v_kitchen_id, 'status', 'approved');
end $$;

grant execute on function public.approve_kitchen_application(uuid, text, numeric, numeric, text, text)
  to authenticated;
revoke execute on function public.approve_kitchen_application(uuid, text, numeric, numeric, text, text)
  from public, anon;

create or replace function public.reject_kitchen_application(
  p_application_id uuid,
  p_note text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if not is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  update public.kitchen_applications
    set status = 'rejected', admin_note = p_note, reviewed_at = now(), reviewed_by = auth.uid()
    where id = p_application_id and status <> 'approved';
  if not found then
    return jsonb_build_object('error', 'application_not_found');
  end if;
  return jsonb_build_object('status', 'rejected');
end $$;

grant execute on function public.reject_kitchen_application(uuid, text) to authenticated;
revoke execute on function public.reject_kitchen_application(uuid, text) from public, anon;

-- ── RPC: place an order (server-side receipt) ──────────────────────────────

create or replace function public.place_kitchen_order(
  p_kitchen_id uuid,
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
  v_kitchen public.kitchens%rowtype;
  v_subtotal numeric := 0;
  v_discount numeric := 0;
  v_total numeric;
  v_commission numeric;
  v_order_id uuid;
  v_item jsonb;
  v_price numeric;
  v_available boolean;
  v_coupon jsonb;
  v_existing jsonb;
  v_qty int;
begin
  if v_user_id is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_kitchen from public.kitchens
    where id = p_kitchen_id and status = 'active';
  if not found then
    return jsonb_build_object('error', 'kitchen_not_found');
  end if;
  if not v_kitchen.is_open then
    return jsonb_build_object('error', 'kitchen_closed');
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

  if p_idempotency_key is not null and p_idempotency_key <> '' then
    select response into v_existing
      from public.idempotency_keys
      where key = p_idempotency_key and user_id = v_user_id;
    if found then
      return v_existing;
    end if;
  end if;

  -- 1. Re-price every line from this kitchen's own menu.
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_qty := coalesce((v_item->>'qty')::int, 0);
    if v_qty <= 0 then
      return jsonb_build_object('error', 'invalid_qty');
    end if;
    select price, available into v_price, v_available
      from public.kitchen_dishes
      where id = (v_item->>'dish_id')::uuid and kitchen_id = p_kitchen_id;
    if v_price is null then
      return jsonb_build_object('error', 'dish_not_found', 'dish_id', v_item->>'dish_id');
    end if;
    if not v_available then
      return jsonb_build_object('error', 'dish_unavailable', 'dish_id', v_item->>'dish_id');
    end if;
    v_subtotal := v_subtotal + (v_price * v_qty);
  end loop;

  if v_subtotal <= 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;
  if v_subtotal < v_kitchen.min_order then
    return jsonb_build_object('error', 'below_min_order', 'min_order', v_kitchen.min_order);
  end if;

  -- 2. The coupon is judged by the one promo function, exactly like grocery.
  if p_coupon_code is not null and p_coupon_code <> '' then
    select to_jsonb(r) into v_coupon from public.validate_promo(p_coupon_code, v_subtotal) r;
    if coalesce((v_coupon->>'valid')::boolean, false) is true then
      v_discount := coalesce((v_coupon->>'discount')::numeric, 0);
    else
      return v_coupon;
    end if;
  end if;

  v_total := v_subtotal + v_kitchen.delivery_fee + v_kitchen.service_fee - v_discount;
  v_commission := round(v_subtotal * v_kitchen.commission_pct / 100.0, 2);

  insert into public.kitchen_orders (
    user_id, kitchen_id, items, subtotal, delivery_fee, service_fee, discount, total,
    commission_pct, commission_amount, address, payment_method, status,
    slot_label, scheduled_at, notes, coupon_code
  ) values (
    v_user_id, p_kitchen_id, p_items, v_subtotal, v_kitchen.delivery_fee,
    v_kitchen.service_fee, v_discount, v_total,
    v_kitchen.commission_pct, v_commission, p_address, p_payment_method, 'pending',
    p_delivery_slot, p_scheduled_at, p_notes, nullif(trim(p_coupon_code), '')
  ) returning id into v_order_id;

  if p_idempotency_key is not null and p_idempotency_key <> '' then
    insert into public.idempotency_keys (key, user_id, operation, response)
    values (
      p_idempotency_key, v_user_id, 'place_kitchen_order',
      jsonb_build_object(
        'order_id', v_order_id, 'subtotal', v_subtotal,
        'delivery_fee', v_kitchen.delivery_fee, 'service_fee', v_kitchen.service_fee,
        'discount', v_discount, 'total', v_total, 'status', 'pending'
      )
    )
    on conflict (key) do nothing;
  end if;

  return jsonb_build_object(
    'order_id', v_order_id,
    'subtotal', v_subtotal,
    'delivery_fee', v_kitchen.delivery_fee,
    'service_fee', v_kitchen.service_fee,
    'discount', v_discount,
    'total', v_total,
    'status', 'pending'
  );
end $$;

grant execute on function public.place_kitchen_order(
  uuid, jsonb, jsonb, text, text, text, text, timestamptz, text
) to authenticated;
revoke execute on function public.place_kitchen_order(
  uuid, jsonb, jsonb, text, text, text, text, timestamptz, text
) from public, anon;

-- ── Realtime ───────────────────────────────────────────────────────────────

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and tablename = 'kitchen_orders'
     ) then
    alter publication supabase_realtime add table public.kitchen_orders;
  end if;
end $$;

-- ── Seed: the «أكل» entry on the rider home ────────────────────────────────
-- The tile is a `services` row, so the operator can rename it, reorder it or
-- hide it from the admin panel without a release.

-- `name_en` is NOT NULL with no default: a version of this file that left it out
-- rolled the whole migration back on 23502. Every NOT NULL column without a
-- default is named here, and test/kitchen_insert_columns_test.dart fails if a
-- later edit drops one.
insert into public.services (code, name_ar, name_en, description, icon, sort_order, active)
select 'kitchens', 'أكل', 'Food', 'أكل بيتي من مطابخ فيصل يوصل لبابك', 'restaurant', 6, true
where not exists (select 1 from public.services where code = 'kitchens');

-- ── Storage: the cook's photos ─────────────────────────────────────────────
-- One public bucket. Public read because a kitchen's food photographs are the
-- storefront — a customer must see them without a signed URL — and because an
-- approved kitchen keeps using the same object as its cover.
--
-- Writing is the deliberate exception in this app: the application form is
-- open to a woman who has no account, so `anon` may insert, but only inside
-- `applications/`, only as an image, and only up to 5 MB. Nothing anonymous may
-- read the bucket listing, overwrite a file or delete one. The app names each
-- upload with a random UUID, so a public URL never carries the cook's name or
-- her file's original name.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('kitchen-photos', 'kitchen-photos', true, 5242880,
        array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

-- No SELECT policy on purpose.
-- A public bucket serves every object through /storage/v1/object/public/... with
-- no policy involved, so the storefront and the cover image keep working. What a
-- SELECT policy adds is the ability to LIST the bucket: measured on this project,
-- anon could list service-images and school-logos (names, sizes, mime types) purely
-- because each carries `using (bucket_id = '<bucket>')`. Anyone who can list can
-- see every cook's application photos. Admin screens read the object path from
-- kitchen_applications.photo_urls, so they never need to list either.
drop policy if exists "kitchen photos public read" on storage.objects;

-- The one anonymous write in the product: a photo attached to an application.
drop policy if exists "cook attaches photos to an application" on storage.objects;
create policy "cook attaches photos to an application" on storage.objects for insert
to anon, authenticated
with check (
  bucket_id = 'kitchen-photos'
  and (storage.foldername(name))[1] = 'applications'
);

drop policy if exists "admin uploads kitchen photos" on storage.objects;
create policy "admin uploads kitchen photos" on storage.objects for insert
to authenticated
with check (bucket_id = 'kitchen-photos' and is_admin());

drop policy if exists "admin removes kitchen photos" on storage.objects;
create policy "admin removes kitchen photos" on storage.objects for delete
to authenticated
using (bucket_id = 'kitchen-photos' and is_admin());
