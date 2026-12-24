-- ═══════════════════════════════════════════════════════════════════════════
-- 20270177_support_threads_and_person_notes.sql
-- ═══════════════════════════════════════════════════════════════════════════
-- Two things he asked for on 25 Dec, and both are about the PERSON:
--
-- 1. Admin notes that live on the account, not on one order. `admin_notes`
--    already exists and the panel already writes to it from the user screen,
--    but a note written while looking at an order had no way to say which
--    order it came from, and no note said which admin wrote it. This file adds
--    the optional order context and the author default, so the same note shows
--    on the person and on the order it came from. Ratings are untouched:
--    `ratings` stays the customer↔captain record after the service.
--
-- 2. ONE support conversation per person, for every role — customer, captain,
--    delivery agent, cook. Not one per order: two chats about the same subject
--    (one on the order, one on the person) is how a thread gets lost and the
--    person gets asked the same question twice. A message may point at the
--    order it is about, and the panel shows that reference inside the single
--    thread.
--
-- Everything here is idempotent: re-running the file is a no-op.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. Notes on a person, with the order they came from ────────────────────

alter table public.admin_notes
  add column if not exists order_kind text,
  add column if not exists order_id uuid,
  add column if not exists tag text;

comment on column public.admin_notes.order_kind is
  'ride | shipment | grocery | school — the order this note was written from, when it was written from one. Null for a note written on the person alone.';
comment on column public.admin_notes.tag is
  'Optional short label the admin picks: cancellations, dispute, warning, praise. Free text, never validated, so an old row never blocks a save.';

-- The author used to be written as NULL, which is why the panel shows no name
-- beside a note. Default it to the signed-in admin; explicit values still win.
alter table public.admin_notes alter column created_by set default auth.uid();

create index if not exists admin_notes_order_idx
  on public.admin_notes (order_kind, order_id)
  where order_id is not null;

-- ── 2. One support conversation per person ─────────────────────────────────

create table if not exists public.support_threads (
  id uuid primary key default gen_random_uuid(),
  -- One conversation per account. The person may be a customer, a captain, a
  -- delivery agent or a cook; the thread does not care which.
  user_id uuid not null unique references public.users (id) on delete cascade,
  status text not null default 'open' check (status in ('open', 'closed')),
  last_message_at timestamptz,
  last_message_role text check (last_message_role in ('user', 'admin')),
  created_at timestamptz not null default now()
);

create index if not exists support_threads_last_idx
  on public.support_threads (last_message_at desc nulls last);

create table if not exists public.support_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.support_threads (id) on delete cascade,
  -- Nullable on purpose: deleting a user must not delete the record of what
  -- was said to support. sender_role still says which side spoke.
  sender_id uuid references public.users (id) on delete set null,
  sender_role text not null check (sender_role in ('user', 'admin')),
  body text not null check (length(btrim(body)) > 0),
  -- The order this message is about, when it is about one. A reference inside
  -- the single thread, never a second thread.
  order_kind text,
  order_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists support_messages_thread_idx
  on public.support_messages (thread_id, created_at);
create index if not exists support_messages_unread_idx
  on public.support_messages (thread_id)
  where read_at is null;

comment on column public.support_messages.order_id is
  'Optional: the ride/shipment/order this message refers to. The conversation itself is per person, not per order.';

-- ── 3. RLS: the person reads their own thread, admins read everything ──────

alter table public.support_threads enable row level security;
alter table public.support_messages enable row level security;

drop policy if exists "support threads: owner or admin read" on public.support_threads;
create policy "support threads: owner or admin read" on public.support_threads
  for select to authenticated
  using (public.is_admin() or user_id = auth.uid());

drop policy if exists "support threads: owner or admin opens" on public.support_threads;
create policy "support threads: owner or admin opens" on public.support_threads
  for insert to authenticated
  with check (public.is_admin() or user_id = auth.uid());

drop policy if exists "support threads: admin updates" on public.support_threads;
create policy "support threads: admin updates" on public.support_threads
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "support messages: owner or admin read" on public.support_messages;
create policy "support messages: owner or admin read" on public.support_messages
  for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.support_threads t
       where t.id = support_messages.thread_id and t.user_id = auth.uid()
    )
  );

