-- ═══════════════════════════════════════════════════════════════════════════
-- 20270178_order_chat.sql — the parties on an order talking to each other
-- ═══════════════════════════════════════════════════════════════════════════
-- «شات بين الطالب والطباخة وبين الطباخة والكابتن او المندوب وبين الطالب والمندوب»
-- and then «الشات يكون مسجل فى الرحلة»: the conversation is part of the order's
-- record.
--
-- Rules this file enforces:
--   1. A participant sees only the pairs they are in. The cook never sees what
--      the customer and the captain say to each other. Rides already have this
--      in `public.messages` (rider ↔ captain); this is the same idea, pairwise,
--      for every order kind.
--   2. Read for ever, attached to the order. Nobody deletes it; the admin reads
--      everything because he arbitrates.
--   3. Writing is open while the order is live and closes when it is delivered.
--      Read access never depends on that: a finished order keeps its record.
--   4. A message the admin sends is `sender_role = 'support'`, so it renders as
--      «الدعم» and never as one of the parties. Nobody can put words in a
--      party's mouth, and no client can claim a role it does not hold on that
--      order — the role is checked against the order, not trusted from the app.
--
-- Idempotent: re-running the file is a no-op.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. What role does this user hold on this order? ────────────────────────
-- The single source of truth for "who is this on that order". Returns null when
-- the user is not a party at all.

create or replace function public.order_party_role(
  p_order_kind text,
  p_order_id uuid,
  p_user uuid
) returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  found text;
begin
  if p_user is null or p_order_id is null then
    return null;
  end if;

  if p_order_kind = 'ride' then
    if exists (select 1 from public.requests r where r.id = p_order_id and r.rider_id = p_user) then
      return 'customer';
    end if;
    if exists (select 1 from public.trips t where t.request_id = p_order_id and t.captain_id = p_user) then
      return 'courier';
    end if;
    return null;
  end if;

  if p_order_kind = 'kitchen' then
    if exists (select 1 from public.kitchen_orders o where o.id = p_order_id and o.user_id = p_user) then
      return 'customer';
    end if;
    if exists (
      select 1
        from public.kitchen_orders o
        join public.kitchen_members m on m.kitchen_id = o.kitchen_id
       where o.id = p_order_id and m.user_id = p_user and m.role = 'owner'
    ) then
      return 'cook';
    end if;
    -- The food courier is the captain of the request the kitchen dispatch made.
    if exists (
      select 1
        from public.kitchen_orders o
        join public.trips t on t.request_id = o.request_id
       where o.id = p_order_id and t.captain_id = p_user
    ) then
      return 'courier';
    end if;
    return null;
  end if;

  if p_order_kind = 'shipment' then
    if exists (select 1 from public.shipments s where s.id = p_order_id and s.rider_id = p_user) then
      return 'customer';
    end if;
    if exists (select 1 from public.shipments s where s.id = p_order_id and s.carrier_id = p_user) then
      return 'courier';
    end if;
    return null;
  end if;

  if p_order_kind = 'grocery' then
    -- A grocery order records no carrier today, so the courier pair cannot
    -- exist for it yet. The customer half is real and works.
    if exists (select 1 from public.grocery_orders g where g.id = p_order_id and g.user_id = p_user) then
      return 'customer';
    end if;
    return null;
  end if;

  if p_order_kind = 'school' then
    if exists (select 1 from public.school_invoices i where i.id = p_order_id and i.guardian_id = p_user) then
      return 'customer';
    end if;
    return null;
  end if;

  return null;
end;
$$;

comment on function public.order_party_role(text, uuid, uuid) is
  'customer | cook | courier | null for this user on this order. Security definer so the chat policies ask once instead of repeating five joins.';

revoke execute on function public.order_party_role(text, uuid, uuid) from anon;

-- ── 2. May the parties still write? ────────────────────────────────────────
-- Read never depends on this. It only gates new messages: live order, open
-- thread; delivered order, read-only record, and the app offers support instead.

create or replace function public.order_chat_open(
  p_order_kind text,
  p_order_id uuid
) returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  state text;
begin
  if p_order_id is null then
    return false;
  end if;

  if p_order_kind = 'ride' then
    select r.status::text into state from public.requests r where r.id = p_order_id;
    return coalesce(state, '') not in
      ('completed', 'cancelled', 'canceled', 'expired', 'rejected', 'failed', 'refunded');
  end if;

  if p_order_kind = 'kitchen' then
    select o.status into state from public.kitchen_orders o where o.id = p_order_id;
    return coalesce(state, '') not in ('delivered', 'cancelled', 'rejected');
  end if;

  if p_order_kind = 'shipment' then
    select s.status into state from public.shipments s where s.id = p_order_id;
    return coalesce(state, '') not in
      ('delivered', 'cancelled', 'canceled', 'rejected', 'failed', 'refunded');
  end if;

  if p_order_kind = 'grocery' then
    select g.status into state from public.grocery_orders g where g.id = p_order_id;
    return coalesce(state, '') not in ('delivered', 'cancelled');
  end if;

  if p_order_kind = 'school' then
    select i.status into state from public.school_invoices i where i.id = p_order_id;
    return coalesce(state, '') not in ('cancelled', 'refunded');
  end if;

  return false;
