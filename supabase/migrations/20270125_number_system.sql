-- 20270112 — the numeral system the whole app prints in.
--
-- One value, one reader. The app reads this row at startup (`Numbers` in
-- lib/core/format/numbers.dart) and every number it prints — money, distance,
-- percentages, counters, dates — comes out of that one formatter.
--
-- 'latin' is the owner's decision for the default: 12345.
-- 'arabic' switches the whole app to ١٢٣٤٥.
--
-- Seeded only when the row does not exist, like every other admin-owned row:
-- if an operator has already chosen, that choice is the answer and this
-- migration does not touch it.

insert into public.app_settings (key, value, value_type, category, label_ar, is_public)
values
  ('number_system', '"latin"'::jsonb, 'string', 'appearance', 'نظام الأرقام', true)
on conflict (key) do nothing;
