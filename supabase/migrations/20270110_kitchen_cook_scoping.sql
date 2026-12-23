-- ═══════════════════════════════════════════════════════════════════════════
-- 20270110_kitchen_cook_scoping.sql — a cook sees her kitchen, and only hers
-- ═══════════════════════════════════════════════════════════════════════════
-- The owner decided the cook receives her orders on a screen of her own, so the
-- cook is a role, not a phone number the operator rings.
--
-- The role value itself was added by 20270109, alone, because Postgres refuses
-- to use a new enum value in the transaction that adds it. This file is
-- everything else, and it is where the risk lives: a cook must see and move her
-- own kitchen's orders and nothing else.
--
-- That scoping is enforced by membership (`kitchen_members`), not by the role
-- value, so a woman who is also a rider keeps both, and a second cook can be
-- added to a busy kitchen without inventing a new role. The role value only
-- decides what the app opens.
--
-- Deliberate omissions, so nobody assumes otherwise later:
--   * A cook cannot read or write `kitchen_pickup`. Her address is hers, but a
--     wrong coordinate breaks dispatch for every order, so the point stays with
--     the operator until there is a reason to hand it over.
--   * A cook cannot UPDATE her `kitchens` row directly. That row holds the
--     commission and the delivery fee; she gets `set_kitchen_open()` for the one
--     field that is genuinely hers, the closed-today switch.
--   * A cook cannot UPDATE `kitchen_orders` directly either. Status moves
--     through `set_kitchen_order_status()`, which enforces the transitions, so
--     an order cannot jump from pending to delivered.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. Refuse to run out of order ─────────────────────────────────────────
-- Everything below is plpgsql, and plpgsql does not resolve a body until the
-- function is called. So a file that is missing its dependencies does not fail
-- here — it creates functions that look fine and break the first time a cook
-- presses a button, hours later, with a real order in front of her. Two of this
-- file's dependencies are that kind:
--
--   20270108 adds kitchen_orders.request_id / dispatched_at / escalated_at and
--            kitchen_dispatch_timeout_minutes(); dispatch_kitchen_order reads
--            all four.
--   20270109 adds 'cook' to the user_role enum; link_kitchen_member writes it,
--            and an enum value added in the same transaction cannot be used.
--
-- Checking them here turns a silent runtime break into a stopped migration,
-- which is the only failure shape worth having at this hour.
do $$
begin
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'kitchen_orders'
       and column_name = 'request_id'
  ) then
    raise exception using
      errcode = 'P0001',
      message = '20270110 requires 20270108_kitchen_dispatch (kitchen_orders.request_id is missing). Apply 20270108 first.';
  end if;

  if not exists (
    select 1 from pg_enum e join pg_type t on t.oid = e.enumtypid
     where t.typname = 'user_role' and e.enumlabel = 'cook'
  ) then
    raise exception using
      errcode = 'P0001',
      message = '20270110 requires 20270109_kitchen_cook_role (the user_role enum has no value ''cook''). Apply 20270109 first, in its own transaction.';
  end if;
end $$;

-- ── 2. Who belongs to which kitchen ────────────────────────────────────────

create table if not exists public.kitchen_members (
  kitchen_id uuid not null references public.kitchens(id) on delete cascade,
  user_id uuid not null references public.users(id) on delete cascade,
  role text not null default 'owner' check (role in ('owner', 'helper')),
  created_at timestamptz not null default now(),
  primary key (kitchen_id, user_id)
);

create index if not exists idx_kitchen_members_user on public.kitchen_members (user_id);

alter table public.kitchen_members enable row level security;

drop policy if exists "a cook sees her own kitchens" on public.kitchen_members;
create policy "a cook sees her own kitchens" on public.kitchen_members
  for select using (user_id = auth.uid() or is_admin());

drop policy if exists "admin writes kitchen members" on public.kitchen_members;
create policy "admin writes kitchen members" on public.kitchen_members
  for all using (is_admin()) with check (is_admin());

-- Definer, so a policy never depends on `kitchen_members`' own RLS and a caller
-- cannot widen the answer by writing a row first.
create or replace function public.is_kitchen_member(p_kitchen_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.kitchen_members
    where kitchen_id = p_kitchen_id and user_id = auth.uid()
  );
$$;

revoke all on function public.is_kitchen_member(uuid) from public, anon;
grant execute on function public.is_kitchen_member(uuid) to authenticated;

-- ── 3. Attaching her account to her kitchen (operator) ─────────────────────
-- The application collects a phone; the account is created when she signs in
-- with that phone. This is the one step that joins them, and only the operator
-- can run it, so a stranger cannot claim a kitchen by typing its id.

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
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_user_id uuid;
begin
  if not is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  if not exists (select 1 from public.kitchens where id = p_kitchen_id) then
    return jsonb_build_object('error', 'kitchen_not_found');
  end if;

  -- Phones are stored as the app sends them; accept either 01… or 201…
  select id into v_user_id
    from public.users
    where regexp_replace(phone, '[^0-9]', '', 'g') in (v_phone, '20' || ltrim(v_phone, '0'))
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
    update public.users set role = 'cook', role_selected = true where id = v_user_id;
    update public.user_roles set active = (role = 'cook') where user_id = v_user_id;
  end if;

  return jsonb_build_object('kitchen_id', p_kitchen_id, 'user_id', v_user_id);
end $$;

revoke all on function public.link_kitchen_member(uuid, text, boolean) from public, anon;
grant execute on function public.link_kitchen_member(uuid, text, boolean) to authenticated;

