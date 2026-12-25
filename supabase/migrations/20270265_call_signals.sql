-- ═══════════════════════════════════════════════════════════════════════════
-- call_signals — the three messages a WebRTC call needs, SQL for the database agent
-- ═══════════════════════════════════════════════════════════════════════════
-- Number it yourself and name it in supabase/replay_order.txt in the same
-- commit (docs/REPO_TRAPS.md, trap 1).
--
-- WHY A TABLE AND NOT A BROADCAST CHANNEL
-- The rest of this app reaches Supabase through `postgres_changes`, which is
-- subject to row-level security. A public broadcast channel would be a second
-- permission system on the one path where getting it wrong means a stranger can
-- inject an SDP answer into somebody else's call. This table reuses the rule
-- that already exists: only the two parties of a call may read or write its
-- signals.
--
-- WHAT IT HOLDS
-- Opaque text: an SDP offer, an SDP answer, or one ICE candidate. Nothing is
-- parsed here and nothing is kept after the call: these rows exist for seconds.
-- They carry no audio and no media of any kind.
--
-- Idempotent.
-- ═══════════════════════════════════════════════════════════════════════════

create table if not exists public.call_signals (
  id uuid primary key default gen_random_uuid(),
  call_id uuid not null references public.call_records (id) on delete cascade,
  from_user uuid references public.users (id) on delete set null,
  kind text not null check (kind in ('offer', 'answer', 'candidate')),
  payload text not null,
  created_at timestamptz not null default now()
);

create index if not exists call_signals_call_idx
  on public.call_signals (call_id, created_at);

alter table public.call_signals enable row level security;

drop policy if exists "call signals: parties read" on public.call_signals;
create policy "call signals: parties read" on public.call_signals
  for select to authenticated
  using (
    exists (
      select 1 from public.call_records c
       where c.id = call_signals.call_id
         and (c.caller_id = auth.uid() or c.callee_id = auth.uid())
    )
  );

drop policy if exists "call signals: parties write" on public.call_signals;
create policy "call signals: parties write" on public.call_signals
  for insert to authenticated
  with check (
    from_user = auth.uid()
    and exists (
      select 1 from public.call_records c
       where c.id = call_signals.call_id
         and (c.caller_id = auth.uid() or c.callee_id = auth.uid())
         and c.status in ('ringing', 'answered')
    )
  );

grant select, insert on public.call_signals to authenticated;
-- Nobody updates or deletes a signal: it is a message that was sent, and the
-- call it belongs to removes it when the call is deleted.

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = 'call_signals'
     )
  then
    alter publication supabase_realtime add table public.call_signals;
  end if;
end $$;
