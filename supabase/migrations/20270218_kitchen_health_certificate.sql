-- ═══════════════════════════════════════════════════════════════════════════
-- 20270206_kitchen_health_certificate.sql — the certificate, in its own
-- transaction, because PostgreSQL will not use an enum value it just added
-- ═══════════════════════════════════════════════════════════════════════════
-- `alter type ... add value` cannot be used in the same transaction that stores
-- the value, so this is a separate file for the same reason 20270109 and
-- 20270110 are two files. Apply it on its own, then the seed below runs.
--
-- The certificate is `required = false` on purpose: it is asked for and it has a
-- deadline (20270205 records `health_certificate_due_at`), but a home cook who
-- does not have one yet is not refused at the door. Whether an overdue
-- certificate stops her taking orders is the owner's decision, not this file's.
-- ═══════════════════════════════════════════════════════════════════════════

alter type public.doc_kind add value if not exists 'health_certificate';

insert into public.role_required_documents (role, doc_kind, side, required, sort_order)
values ('cook', 'health_certificate', 'single', false, 3)
on conflict (role, doc_kind, side) do update
  set required = excluded.required,
      sort_order = excluded.sort_order;
