-- ═══════════════════════════════════════════════════════════════════════════
-- 20270233_role_documents_restore_matrix.sql — the per-class matrix comes back
-- ═══════════════════════════════════════════════════════════════════════════
-- `role_required_documents` is a matrix over (role, vehicle_class, doc_kind,
-- side): a captain on a truck owes different papers from one on a scooter. The
-- table has always carried the right key for that, `role_required_documents_key`
-- on (role, coalesce(vehicle_class,''), doc_kind, side).
--
-- `20270217` added a second key, UNIQUE (role, doc_kind, side) — without the
-- class — because a later upsert needed a conflict target. To build it, it
-- deleted every row that shared those three columns. On a scratch database that
-- removed nothing, because nothing seeds the class rows there before it. On
-- production it removed 60 real requirements: a truck captain stopped owing
-- `commercial_license`, `license_grade` and `police_record`, and every class
-- collapsed to one row per document.
--
-- So: the wrong key goes, the matrix is re-seeded from the files that built it
-- (`20270182`, `20270187`, `20270188`), and the property is asserted rather than
-- assumed. `20270217` is left as it ran — the record matches production — and
-- this file is what makes a fresh replay converge on the same matrix.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The key that cannot coexist with a matrix ───────────────────────────
alter table public.role_required_documents
  drop constraint if exists role_required_documents_role_doc_kind_side_key;

-- ── 2. The four light classes, every core paper (20270182) ────────────────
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

-- ── 3. The three papers the heavy classes owe on top (20270187) ───────────
insert into public.role_required_documents
  (role, vehicle_class, doc_kind, side, required, enforced_from, sort_order)
select 'captain', c.key, d.kind, 'single'::public.doc_side, true, null, d.ord
from (values ('truck'), ('half_ton'), ('quarter_ton'), ('dyna'), ('trailer'), ('bus')) as c(key)
cross join (values
  ('commercial_license'::public.doc_kind, 20),
  ('license_grade'::public.doc_kind, 21),
  ('police_record'::public.doc_kind, 22)
) as d(kind, ord)
on conflict do nothing;

-- ── 4. The six heavy classes take the core eight as well ──────────────────
-- `20270188` did this by copying the captain's class-less rows, and that copy
-- cannot be reproduced here: on production those class-less rows are exactly
-- what `20270217` deleted, so the copy would find nothing to copy from. The
-- eight papers are written out instead — the same eight `20270182` gives the
-- four light classes, which is the requirement, not a memory of it. A heavy
-- class therefore owes eleven: these eight plus the three from §3.
insert into public.role_required_documents (role, vehicle_class, doc_kind, side, required, sort_order)
select 'captain'::public.user_role, c.class, d.doc_kind::public.doc_kind, d.side::public.doc_side, true, d.sort_order
from (values ('truck'), ('half_ton'), ('quarter_ton'), ('dyna'), ('trailer'), ('bus')) as c(class)
cross join (values
  ('vehicle_license', 'front', 1), ('vehicle_license', 'back', 2),
  ('driving_license', 'front', 3), ('driving_license', 'back', 4),
  ('national_id', 'front', 5),     ('national_id', 'back', 6),
  ('selfie', 'single', 7),         ('vehicle_photo', 'single', 8)
) as d(doc_kind, side, sort_order)
where not exists (
  select 1 from public.role_required_documents x
   where x.role = 'captain'::public.user_role and x.vehicle_class = c.class
     and x.doc_kind = d.doc_kind::public.doc_kind and x.side = d.side::public.doc_side
);

-- ── 5. The property, asserted: every class owes the core papers ───────────
do $$
declare
  v_short text;
  v_dupes integer;
begin
  select string_agg(c.class || ' (' || n.cnt || ')', ', ')
    into v_short
  from (values ('private'), ('scooter'), ('tricycle'), ('van'),
               ('truck'), ('half_ton'), ('quarter_ton'), ('dyna'), ('trailer'), ('bus')) as c(class)
  cross join lateral (
    select count(*) as cnt from public.role_required_documents d
     where d.role = 'captain'::public.user_role and d.vehicle_class = c.class
  ) n
  where n.cnt < 8;

  if v_short is not null then
    raise exception 'the captain document matrix is short for: %', v_short;
  end if;

  select count(*) into v_dupes
  from (
    select role, coalesce(vehicle_class, ''), doc_kind, side
      from public.role_required_documents
     group by 1, 2, 3, 4
    having count(*) > 1
  ) x;
  if v_dupes > 0 then
    raise exception 'the document matrix has % duplicated (role, class, document, side) rows', v_dupes;
  end if;
end $$;

comment on constraint role_required_documents_key on public.role_required_documents is
  'The matrix key: one requirement per role, per vehicle class, per document side (20270233). A key without vehicle_class collapses a truck captain into a scooter one, which is what 20270217 did to production and 20270233 undid.';
