-- Phase 12 — Part A: closes the seven gaps `verify_all.sql` found.
--
-- 1. `governorates` / `neighborhoods` (created in 0025) shipped without any seed,
--    so the location picker and the city matching had nothing to read. Nine
--    governorates and six neighbourhoods are inserted here; both inserts are
--    idempotent (guarded by `not exists`, so a re-run never duplicates).
-- 2. Five tables the app streams were never added to the `supabase_realtime`
--    publication — only `shipments`, `shipment_checkpoints` (0033) and
--    `grocery_orders` (0035) were. `requests`, `trips`, `messages`,
--    `notifications` and `emergency_alerts` are added, guarded by
--    `pg_publication_tables` so the migration can run twice.
--
-- Additive and idempotent: no column, policy or row is dropped or rewritten.

-- ---------- 1. governorates ----------
insert into public.governorates (code, name_ar, name_en, lat, lng, sort_order)
select v.code, v.name_ar, v.name_en, v.lat, v.lng, v.sort_order
  from (values
    ('CAI', 'القاهرة',   'Cairo',       30.0444, 31.2357, 1),
    ('GIZ', 'الجيزة',    'Giza',        30.0131, 31.2089, 2),
    ('ALX', 'الإسكندرية','Alexandria',  31.2001, 29.9187, 3),
    ('QLY', 'القليوبية', 'Qalyubia',    30.4596, 31.1848, 4),
    ('SHR', 'الشرقية',   'Sharqia',     30.5877, 31.5020, 5),
    ('DKH', 'الدقهلية',  'Dakahlia',    31.0409, 31.3785, 6),
    ('AST', 'أسيوط',     'Asyut',       27.1783, 31.1859, 7),
    ('ASN', 'أسوان',     'Aswan',       24.0889, 32.8998, 8),
    ('LXR', 'الأقصر',    'Luxor',       25.6872, 32.6396, 9)
  ) as v(code, name_ar, name_en, lat, lng, sort_order)
 where not exists (
   select 1 from public.governorates g where g.code = v.code
 );

-- ---------- 2. neighborhoods ----------
insert into public.neighborhoods (governorate_id, name_ar, name_en, lat, lng, sort_order)
select g.id, v.name_ar, v.name_en, v.lat, v.lng, v.sort_order
  from (values
    ('CAI', 'مدينة نصر',   'Nasr City',   30.0511, 31.3656, 1),
    ('CAI', 'المعادي',     'Maadi',       29.9602, 31.2569, 2),
    ('CAI', 'مصر الجديدة', 'Heliopolis',  30.0877, 31.3350, 3),
    ('GIZ', 'المهندسين',   'Mohandessin', 30.0546, 31.2001, 4),
    ('GIZ', 'الدقي',       'Dokki',       30.0384, 31.2122, 5),
    ('GIZ', 'فيصل',        'Faisal',      30.0074, 31.1747, 6)
  ) as v(gov_code, name_ar, name_en, lat, lng, sort_order)
  join public.governorates g on g.code = v.gov_code
 where not exists (
   select 1 from public.neighborhoods n
    where n.governorate_id = g.id and lower(n.name_ar) = lower(v.name_ar)
 );

-- ---------- 3. realtime publication ----------
do $$
declare
  v_table text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach v_table in array array[
      'requests', 'trips', 'messages', 'notifications', 'emergency_alerts'
    ] loop
      if not exists (
        select 1 from pg_publication_tables
         where pubname = 'supabase_realtime'
           and schemaname = 'public'
           and tablename = v_table
      ) then
        execute format('alter publication supabase_realtime add table public.%I', v_table);
      end if;
    end loop;
  end if;
end $$;
