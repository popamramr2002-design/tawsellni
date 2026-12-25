-- ═══════════════════════════════════════════════════════════════════════════
-- 20270231_client_errors_update_admin.sql — the error log is not the public's
-- ═══════════════════════════════════════════════════════════════════════════
-- `client_errors` shipped with two open policies: anyone may insert a row, and
-- anyone may update one. The insert is deliberate — a crashing client has to be
-- able to say so, and it carries the anon key because it may crash before sign
-- in. The update is not: it lets anyone rewrite or blank the log, and the error
-- log is the one table you want intact at the moment something goes wrong.
--
-- So the update policy becomes the admin's. Nothing in the app updates this
-- table: the only writer is `log_client_error`, which inserts. An admin can
-- still mark a row handled from the panel.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The open update goes ────────────────────────────────────────────────
drop policy if exists "client errors updatable by anyone" on public.client_errors;

-- ── 2. An admin keeps the ability to mark one handled ──────────────────────
do $$
begin
  if not exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'client_errors'
       and policyname = 'admins update client errors'
  ) then
    create policy "admins update client errors" on public.client_errors
      for update to public
      using (public.is_admin())
      with check (public.is_admin());
  end if;
end $$;

-- ── 3. The insert stays exactly as it was, said out loud ───────────────────
comment on policy "client errors writable by anyone" on public.client_errors is
  'Anyone may report a crash, including before sign in (anon). Left open on purpose; 20270231 only closed the update.';
