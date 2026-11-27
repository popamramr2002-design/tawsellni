-- ═══════════════════════════════════════════════════════════════════════════
-- verify_0037.sql — فحص ما بعد تطبيق 0037
-- ═══════════════════════════════════════════════════════════════════════════
-- كل صف يعطي OK أو MISSING. المتوقَّع: 13 فحصًا كلها OK.
--
--   3 أعمدة صور على vehicles
--   1 دالة verify_ride_pin(uuid, text) بصلاحية authenticated
--   6 رايات في app_settings قيمتها false
--   1 صف في سجل الترحيلات
-- ═══════════════════════════════════════════════════════════════════════════

with expected_columns (col) as (
  values ('photo_front_url'), ('photo_back_url'), ('photo_plate_url')
),
expected_flags (key) as (
  values ('captain_pin_enabled'), ('captain_trip_enabled'),
         ('captain_vehicle_enabled'), ('captain_stats_enabled'),
         ('captain_withdraw_enabled'), ('captain_dashboard_enabled')
),
results as (
  select 'column' as section, c.col as object,
         exists (
           select 1 from information_schema.columns ic
            where ic.table_schema = 'public'
              and ic.table_name = 'vehicles'
              and ic.column_name = c.col
         ) as present
    from expected_columns c

  union all
  select 'function', 'verify_ride_pin(uuid,text)',
         exists (
           select 1 from pg_proc p
             join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname = 'verify_ride_pin'
         )
  union all
  select 'grant', 'authenticated → verify_ride_pin',
         has_function_privilege('authenticated', 'public.verify_ride_pin(uuid,text)', 'execute')
  union all
  select 'security', 'verify_ride_pin is security definer',
         coalesce(
           (select p.prosecdef from pg_proc p
              join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public' and p.proname = 'verify_ride_pin'),
           false
         )

  union all
  select 'flag', f.key,
         exists (
           select 1 from public.app_settings s
            where s.key = f.key and s.value = 'false'::jsonb
         )
    from expected_flags f

  union all
  select 'migration-row', '0037',
         exists (
           select 1 from supabase_migrations.schema_migrations m
            where m.version = '0037'
         )
)
select section, object,
       case when present then 'OK' else 'MISSING' end as status
  from results
 order by (case when present then 1 else 0 end), section, object;
