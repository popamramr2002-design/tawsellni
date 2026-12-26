-- ═══════════════════════════════════════════════════════════════════════════
-- 20270382_request_status_history_policy.sql — one read policy, and only the
-- trigger may write
-- ═══════════════════════════════════════════════════════════════════════════
--
-- STATUS: intended, unverified against production.
--
-- The record says a rebuild once carried a `request_status_history` policy that
-- compared a column to itself, which grants every authenticated user every row.
-- The repo on `main` today does not carry that version: `20270101` and
-- `APPLY_ALL.sql` both spell the predicate out correctly, and production is
-- reported correct too. So this file fixes nothing that is known broken.
--
-- It exists for three reasons, in order of importance:
--
--   1. It states the predicate once, idempotently, so a rebuild cannot drift
--      back to a self-comparison without this file failing loudly.
--   2. It drops any *other* policy on the table. A second permissive policy is
--      the only way the wrong answer can survive a rebuild unnoticed, and RLS
--      policies are permissive by default: two policies means the union.
--   3. It closes the write path to clients. The table is written by
--      `log_request_status_change()`, a SECURITY DEFINER trigger; nothing in
--      the app or the panel inserts into it (checked: no client reference in
--      `lib/` or `admin/`). Leaving INSERT/UPDATE/DELETE granted to
--      `authenticated` was a door with nothing behind it — until the next
--      feature walks through a grant nobody needed.
--
-- Re-running is a no-op.
-- ═══════════════════════════════════════════════════════════════════════════

alter table public.request_status_history enable row level security;

-- Exactly one policy on this table, and it is this one.
do $$
declare
  r record;
begin
  for r in
    select polname
      from pg_policy
     where polrelid = 'public.request_status_history'::regclass
       and polname <> 'request_status_history_read'
  loop
    execute format('drop policy %I on public.request_status_history', r.polname);
  end loop;
end $$;

drop policy if exists request_status_history_read on public.request_status_history;
create policy request_status_history_read on public.request_status_history
  for select using (
    exists (
      select 1 from public.requests r
       where r.id = request_status_history.request_id
         and r.rider_id = auth.uid()
    )
    or exists (
      select 1 from public.trips t
       where t.request_id = request_status_history.request_id
         and t.captain_id = auth.uid()
    )
    or is_admin()
  );

-- Reads for signed-in users (RLS decides the rows); no writes for anyone but
-- the trigger, which runs as its owner.
revoke insert, update, delete, truncate on public.request_status_history from anon, authenticated;
revoke all on public.request_status_history from anon;
grant select on public.request_status_history to authenticated;

comment on table public.request_status_history is
  'Status transitions per request. Written only by log_request_status_change(); '
  'clients may read rows they own (rider, captain on the trip, or admin). '
  'See 20270382_request_status_history_policy.sql.';