drop policy if exists "support messages: owner or admin write" on public.support_messages;
create policy "support messages: owner or admin write" on public.support_messages
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and (
      public.is_admin()
      or (
        -- A person writes only as 'user', and only on their own thread while
        -- it is open. Nobody writes as the other side, and nobody writes as
        -- 'admin' without being one.
        support_messages.sender_role = 'user'
        and exists (
          select 1 from public.support_threads t
           where t.id = support_messages.thread_id
             and t.user_id = auth.uid()
             and t.status = 'open'
        )
      )
    )
  );

-- Read receipts: the other side marks a message read. A person may only mark
-- messages that are not their own; an admin marks anything.
drop policy if exists "support messages: reader marks read" on public.support_messages;
create policy "support messages: reader marks read" on public.support_messages
  for update to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.support_threads t
       where t.id = support_messages.thread_id
         and t.user_id = auth.uid()
         and support_messages.sender_role = 'admin'
    )
  )
  with check (
    public.is_admin()
    or exists (
      select 1 from public.support_threads t
       where t.id = support_messages.thread_id and t.user_id = auth.uid()
    )
  );

grant select, insert, update on public.support_threads to authenticated;
grant select, insert, update on public.support_messages to authenticated;
-- The panel reads with the signed-in admin's own token; anon is never granted.

-- ── 4. Keep the thread honest, and tell the person ─────────────────────────

create or replace function public.support_message_after_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  t public.support_threads;
begin
  select * into t from public.support_threads where id = new.thread_id;
  if t.id is null then
    return new;
  end if;

  update public.support_threads
     set last_message_at = new.created_at,
         last_message_role = new.sender_role
   where id = new.thread_id;

  -- An admin reply lands in the person's in-app notifications, so they see it
  -- without sitting on the thread. Support does not push; it queues.
  if new.sender_role = 'admin' then
    insert into public.notifications (user_id, title, body, payload)
    values (
      t.user_id,
      'رد من دعم عمهم',
      left(new.body, 140),
      jsonb_build_object(
        'kind', 'support_reply',
        'thread_id', new.thread_id,
        'order_kind', new.order_kind,
        'order_id', new.order_id
      )
    );
  end if;

  return new;
end;
$$;

drop trigger if exists support_message_after_insert on public.support_messages;
create trigger support_message_after_insert
  after insert on public.support_messages
  for each row execute function public.support_message_after_insert();

-- ── 5. The queue: one row per conversation, with both unread counts ────────
-- An unanswered conversation is the thing that goes stale, so the panel's
-- first screen is this list ordered by what is waiting, not a search box.

drop view if exists public.support_thread_overview;
create view public.support_thread_overview
with (security_invoker = true) as
select
  t.id,
  t.user_id,
  u.name as user_name,
  u.phone as user_phone,
  u.role as user_role,
  u.status as user_status,
  t.status,
  t.created_at,
  t.last_message_at,
  t.last_message_role,
  coalesce(m.unread_for_admin, 0) as unread_for_admin,
  coalesce(m.unread_for_user, 0) as unread_for_user,
  m.last_body,
  m.last_order_kind,
  m.last_order_id
from public.support_threads t
left join public.users u on u.id = t.user_id
left join lateral (
  select
    count(*) filter (where sm.read_at is null and sm.sender_role = 'user') as unread_for_admin,
    count(*) filter (where sm.read_at is null and sm.sender_role = 'admin') as unread_for_user,
    (select sm2.body from public.support_messages sm2
      where sm2.thread_id = t.id order by sm2.created_at desc limit 1) as last_body,
    (select sm2.order_kind from public.support_messages sm2
      where sm2.thread_id = t.id order by sm2.created_at desc limit 1) as last_order_kind,
    (select sm2.order_id from public.support_messages sm2
      where sm2.thread_id = t.id order by sm2.created_at desc limit 1) as last_order_id
  from public.support_messages sm
  where sm.thread_id = t.id
) m on true;

grant select on public.support_thread_overview to authenticated;
