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
