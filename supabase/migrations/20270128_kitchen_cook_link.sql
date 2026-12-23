-- ═══════════════════════════════════════════════════════════════════════════
-- 20270128_kitchen_cook_link.sql — approval links the cook to her kitchen
-- ═══════════════════════════════════════════════════════════════════════════
-- Measured before this file (2026-12-23 02:15 UTC / 04:15 Cairo):
--
--   approve_kitchen_application wrote kitchens, kitchen_pickup and the
--   application status, and nothing else. It touched kitchen_members: no.
--   user_roles: no. users: no. The link between a cook and her kitchen lived
--   only in link_kitchen_member(), an admin RPC with no caller in either app,
--   so in production the one approved kitchen had 0 members and no account on
--   the platform could open its cook screens.
--
-- What this file makes true: approval is the whole act.
--
--   1. The application records the account it was linked to (user_id).
--   2. kitchen_members gets the (kitchen, user, owner) row.
--   3. user_roles gets role 'cook' status 'approved'.
--   4. users.role is set to 'cook' only when the account has no role at all
--      (role_selected false and no user_roles row other than cook). A captain
--      stays a captain; she gets the cook role beside it and chooses.
--   5. When the phone has no account yet, approval leaves a pending link keyed
--      by kitchen and phone, and the first sign-in with that phone claims it.
--
-- The membership role is 'owner', not 'cook': kitchen_members_role_check
-- allows ('owner','helper') and the member row is the kitchen's owner. 'cook'
-- is the user_role enum value, which is what user_roles holds.
--
-- Every function below is written as a full body on purpose. A patch script
-- that "adds a few lines" to a live function is how the next edit silently
-- drops a rule.
-- ═══════════════════════════════════════════════════════════════════════════

-- ───────────────────────────────────────────────────────────────────────────
-- 1. phone normalisation — one form for every comparison in this file
-- ───────────────────────────────────────────────────────────────────────────
-- users.phone is stored as the app sends it: '201090120268' for one account,
-- '01090120268' on an application. Every comparison normalises first, so a
-- mistyped separator cannot be the reason a cook is not found.

