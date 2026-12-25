-- ═══════════════════════════════════════════════════════════════════════════
-- 20270305_required_document_has_a_role.sql — a requirement names a role
-- ═══════════════════════════════════════════════════════════════════════════
-- «الشهادة الصحية — مطلوب لدور .» — the hole in that sentence is a row in
-- `role_required_documents` with no role. The app can only render what the row
-- says, so the row is the defect: a requirement that belongs to nobody is a
-- paper that is asked for nowhere and filtered into every role's matrix.
--
-- The panel's own form always sends a role (it is rendered per role), so a row
-- like this came from SQL or from an insert that bypassed the form. The check
-- below is the part that holds whatever writes next.
--
-- Existing bad rows are **not deleted and not guessed at**: `not valid` means
-- the constraint governs every new row while the old ones are left for a person
-- to repair, because only the operator knows which role the paper was meant for.
-- The select at the end lists them, so the repair is a list and not a hunt.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The rule ────────────────────────────────────────────────────────────
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'role_required_documents_role_not_blank'
  ) then
    alter table public.role_required_documents
      add constraint role_required_documents_role_not_blank
      check (length(btrim(coalesce(role, ''))) > 0) not valid;
  end if;
end $$;

comment on constraint role_required_documents_role_not_blank
  on public.role_required_documents is
  'A requirement names the role that owes it. A blank role renders as «مطلوب لدور .» and files the paper under every role at once.';

-- ── 2. The rows to repair, as a list ───────────────────────────────────────
-- Read-only on purpose: it names what a person has to decide. Run it after
-- applying and fix each row by setting the role it was meant for, or delete it
-- if the paper is not required at all.
select id, doc_kind, side, required, vehicle_class, kitchen_type, created_at
from public.role_required_documents
where role is null or btrim(role) = ''
order by doc_kind, side;
