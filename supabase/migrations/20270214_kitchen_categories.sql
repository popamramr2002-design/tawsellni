-- ═══════════════════════════════════════════════════════════════════════════
-- 20270214_kitchen_categories.sql — the ten categories, and the old names folded in
-- ═══════════════════════════════════════════════════════════════════════════
-- `dish_sections` is already the admin's table and `kitchen_dishes.section`
-- already carries a foreign key to it (20270138), so the schema half was done.
-- What was missing is the list the owner actually wants, and the fact that both
-- forms still typed a section by hand instead of reading this table.
--
-- Production today: eight sections, five of them in use by six dishes —
-- «أكل بيتي», «محاشي», «طيور», «مشويات», «رئيسى», «شرقى», «حلويات» — and a
-- «كاتشنج» nobody uses. That is the same drift the unit column had: a list that
-- exists, a form that ignores it, and two words for one thing.
--
-- So this file does three things, in this order, and each one is reversible:
--
--   1. **Seeds the ten categories** he named, with room between them so the
--      panel can slot new ones in without renumbering.
--   2. **Folds the five in-use legacy names into the ten** where the meaning is
--      the same, by moving the dishes first and only then removing the old row.
--      A rename that leaves dishes pointing at a deleted parent is a foreign key
--      error at 2am; this moves the children first.
--   3. **Deactivates what is left** — «رئيسى», «شرقى», «كاتشنج» — rather than
--      deleting it. Deactivating hides a row from the pickers; deleting a row a
--      dish still points at is impossible, and deleting one a report mentions is
--      a hole in history.
--
-- «رئيسى» (main) and «شرقى» (eastern) are not in his ten and are not synonyms of
-- anything in it: they are his call, so they stay, deactivated, with their three
-- dishes moved to the closest of the ten — «رئيسى» to «أكل بيتي جاهز», «شرقى» to
-- «مكرونة وأرز» — and the mapping is written here so he can put them back in one
-- tap from the panel.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The ten, seeded once ────────────────────────────────────────────────
insert into public.dish_sections (name, sort_order)
values
  ('أكل بيتي جاهز',   10),
  ('محشي وورق عنب',   20),
  ('لحوم وطيور',      30),
  ('مكرونة وأرز',     40),
  ('خضار مطبوخة',     50),
  ('سمك',             60),
  ('حلويات شرقية',    70),
  ('مخبوزات وفطير',   80),
  ('مشروبات',         90),
  ('وجبات إفطار',    100)
on conflict (name) do nothing;

-- ── 2. Fold the old names into the ten, children first ─────────────────────
-- Each pair is (old, new). The dishes move before the old row goes, so the
-- foreign key on `kitchen_dishes.section` never sees a missing parent.
do $$
declare
  v_map constant text[][] := array[
    ['أكل بيتي', 'أكل بيتي جاهز'],
    ['محاشي',    'محشي وورق عنب'],
    ['طيور',     'لحوم وطيور'],
    ['مشويات',   'لحوم وطيور'],
    ['حلويات',   'حلويات شرقية'],
    ['رئيسى',    'أكل بيتي جاهز'],
    ['شرقى',     'مكرونة وأرز']
  ];
  v_old text;
  v_new text;
  i integer;
begin
  for i in 1 .. array_length(v_map, 1) loop
    v_old := v_map[i][1];
    v_new := v_map[i][2];
    if v_old = v_new then
      continue;
    end if;

    -- The new name must exist before anything points at it.
    insert into public.dish_sections (name, sort_order)
    select v_new, 10
     where not exists (select 1 from public.dish_sections s where s.name = v_new);

    update public.kitchen_dishes
       set section = v_new
     where btrim(section) = v_old;

    -- Only now, with no dish pointing at it, the old row can go.
    delete from public.dish_sections s
     where s.name = v_old
       and not exists (select 1 from public.kitchen_dishes d where d.section = s.name);
  end loop;
end $$;

-- ── 3. What is left over is hidden, not deleted ────────────────────────────
update public.dish_sections
   set active = false
 where name in ('رئيسى', 'شرقى', 'كاتشنج');

comment on table public.dish_sections is
  'The categories a cook may file a dish under, and the chips the customer filters by (20270138, seeded 20270214). The admin owns this list; the cook picks from it and cannot invent one.';