create or replace function public.normalize_phone(p_phone text)
returns text
language sql
immutable
set search_path = public, pg_temp
as $$
  select case
    when d = '' then null
    when left(d, 4) = '0020' then '20' || substr(d, 5)
    when left(d, 2) = '20' then d
    when left(d, 1) = '0' then '20' || ltrim(d, '0')
    when length(d) = 10 then '20' || d
    else d
  end
  from (select regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g') as d) s;
$$;

revoke all on function public.normalize_phone(text) from public, anon, authenticated;

-- ───────────────────────────────────────────────────────────────────────────
-- 2. "she has no role yet" — the one condition that allows an active flip
-- ───────────────────────────────────────────────────────────────────────────
-- A cook row already present does not count: that is the role this file is
-- granting, and a second approval must not be blocked by the first.

create or replace function public.user_has_no_role(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce((select role_selected from public.users where id = p_user_id), false) = false
     and not exists (
       select 1 from public.user_roles
       where user_id = p_user_id and role <> 'cook'
     );
$$;

revoke all on function public.user_has_no_role(uuid) from public, anon, authenticated;

-- ───────────────────────────────────────────────────────────────────────────
-- 3. the pending link — a membership waiting for its account
-- ───────────────────────────────────────────────────────────────────────────
-- Keyed by kitchen and phone, never by a phone on kitchen_members: once the
-- membership exists it is by user id, and that is the whole point.
--
-- One open link per kitchen and phone. claimed_at marks the link spent, so a
-- later sign-in by the same phone cannot re-grant a kitchen the admin removed.

create table if not exists public.kitchen_pending_members (
  id               uuid primary key default gen_random_uuid(),
  kitchen_id       uuid not null references public.kitchens(id) on delete cascade,
  phone            text not null,
  role             text not null default 'owner' check (role in ('owner','helper')),
  application_id   uuid references public.kitchen_applications(id) on delete set null,
  created_at       timestamptz not null default now(),
  claimed_at       timestamptz,
  claimed_user_id  uuid references public.users(id) on delete set null
);

create unique index if not exists kitchen_pending_members_open_uniq
  on public.kitchen_pending_members (kitchen_id, phone)
  where claimed_at is null;

create index if not exists kitchen_pending_members_phone_idx
  on public.kitchen_pending_members (phone)
  where claimed_at is null;

alter table public.kitchen_pending_members enable row level security;

drop policy if exists "admin reads pending kitchen links" on public.kitchen_pending_members;
create policy "admin reads pending kitchen links"
  on public.kitchen_pending_members for select
  to authenticated
  using (public.is_admin());

drop policy if exists "admin removes pending kitchen links" on public.kitchen_pending_members;
create policy "admin removes pending kitchen links"
  on public.kitchen_pending_members for delete
  to authenticated
  using (public.is_admin());

revoke all on public.kitchen_pending_members from public, anon;
grant select, delete on public.kitchen_pending_members to authenticated;

-- ───────────────────────────────────────────────────────────────────────────
-- 4. the claim — first sign-in with that phone takes the waiting kitchen
-- ───────────────────────────────────────────────────────────────────────────
-- Not callable by any client: execute is revoked from public, anon and
-- authenticated, and the trigger below is the only caller. It takes a user id
-- as an argument, so granting it would let any signed-in caller claim another
-- person's kitchen.

create or replace function public.claim_kitchen_pending_members(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_phone text;
  v_claimed int := 0;
  v_empty boolean;
  v_made_active boolean := false;
  r record;
begin
  select public.normalize_phone(phone) into v_phone
  from public.users where id = p_user_id;

  if v_phone is null then
    return jsonb_build_object('claimed', 0);
  end if;

  -- Read before the cook row is inserted: after it, "no role" would be false
  -- by this file's own definition.
  v_empty := public.user_has_no_role(p_user_id);

  for r in
    select id, kitchen_id, role
    from public.kitchen_pending_members
    where claimed_at is null and phone = v_phone
    for update
  loop
    insert into public.kitchen_members (kitchen_id, user_id, role)
    values (r.kitchen_id, p_user_id, r.role)
    on conflict (kitchen_id, user_id) do nothing;

    insert into public.user_roles (user_id, role, active, status)
    values (p_user_id, 'cook', false, 'approved')
    on conflict (user_id, role) do update set status = 'approved';

    update public.kitchen_pending_members
       set claimed_at = now(), claimed_user_id = p_user_id
     where id = r.id;

    v_claimed := v_claimed + 1;
  end loop;

  if v_claimed > 0 and v_empty then
    update public.users set role = 'cook', role_selected = true where id = p_user_id;
    update public.user_roles set active = (role = 'cook') where user_id = p_user_id;
    v_made_active := true;
  end if;

  return jsonb_build_object('claimed', v_claimed, 'made_active', v_made_active);
end $$;

revoke all on function public.claim_kitchen_pending_members(uuid) from public, anon, authenticated;

create or replace function public.trg_claim_kitchen_pending()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  perform public.claim_kitchen_pending_members(new.id);
  return new;
end $$;

revoke all on function public.trg_claim_kitchen_pending() from public, anon, authenticated;

drop trigger if exists claim_kitchen_pending_on_signup on public.users;
create trigger claim_kitchen_pending_on_signup
  after insert on public.users
  for each row execute function public.trg_claim_kitchen_pending();

-- A phone corrected after signup (the app can update it) claims the same way.
drop trigger if exists claim_kitchen_pending_on_phone on public.users;
create trigger claim_kitchen_pending_on_phone
  after update of phone on public.users
  for each row
  when (new.phone is distinct from old.phone)
  execute function public.trg_claim_kitchen_pending();

-- ───────────────────────────────────────────────────────────────────────────
-- 5. the application records the account it was linked to
-- ───────────────────────────────────────────────────────────────────────────

alter table public.kitchen_applications
  add column if not exists user_id uuid references public.users(id) on delete set null;

create index if not exists kitchen_applications_user_idx
  on public.kitchen_applications (user_id);

-- ───────────────────────────────────────────────────────────────────────────
-- 6. approval — the whole act
-- ───────────────────────────────────────────────────────────────────────────
-- Same signature, same grants, same first three return keys, so the panel
-- keeps working. The new keys say what happened to the link and to her active
-- role, so the panel can tell the admin instead of guessing:
--
--   linked                  true when an account was found and linked
--   user_id                 that account
--   pending_link            true when the phone has no account and a link waits
--   active_role_changed     true when she had no role and is now an active cook
--   active_role_left_alone  true when she already had a role and it was kept
--   hint                    the Arabic line for the panel

create or replace function public.approve_kitchen_application(
  p_application_id uuid,
  p_name text default null,
  p_commission_pct numeric default 0,
  p_delivery_fee numeric default 15,
  p_street_address text default null,
  p_description text default null,
  p_lat double precision default null,
  p_lng double precision default null
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_app public.kitchen_applications%rowtype;
  v_kitchen_id uuid;
  v_street text;
  v_lat double precision;
  v_lng double precision;
  v_phone text;
  v_user_id uuid;
  v_pending boolean := false;
  v_made_active boolean := false;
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

  -- The cook's own address and pin. The parameters remain as overrides for a
  -- correction, but they are no longer what the dialog collects, and an empty
  -- application cannot be approved on the operator's guesswork.
  v_street := coalesce(nullif(btrim(coalesce(p_street_address, '')), ''), v_app.street_address);
  v_lat := coalesce(p_lat, v_app.lat);
  v_lng := coalesce(p_lng, v_app.lng);

  if v_street is null or btrim(v_street) = '' or v_lat is null or v_lng is null then
    return jsonb_build_object('error', 'missing_pickup_point',
      'hint', 'this application has no address or no pin; correct it before approving');
  end if;

  -- The phone is the identity this approval links on. An application whose
  -- phone has no digits cannot be linked or waited on, and approving it would
  -- create a kitchen nobody can enter. Stop before the kitchen exists.
  v_phone := public.normalize_phone(v_app.phone);
  if v_phone is null then
    return jsonb_build_object('error', 'missing_phone',
      'hint', 'this application has no usable phone number; correct it before approving');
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

  insert into public.kitchen_pickup (kitchen_id, street_address, lat, lng)
  values (v_kitchen_id, btrim(v_street), v_lat, v_lng)
  on conflict (kitchen_id) do update
    set street_address = excluded.street_address,
        lat = excluded.lat,
        lng = excluded.lng,
        updated_at = now();

  update public.kitchen_applications
    set status = 'approved', reviewed_at = now(), reviewed_by = auth.uid()
    where id = p_application_id;

  -- ── the link ──────────────────────────────────────────────────────────────
  -- A deleted account is not an account: it does not take a kitchen.
  select u.id into v_user_id
  from public.users u
  where u.deleted_at is null
    and public.normalize_phone(u.phone) = v_phone
  limit 1;

  if v_user_id is not null then
    update public.kitchen_applications set user_id = v_user_id where id = v_app.id;

    insert into public.kitchen_members (kitchen_id, user_id, role)
    values (v_kitchen_id, v_user_id, 'owner')
    on conflict (kitchen_id, user_id) do nothing;

    insert into public.user_roles (user_id, role, active, status)
    values (v_user_id, 'cook', false, 'approved')
    on conflict (user_id, role) do update set status = 'approved';

    -- Read before the cook row above could matter: an account that already
    -- holds a role keeps it. This is the only place an active role moves, and
    -- it only moves when there was nothing to overwrite.
    v_made_active := public.user_has_no_role(v_user_id);
    if v_made_active then
      update public.users set role = 'cook', role_selected = true where id = v_user_id;
      update public.user_roles set active = (role = 'cook') where user_id = v_user_id;
    end if;
  else
    insert into public.kitchen_pending_members (kitchen_id, phone, role, application_id)
    values (v_kitchen_id, v_phone, 'owner', v_app.id)
    on conflict (kitchen_id, phone) where claimed_at is null do nothing;
    v_pending := true;
  end if;

  return jsonb_build_object(
    'kitchen_id', v_kitchen_id,
    'status', 'approved',
    'has_pickup_point', true,
    'linked', v_user_id is not null,
    'user_id', v_user_id,
    'pending_link', v_pending,
    'active_role_changed', v_made_active,
    'active_role_left_alone', (v_user_id is not null and not v_made_active),
    'hint', case
      when v_user_id is not null and not v_made_active
        then 'اتضافت طباخة — تقدر تحوّل لها من حسابها'
      when v_user_id is null
        then 'الست لسه مسجلتش دخول — هتتربط أول ما تدخل بنفس الرقم'
      else null
    end
  );
end $$;

revoke all on function public.approve_kitchen_application(uuid, text, numeric, numeric, text, text, double precision, double precision) from public, anon;
grant execute on function public.approve_kitchen_application(uuid, text, numeric, numeric, text, text, double precision, double precision) to authenticated, service_role;

-- ───────────────────────────────────────────────────────────────────────────
-- 7. link_kitchen_member — the same guard on the manual path
-- ───────────────────────────────────────────────────────────────────────────
-- This RPC is the other writer of kitchen_members, and it could do exactly
-- what approval no longer does: p_make_active overwrote users.role for anyone,
-- including a captain, with no way back (her account has no user_roles row to
-- switch to). It now flips an active role only when the account has none, and
-- says so in its return value.

create or replace function public.link_kitchen_member(
  p_kitchen_id uuid,
  p_phone text,
  p_make_active boolean default true
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_phone text := public.normalize_phone(p_phone);
  v_user_id uuid;
  v_made_active boolean := false;
begin
  if not is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  if not exists (select 1 from public.kitchens where id = p_kitchen_id) then
    return jsonb_build_object('error', 'kitchen_not_found');
  end if;
  if v_phone is null then
    return jsonb_build_object('error', 'missing_phone');
  end if;

  select u.id into v_user_id
  from public.users u
  where u.deleted_at is null
    and public.normalize_phone(u.phone) = v_phone
  limit 1;

  if v_user_id is null then
    return jsonb_build_object('error', 'user_not_found',
      'hint', 'الست لسه مسجلتش دخول بنفس الرقم');
  end if;

  insert into public.kitchen_members (kitchen_id, user_id, role)
  values (p_kitchen_id, v_user_id, 'owner')
  on conflict (kitchen_id, user_id) do nothing;

  insert into public.user_roles (user_id, role, active, status)
  values (v_user_id, 'cook', false, 'approved')
  on conflict (user_id, role) do update set status = 'approved';

  if p_make_active then
    v_made_active := public.user_has_no_role(v_user_id);
    if v_made_active then
      update public.users set role = 'cook', role_selected = true where id = v_user_id;
      update public.user_roles set active = (role = 'cook') where user_id = v_user_id;
    end if;
  end if;

  return jsonb_build_object(
    'kitchen_id', p_kitchen_id,
    'user_id', v_user_id,
    'active_role_changed', v_made_active,
    'active_role_left_alone', (p_make_active and not v_made_active),
    'hint', case when p_make_active and not v_made_active
      then 'اتضافت طباخة — تقدر تحوّل لها من حسابها' else null end
  );
end $$;

revoke all on function public.link_kitchen_member(uuid, text, boolean) from public, anon;
grant execute on function public.link_kitchen_member(uuid, text, boolean) to authenticated, service_role;

-- ───────────────────────────────────────────────────────────────────────────
-- 8. who is linked to which kitchen, and when — the panel's read
-- ───────────────────────────────────────────────────────────────────────────
-- security_invoker, so it shows what the caller is allowed to see and not
-- what the view's owner is. Admins read every row; nobody else reads any.

create or replace view public.kitchen_links
with (security_invoker = true) as
select
  m.kitchen_id,
  k.name            as kitchen_name,
  m.user_id,
  u.phone,
  m.role            as member_role,
  m.created_at      as at,
  'linked'::text    as state
from public.kitchen_members m
join public.kitchens k on k.id = m.kitchen_id
left join public.users u on u.id = m.user_id
union all
select
  p.kitchen_id,
  k.name            as kitchen_name,
  null::uuid        as user_id,
  p.phone,
  p.role            as member_role,
  p.created_at      as at,
  'pending'::text   as state
from public.kitchen_pending_members p
join public.kitchens k on k.id = p.kitchen_id
where p.claimed_at is null;

revoke all on public.kitchen_links from public, anon;
grant select on public.kitchen_links to authenticated;
