-- ═══════════════════════════════════════════════════════════════════════════
-- 20270182_vehicle_class_document_requirements.sql — the papers depend on what
-- he rides
-- ═══════════════════════════════════════════════════════════════════════════
-- «وعند تسجيل مركبة تتاكد من الاوراق المطلوبة لها» — a motorcycle and a bus do
-- not carry the same papers, and today every captain is asked for the same set.
--
-- The requirement table already exists: `role_required_documents(role, doc_kind,
-- side, required, sort_order)`. The gap is that it is keyed by role only. This
-- adds the class dimension instead of a second table, so there stays one place
-- that answers «what does this person have to upload».
--
-- The rule for reading it, in one sentence: **if a class has its own rows, they
-- replace the role's rows for that class; if it does not, the role's rows still
-- apply.** Nothing is deleted, so no class that works today stops working
-- tonight, and a class can be given its own papers by adding rows.
--
-- A document also records the class it was uploaded under. Changing class
-- therefore inherits nothing: the new class's set is unmet until he uploads
-- again, and the panel can say «مرفوع لفئة تانية» instead of pretending it
-- satisfies the new one. A motorcycle licence must never approve a bus.
-- ═══════════════════════════════════════════════════════════════════════════

alter table public.role_required_documents
  add column if not exists vehicle_class text;

comment on column public.role_required_documents.vehicle_class is
  'vehicle_types.key this row applies to. Null means «every class of this role». When a class has rows of its own, they replace the role-wide rows for that class.';

alter table public.documents
  add column if not exists vehicle_class text;

comment on column public.documents.vehicle_class is
  'vehicle_types.key the captain was riding when he uploaded this. Changing class does not carry the file over: the new class has its own requirements.';

-- One row per (role, class, document, side). The old role-wide rows have a null
-- class, which a unique index treats as distinct, so they are left alone.
create unique index if not exists role_required_documents_unique
  on public.role_required_documents (role, vehicle_class, doc_kind, side)
  where vehicle_class is not null;

-- Existing uploads predate the column. Fill them from the captain's current
-- vehicle so an approved document is not orphaned by the new rule.
update public.documents d
   set vehicle_class = v.type
  from public.vehicles v
 where d.vehicle_class is null
   and v.captain_id = d.user_id
   and v.is_active is true;

-- ── the key has to include the class, or a class row collides with the ──────
-- role-wide row for the same document and is silently skipped. The primary key
-- was (role, doc_kind, side), which cannot hold both «every class» and «this
-- class» for the same paper. It becomes a surrogate id, and uniqueness moves to
-- a full-key index that treats a null class as its own value.
alter table public.role_required_documents
  drop constraint if exists role_required_documents_pkey;

alter table public.role_required_documents
  add column if not exists id uuid not null default gen_random_uuid();

alter table public.role_required_documents
  drop constraint if exists role_required_documents_id_pkey;
alter table public.role_required_documents
  add constraint role_required_documents_id_pkey primary key (id);

drop index if exists public.role_required_documents_unique;
create unique index if not exists role_required_documents_key
  on public.role_required_documents (role, coalesce(vehicle_class, ''), doc_kind, side);

-- ── the seed: the four classes he named, the same papers in each ────────────
insert into public.role_required_documents (role, vehicle_class, doc_kind, side, required, sort_order)
select 'captain'::public.user_role, c.class, d.doc_kind::public.doc_kind, d.side::public.doc_side, true, d.sort_order
from (values ('private'), ('scooter'), ('tricycle'), ('van')) as c(class)
cross join (values
  ('vehicle_license', 'front', 1),
  ('vehicle_license', 'back', 2),
  ('driving_license', 'front', 3),
  ('driving_license', 'back', 4),
  ('national_id', 'front', 5),
  ('national_id', 'back', 6),
  ('selfie', 'single', 7),
  ('vehicle_photo', 'single', 8)
) as d(doc_kind, side, sort_order)
on conflict do nothing;

-- ── what a captain must upload, for the class he actually rides ─────────────
create or replace function public.required_documents_for(
  p_role text,
  p_vehicle_class text
) returns table (doc_kind text, side text, required boolean, sort_order int)
language sql
stable
security definer
set search_path = public
as $$
  with own as (
    select 1 from public.role_required_documents
     where role = p_role::public.user_role
       and vehicle_class = p_vehicle_class
  )
  select r.doc_kind::text, r.side::text, r.required, r.sort_order
    from public.role_required_documents r
   where r.role = p_role::public.user_role
     and (
       (exists (select 1 from own) and r.vehicle_class = p_vehicle_class)
       or (not exists (select 1 from own) and r.vehicle_class is null)
     )
   order by r.sort_order, r.doc_kind, r.side;
$$;

comment on function public.required_documents_for(text, text) is
  'The documents a person must upload, for the class they ride. A class with its own rows replaces the role-wide rows; a class without them inherits the role-wide rows.';

grant execute on function public.required_documents_for(text, text) to authenticated;
