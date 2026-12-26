-- ═══════════════════════════════════════════════════════════════════════════
-- 20270324_captain_papers_follow_the_class.sql — a truck's papers stay on the
-- truck
-- ═══════════════════════════════════════════════════════════════════════════
-- His words, reading «مستنداتي» as a captain: «اصلح الفروق بين الاوراق المطلوبة
-- لكل دور». The screen asked him for «درجة الرخصة» and told him «السجل التجاري»
-- is «مشترك بين تاجر وكابتن» — two papers only a heavy vehicle class owes
-- (`20270233` §3).
--
-- Two faults met on that screen. The app read this table without looking at
-- `vehicle_class`, which is fixed in the same change (`rowsForVehicleClass`).
-- And the table itself carried class-less rows for the two papers, and a
-- class-less row is a requirement on **every** captain: `role_docs_complete`
-- reads `vehicle_class is null` as «all classes», so a private car owed a
-- commercial register in the gate too, not only on the screen.
--
-- So the data is made to say what the policy already says: the three heavy
-- papers belong to the heavy classes. Nothing a heavy class needs is removed —
-- each heavy class keeps its own row, inserted here if the table had lost it.
--
-- Verification: parsed with scripts/check_sql_parses.py. No database is touched
-- by this file's author.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. every heavy class owes the three, whatever the table says now ───────
insert into public.role_required_documents (role, vehicle_class, doc_kind, side, required, sort_order)
select 'captain'::public.user_role, c.class, d.kind, 'single'::public.doc_side, true, d.ord
from (values ('truck'), ('half_ton'), ('quarter_ton'), ('dyna'), ('trailer'), ('bus')) as c(class)
cross join (values
  ('commercial_license'::public.doc_kind, 20),
  ('license_grade'::public.doc_kind, 21),
  ('police_record'::public.doc_kind, 22)
) as d(kind, ord)
where not exists (
  select 1 from public.role_required_documents r
   where r.role = 'captain'::public.user_role
     and r.vehicle_class = c.class
     and r.doc_kind = d.kind
     and r.side = 'single'::public.doc_side
);

-- ── 2. and no class-less row for them is left ─────────────────────────────
-- A class-less row here is the defect: it is what a private car was asked for.
-- The panel can still add one back deliberately, and the app will honour it.
delete from public.role_required_documents
 where role = 'captain'::public.user_role
   and vehicle_class is null
   and doc_kind in ('commercial_license'::public.doc_kind,
                    'license_grade'::public.doc_kind,
                    'police_record'::public.doc_kind);

-- ── 3. the property, asserted ─────────────────────────────────────────────
do $$
declare
  v_light text;
  v_heavy text;
  v_loose integer;
begin
  -- A light class owes its core eight and none of the three.
  select string_agg(c.class || ' (' || n.cnt || ')', ', ')
    into v_light
    from (values ('private'), ('scooter'), ('tricycle'), ('van')) as c(class)
    cross join lateral (
      select count(*) as cnt
        from public.role_required_documents d
       where d.role = 'captain'::public.user_role
         and d.vehicle_class = c.class
         and d.doc_kind in ('commercial_license'::public.doc_kind,
                            'license_grade'::public.doc_kind,
                            'police_record'::public.doc_kind)
    ) n
   where n.cnt <> 0;

  if v_light is not null then
    raise exception 'a light class still owes a heavy paper: %', v_light;
  end if;

  -- A heavy class owes its core eight plus the three.
  select string_agg(c.class || ' (' || n.cnt || ')', ', ')
    into v_heavy
    from (values ('truck'), ('half_ton'), ('quarter_ton'), ('dyna'), ('trailer'), ('bus')) as c(class)
    cross join lateral (
      select count(*) as cnt
        from public.role_required_documents d
       where d.role = 'captain'::public.user_role
         and d.vehicle_class = c.class
         and d.doc_kind in ('commercial_license'::public.doc_kind,
                            'license_grade'::public.doc_kind,
                            'police_record'::public.doc_kind)
    ) n
   where n.cnt <> 3;

  if v_heavy is not null then
    raise exception 'a heavy class is missing one of its three papers: %', v_heavy;
  end if;

  -- And nothing class-less is left for them.
  select count(*) into v_loose
    from public.role_required_documents
   where role = 'captain'::public.user_role
     and vehicle_class is null
     and doc_kind in ('commercial_license'::public.doc_kind,
                      'license_grade'::public.doc_kind,
                      'police_record'::public.doc_kind);
  if v_loose > 0 then
    raise exception 'the captain still has % class-less heavy paper row(s)', v_loose;
  end if;
end $$;

comment on column public.role_required_documents.vehicle_class is
  'vehicle_types.key this row applies to. Null means «every class of this role». The captain''s commercial register, licence grade and police record are heavy-class papers (20270324); a class-less row for one of them asks every captain for it, which is what a private car was being asked for.';