end;
$$;

comment on function public.order_chat_open(text, uuid) is
  'True while the parties may add messages to this order. Read access is separate and never gated by this: a delivered order keeps its conversation.';

-- ── 3. The messages ────────────────────────────────────────────────────────

create table if not exists public.order_messages (
  id uuid primary key default gen_random_uuid(),
  order_kind text not null
    check (order_kind in ('ride', 'kitchen', 'shipment', 'grocery', 'school')),
  order_id uuid not null,
  -- Nullable so a deleted account does not erase the record of what was said.
  from_user uuid references public.users (id) on delete set null,
  to_user uuid not null references public.users (id) on delete cascade,
  sender_role text not null
    check (sender_role in ('customer', 'cook', 'courier', 'support')),
  body text not null check (length(btrim(body)) > 0),
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists order_messages_order_idx
  on public.order_messages (order_kind, order_id, created_at);
create index if not exists order_messages_inbox_idx
  on public.order_messages (to_user, created_at desc);

comment on table public.order_messages is
  'Pairwise chat between the parties on one order. A thread is the unordered pair (from_user, to_user) on (order_kind, order_id). Read for ever; writing only while order_chat_open() says the order is live.';
comment on column public.order_messages.sender_role is
  'The role the sender holds on THIS order, checked by the insert policy against order_party_role(), or support for an admin. Never taken on trust from the app.';

alter table public.order_messages enable row level security;

drop policy if exists "order messages: pair or admin read" on public.order_messages;
create policy "order messages: pair or admin read" on public.order_messages
  for select to authenticated
  using (public.is_admin() or from_user = auth.uid() or to_user = auth.uid());

drop policy if exists "order messages: pair writes while live" on public.order_messages;
create policy "order messages: pair writes while live" on public.order_messages
  for insert to authenticated
  with check (
    -- Support steps in: an admin writes as 'support', never as a party.
    (
      public.is_admin()
      and sender_role = 'support'
      and from_user = auth.uid()
      and to_user <> auth.uid()
      and public.order_party_role(order_kind, order_id, to_user) is not null
    )
    or (
      from_user = auth.uid()
      and to_user <> auth.uid()
      -- The sender's role on this order, not the role the client asked for.
      and sender_role = public.order_party_role(order_kind, order_id, auth.uid())
      -- And the person being written to really is the other party of it.
      and public.order_party_role(order_kind, order_id, to_user) is not null
      and public.order_chat_open(order_kind, order_id)
    )
  );

drop policy if exists "order messages: recipient marks read" on public.order_messages;
create policy "order messages: recipient marks read" on public.order_messages
  for update to authenticated
  using (public.is_admin() or to_user = auth.uid())
  with check (public.is_admin() or to_user = auth.uid());

grant select, insert, update on public.order_messages to authenticated;

-- ── 4. Tell the other side, and keep the record un-deletable ───────────────

create or replace function public.order_message_after_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  sender_name text;
  order_label text;
begin
  order_label := case new.order_kind
    when 'ride' then 'المشوار'
    when 'kitchen' then 'طلب الأكل'
    when 'shipment' then 'الشحنة'
    when 'grocery' then 'طلب طازة'
    when 'school' then 'طلب المدرسة'
    else 'الطلب'
  end;

  select coalesce(u.name, u.phone, 'طرف') into sender_name
    from public.users u where u.id = new.from_user;

  insert into public.notifications (user_id, title, body, payload)
  values (
    new.to_user,
    case when new.sender_role = 'support' then 'رسالة من الدعم' else 'رسالة جديدة' end,
    left(new.body, 140),
    jsonb_build_object(
      'kind', 'order_message',
      'order_kind', new.order_kind,
      'order_id', new.order_id,
      'from', new.from_user,
      'from_name', sender_name,
      'order_label', order_label,
      'sender_role', new.sender_role
    )
  );

  return new;
end;
$$;

drop trigger if exists order_message_after_insert on public.order_messages;
create trigger order_message_after_insert
  after insert on public.order_messages
  for each row execute function public.order_message_after_insert();

-- Nobody deletes a message: the conversation is part of the order's record.
revoke delete on public.order_messages from authenticated;

-- ── 5. One row per conversation for the panel ──────────────────────────────

drop view if exists public.order_chat_overview;
create view public.order_chat_overview
with (security_invoker = true) as
select
  m.order_kind,
  m.order_id,
  least(m.from_user, m.to_user) as party_a,
  greatest(m.from_user, m.to_user) as party_b,
  count(*) as message_count,
  max(m.created_at) as last_message_at,
  (array_agg(m.body order by m.created_at desc))[1] as last_body,
  count(*) filter (where m.read_at is null) as unread_total,
  public.order_chat_open(m.order_kind, m.order_id) as is_open
from public.order_messages m
group by m.order_kind, m.order_id, least(m.from_user, m.to_user), greatest(m.from_user, m.to_user);

grant select on public.order_chat_overview to authenticated;
