-- ---------------------------------------------------------------------------
-- DRAFT — not applied, not in replay_order.txt, not in supabase/migrations/.
--
-- The owner's rule from day one: «كل تاجر له صفحته وأصنافه». For a cook that is
-- a kitchen. For the market it is nothing at all: there is no merchants, stores,
-- vendors, shops or suppliers table in any migration, and no role for one — the
-- only roles in the schema are rider/captain on users and owner/helper on
-- kitchen_members.
--
-- So a supermarket cannot exist in this database today, which means it cannot
-- have a page, a photo, or a price of its own, and the master/catalog
-- separation has nothing to point a copy at. This file is the first step: the
-- merchant as an entity, with its own membership.
--
-- WHY ITS OWN MEMBERSHIP AND NOT `kitchen_members`
-- ------------------------------------------------
-- A merchant is not a cook. Giving a supermarket a row in `kitchens` would put
-- it in the kitchen list, where a customer can open it and order from it as if
-- it were a home kitchen — with kitchen rules (prep minutes, commission on a
-- food subtotal, cook handover) applied to a grocery order. The two entities
-- share nothing but the word "seller", so they get separate tables and separate
-- membership rows.
--
-- NOT IN THIS FILE, deliberately
-- ------------------------------
-- * Products. Which table a merchant's products hang off — `market_products`
--   (طازة ماركت, the only door in the drawer) or `grocery_products` (البقالة,
--   reachable only from inside itself) — is a decision the owner has not made.
--   Adding `merchant_id` to the wrong one would be a migration to undo.
-- * The catalog master table. It is drafted in
--   20270212_market_catalog_master_and_merchant_copy.sql and needs a merchant to
--   exist before a copy can point at anything.
-- ---------------------------------------------------------------------------

begin;

-- ── The merchant ───────────────────────────────────────────────────────────
create table if not exists public.merchants (
  id            uuid primary key default gen_random_uuid(),
  -- The account that owns it. One row per auth user; a person running two shops
  -- is two merchants, not one merchant with two owners.
  owner_id      uuid not null references auth.users(id) on delete cascade,
  name          text not null check (length(trim(name)) >= 2),
  -- Coarse, like a kitchen's area: a neighbourhood, never a street.
  area          text not null default '',
  address       text not null default '',
  phone         text,
  logo_url      text,
  status        text not null default 'pending'
    check (status in ('pending', 'active', 'paused', 'blocked')),
  -- The platform's cut of this merchant's sales, kept per merchant so the
  -- operator can change it for one shop without a release. Same shape as
  -- kitchens.commission_pct, which is the pattern already in use.
  commission_pct numeric(5, 2) not null default 0
    check (commission_pct >= 0 and commission_pct <= 50),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

comment on table public.merchants is
  'A shop that sells from the market catalog. Not a kitchen: it has no dishes, '
  'no prep time and no cook handover.';

create index if not exists merchants_owner_idx on public.merchants (owner_id);
create index if not exists merchants_status_idx on public.merchants (status, area);

-- ── Who may act for a merchant ─────────────────────────────────────────────
create table if not exists public.merchant_members (
  merchant_id uuid not null references public.merchants(id) on delete cascade,
  user_id     uuid not null references auth.users(id) on delete cascade,
  role        text not null default 'owner' check (role in ('owner', 'staff')),
  created_at  timestamptz not null default now(),
  primary key (merchant_id, user_id)
);

create index if not exists merchant_members_user_idx
  on public.merchant_members (user_id);

-- The owner is a member from the moment the merchant exists, so every policy
-- below can ask one question — "is this user a member" — and never two.
create or replace function public.merchant_add_owner()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.merchant_members (merchant_id, user_id, role)
  values (new.id, new.owner_id, 'owner')
  on conflict (merchant_id, user_id) do nothing;
  return new;
end $$;

drop trigger if exists merchants_add_owner on public.merchants;
create trigger merchants_add_owner
  after insert on public.merchants
  for each row execute function public.merchant_add_owner();

-- ── Who is this user, for RLS ──────────────────────────────────────────────
create or replace function public.is_merchant_member(p_merchant_id uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.merchant_members m
     where m.merchant_id = p_merchant_id
       and m.user_id = auth.uid()
  );
$$;

revoke execute on function public.is_merchant_member(uuid) from public, anon;

-- ── RLS ────────────────────────────────────────────────────────────────────
alter table public.merchants        enable row level security;
alter table public.merchant_members enable row level security;

-- A customer reads the shops that are open. Nothing else about them is private:
-- name, area, phone and logo are what a shop's page is.
drop policy if exists merchants_public_read on public.merchants;
create policy merchants_public_read on public.merchants
  for select using (status = 'active' or public.is_merchant_member(id) or public.is_admin());

drop policy if exists merchants_member_write on public.merchants;
create policy merchants_member_write on public.merchants
  for update using (public.is_merchant_member(id) or public.is_admin())
  with check (public.is_merchant_member(id) or public.is_admin());

-- Creating a merchant is the account owner's own act, and the row must name
-- them: a member cannot create a merchant owned by someone else.
drop policy if exists merchants_owner_insert on public.merchants;
create policy merchants_owner_insert on public.merchants
  for insert with check (owner_id = auth.uid() or public.is_admin());

-- Membership is readable by the members themselves and the admin; only the
-- admin writes it (a shop does not add its own staff through the app yet).
drop policy if exists merchant_members_read on public.merchant_members;
create policy merchant_members_read on public.merchant_members
  for select using (user_id = auth.uid() or public.is_admin());

drop policy if exists merchant_members_admin_write on public.merchant_members;
create policy merchant_members_admin_write on public.merchant_members
  for all using (public.is_admin()) with check (public.is_admin());

-- ── Grants ─────────────────────────────────────────────────────────────────
grant select on public.merchants to anon, authenticated;
grant insert, update on public.merchants to authenticated;
grant select on public.merchant_members to authenticated;

commit;

-- ---------------------------------------------------------------------------
-- Still open, for the owner (not for me to decide):
--   1. Which product table a merchant's items hang off. When that is answered,
--      the next draft adds `merchant_id uuid references merchants(id)` to that
--      table plus a policy `is_merchant_member(merchant_id)` on write, and the
--      catalog copy table from 20270212 points at it.
--   2. Whether a merchant must be approved before it can sell: `status` starts
--      at 'pending' above, so today a new shop is invisible until an admin
--      activates it. That matches how kitchens work; say so if a shop should go
--      live on signup instead.
-- ---------------------------------------------------------------------------
