-- ═══════════════════════════════════════════════════════════════════════════
-- 20270183_role_required_documents_admin_write.sql — the panel can actually edit
-- ═══════════════════════════════════════════════════════════════════════════
-- `role_required_documents` was created with one policy: select for any signed-in
-- user. Nothing else. So a new «فئات المركبات» screen that adds or removes a
-- paper for a class would have sent an update and got zero rows back — the
-- control he taps, the thing that looks live and changes nothing.
--
-- This gives the admin, and only the admin, the write side. The read policy
-- stays as it is: the app reads the same rows to build the upload form, and a
-- captain still sees only what he is asked for through
-- `required_documents_for(role, class)`.
begin;

drop policy if exists "admin writes role_required_documents" on public.role_required_documents;
create policy "admin writes role_required_documents" on public.role_required_documents
  for all to public using (is_admin()) with check (is_admin());

commit;
