-- ── A restaurant kitchen owes different papers from a home kitchen ──────────
-- `20270264` gave a kitchen a type. This gives the requirement rows the same
-- dimension, so the operator can say «this paper is for a restaurant» and the
-- app follows without a code change — the shape `vehicle_class` already has for
-- captains: a nullable dimension on the row, collapsed by (paper, side) when the
-- screen reads it.
--
-- Null means «every kitchen», which is what every existing row means, so nothing
-- that exists today changes behaviour.

alter table public.role_required_documents
  add column if not exists kitchen_type text;

alter table public.role_required_documents
  drop constraint if exists role_required_documents_kitchen_type_check;

alter table public.role_required_documents
  add constraint role_required_documents_kitchen_type_check
  check (kitchen_type is null or kitchen_type in ('home', 'restaurant'));

-- The key has to include the new dimension, or a restaurant-only row collides
-- with the role-wide row for the same paper and is silently skipped — the same
-- reason `20270182` had to widen the key for `vehicle_class`.
drop index if exists public.role_required_documents_key;

create unique index if not exists role_required_documents_key
  on public.role_required_documents (
    role,
    coalesce(vehicle_class, ''),
    coalesce(kitchen_type, ''),
    doc_kind,
    side
  );

comment on column public.role_required_documents.kitchen_type is
  'home or restaurant. Null means the paper is owed by every kitchen. Set from the panel; the app collapses rows by (paper, side).';