-- ── 4. What a cook may read ────────────────────────────────────────────────

drop policy if exists "a cook reads her kitchen orders" on public.kitchen_orders;
create policy "a cook reads her kitchen orders" on public.kitchen_orders
  for select using (is_kitchen_member(kitchen_id) or user_id = auth.uid() or is_admin());

-- No update policy for a cook on purpose: status moves through the function.

drop policy if exists "a cook writes her kitchen dishes" on public.kitchen_dishes;
create policy "a cook writes her kitchen dishes" on public.kitchen_dishes
  for all using (is_kitchen_member(kitchen_id) or is_admin())
  with check (is_kitchen_member(kitchen_id) or is_admin());

-- ── 5. What a cook may do ──────────────────────────────────────────────────

create or replace function public.set_kitchen_open(p_kitchen_id uuid, p_open boolean)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not (is_admin() or is_kitchen_member(p_kitchen_id)) then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  update public.kitchens set is_open = p_open where id = p_kitchen_id;
  if not found then
    return jsonb_build_object('error', 'kitchen_not_found');
  end if;
  return jsonb_build_object('kitchen_id', p_kitchen_id, 'is_open', p_open);
end $$;

revoke all on function public.set_kitchen_open(uuid, boolean) from public, anon;
grant execute on function public.set_kitchen_open(uuid, boolean) to authenticated;

create or replace function public.set_kitchen_order_status(p_order_id uuid, p_status text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order public.kitchen_orders%rowtype;
  v_allowed boolean;
begin
  select * into v_order from public.kitchen_orders where id = p_order_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;
  if not (is_admin() or is_kitchen_member(v_order.kitchen_id)) then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  -- The whole transition table, in one place, so no screen can invent a jump.
  v_allowed := case v_order.status
    when 'pending' then p_status in ('accepted', 'rejected', 'cancelled')
    when 'accepted' then p_status in ('preparing', 'cancelled')
    when 'preparing' then p_status in ('cancelled')
    when 'dispatching' then p_status in ('on_the_way', 'delivered', 'cancelled')
    when 'dispatch_stalled' then p_status in ('on_the_way', 'delivered', 'cancelled')
    when 'on_the_way' then p_status in ('delivered')
    else false
  end;

  if not v_allowed then
    return jsonb_build_object('error', 'invalid_transition', 'from', v_order.status, 'to', p_status);
  end if;

  update public.kitchen_orders set status = p_status where id = p_order_id;
  return jsonb_build_object('order_id', p_order_id, 'status', p_status);
end $$;

revoke all on function public.set_kitchen_order_status(uuid, text) from public, anon;
grant execute on function public.set_kitchen_order_status(uuid, text) to authenticated;

-- ── 6. The dispatch button, now reachable by the cook too ──────────────────
-- Same function the operator button calls. Only the guard changes: a member of
-- the kitchen may dispatch her own order.

create or replace function public.dispatch_kitchen_order(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order public.kitchen_orders%rowtype;
  v_pickup public.kitchen_pickup%rowtype;
  v_service_type uuid;
  v_request_id uuid;
begin
  select * into v_order from public.kitchen_orders where id = p_order_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;
  if not (is_admin() or is_kitchen_member(v_order.kitchen_id)) then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  if v_order.request_id is not null then
    return jsonb_build_object('error', 'already_dispatched', 'request_id', v_order.request_id);
  end if;
  if v_order.status not in ('pending', 'accepted', 'preparing') then
    return jsonb_build_object('error', 'not_dispatchable', 'status', v_order.status);
  end if;

  select * into v_pickup from public.kitchen_pickup where kitchen_id = v_order.kitchen_id;
  if not found or v_pickup.lat is null or v_pickup.lng is null then
    return jsonb_build_object('error', 'missing_pickup_point');
  end if;

  select id into v_service_type from public.service_types where code = 'kitchen_delivery';
  if v_service_type is null then
    return jsonb_build_object('error', 'missing_service_type');
  end if;

  insert into public.requests (
    rider_id, service_type_id, variant,
    pickup_lat, pickup_lng, pickup_address,
    drop_address, notes,
    suggested_price, rider_price, status
  ) values (
    v_order.user_id, v_service_type, 'kitchen',
    v_pickup.lat, v_pickup.lng, v_pickup.street_address,
    coalesce(v_order.address->>'details', ''), v_order.notes,
    v_order.delivery_fee, v_order.delivery_fee, 'searching'
  ) returning id into v_request_id;

  update public.kitchen_orders
    set request_id = v_request_id,
        status = 'dispatching',
        dispatched_at = now(),
        escalated_at = null
    where id = p_order_id;

  return jsonb_build_object(
    'request_id', v_request_id,
    'status', 'dispatching',
    'price', v_order.delivery_fee,
    'timeout_minutes', public.kitchen_dispatch_timeout_minutes()
  );
end $$;

grant execute on function public.dispatch_kitchen_order(uuid) to authenticated;
revoke execute on function public.dispatch_kitchen_order(uuid) from public, anon;

-- ── 7. Her own row, and her kitchens, for the app's first screen ──────────

create or replace function public.my_kitchens()
returns table (kitchen_id uuid, name text, area text, is_open boolean, member_role text)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select k.id, k.name, k.area, k.is_open, m.role
  from public.kitchen_members m
  join public.kitchens k on k.id = m.kitchen_id
  where m.user_id = auth.uid()
  order by k.name;
$$;

revoke all on function public.my_kitchens() from public, anon;
grant execute on function public.my_kitchens() to authenticated;
