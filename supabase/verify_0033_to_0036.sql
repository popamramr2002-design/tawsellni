-- ═══════════════════════════════════════════════════════════════════════════
-- verify_0033_to_0036.sql — فحص ما بعد تطبيق 0033 / 0034 / 0035 / 0036
-- ═══════════════════════════════════════════════════════════════════════════
-- شغّله في Supabase → SQL Editor بعد تطبيق الترحيلات الأربعة. كل صف يعطي
-- `status = OK` أو `MISSING`، وآخر استعلام يعطي المجموع. المرجع: الملفات
--   supabase/migrations/0033_ratings_and_shipping.sql
--   supabase/migrations/0034_performance_indexes.sql
--   supabase/migrations/0035_grocery_tables.sql
--   supabase/migrations/0036_school_parent_tables.sql
--
-- الأعداد المتوقَّعة (مُتحقَّق منها 2026-11-23 على myptlgscewojxsisulwt):
--   8 جداول · 21 فهرسًا مسمّى (0033: 6، 0034: 7، 0035: 4، 0036: 4)
--   18 سياسة RLS · RPC واحد · 3 جداول في supabase_realtime · 6 أقسام و20 منتجًا
--
-- ملاحظة: `create table` يولّد تلقائيًا 12 فهرسًا إضافيًا (المفاتيح الأساسية
-- و`unique` المضمَّنة في 0035/0036)، لذا يزيد pg_indexes بـ33 لا بـ21.
-- ═══════════════════════════════════════════════════════════════════════════

with expected_tables (name) as (
  values ('shipments'), ('shipment_checkpoints'),
         ('grocery_categories'), ('grocery_products'), ('grocery_orders'),
         ('absence_reports'), ('school_attendance'), ('parent_messages')
),
expected_columns (tbl, col) as (
  values ('ratings', 'tags'), ('ratings', 'tip_amount'), ('ratings', 'comment'),
         ('students', 'blood_type'), ('students', 'medical_notes'),
         ('students', 'pickup_address'), ('students', 'pickup_lat'),
         ('students', 'pickup_lng'), ('students', 'entrance_photo_url'),
         ('students', 'emergency_contacts'), ('students', 'line_id'),
         ('school_subscriptions', 'matron_name'),
         ('school_subscriptions', 'matron_phone'),
         ('school_subscriptions', 'captain_phone'),
         ('school_routes', 'matron_name'), ('school_routes', 'matron_phone')
),
expected_indexes (name) as (
  values ('ratings_trip_idx'),
         ('shipments_rider_idx'), ('shipments_status_idx'), ('shipments_carrier_idx'),
         ('shipment_checkpoints_status_key'), ('shipment_checkpoints_shipment_idx'),
         ('idx_trips_captain_accepted'), ('idx_trips_captain_completed'),
         ('idx_ratings_to_user_created'), ('idx_ratings_from_user'),
         ('idx_complaints_from_user_created'), ('idx_market_orders_request'),
         ('idx_vehicles_captain_unique'),
         ('idx_grocery_products_category_active'), ('idx_grocery_products_name_trgm'),
         ('idx_grocery_orders_user_created'), ('idx_grocery_orders_status'),
         ('idx_absence_reports_student_date'), ('idx_school_attendance_line_date'),
         ('idx_parent_messages_line_created'), ('idx_students_line_active')
),
expected_policies (tbl, name) as (
  values ('shipments', 'shipments rider read'),
         ('shipments', 'shipments rider insert'),
         ('shipments', 'shipments rider update'),
         ('shipments', 'shipments admin delete'),
         ('shipment_checkpoints', 'shipment checkpoints readable'),
         ('shipment_checkpoints', 'carrier or admin writes checkpoints'),
         ('grocery_categories', 'grocery_categories_read'),
         ('grocery_categories', 'grocery_categories_admin'),
         ('grocery_products', 'grocery_products_read'),
         ('grocery_products', 'grocery_products_admin'),
         ('grocery_orders', 'grocery_orders_read'),
         ('grocery_orders', 'grocery_orders_insert'),
         ('grocery_orders', 'grocery_orders_update'),
         ('absence_reports', 'absence_reports_guardian'),
         ('school_attendance', 'school_attendance_read'),
         ('school_attendance', 'school_attendance_write'),
         ('parent_messages', 'parent_messages_parties'),
         ('parent_messages', 'parent_messages_insert')
),
expected_realtime (name) as (
  values ('shipments'), ('shipment_checkpoints'), ('grocery_orders')
),
expected_migrations (version) as (
  values ('0033'), ('0034'), ('0035'), ('0036')
),

results as (
  -- 1. الجداول
  select 'table' as section, t.name as object,
         (to_regclass('public.' || t.name) is not null) as present
    from expected_tables t

  union all
  -- 2. الأعمدة المضافة/المعدَّلة
  select 'column', c.tbl || '.' || c.col,
         exists (
           select 1 from information_schema.columns ic
            where ic.table_schema = 'public'
              and ic.table_name = c.tbl
              and ic.column_name = c.col
         )
    from expected_columns c

  union all
  -- 3. الفهارس
  select 'index', i.name,
         exists (
           select 1 from pg_indexes pi
            where pi.schemaname = 'public' and pi.indexname = i.name
         )
    from expected_indexes i

  union all
  -- 4. سياسات RLS
  select 'policy', p.tbl || ' :: ' || p.name,
         exists (
           select 1 from pg_policies pp
            where pp.schemaname = 'public'
              and pp.tablename = p.tbl
              and pp.policyname = p.name
         )
    from expected_policies p

  union all
  -- 5. RLS مفعّل على الجداول الثلاثة الحسّاسة + الجداول الجديدة
  select 'rls-enabled', t.name,
         coalesce((select pt.rowsecurity from pg_tables pt
                    where pt.schemaname = 'public' and pt.tablename = t.name), false)
    from expected_tables t

  union all
  -- 6. RPC الدفع + صلاحية التنفيذ
  select 'function', 'pay_school_invoice(uuid,text)',
         exists (
           select 1 from pg_proc p
             join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname = 'pay_school_invoice'
         )
  union all
  select 'grant', 'authenticated → pay_school_invoice',
         has_function_privilege('authenticated',
           'public.pay_school_invoice(uuid,text)', 'execute')

  union all
  -- 7. realtime
  select 'realtime', r.name,
         exists (
           select 1 from pg_publication_tables pt
            where pt.pubname = 'supabase_realtime'
              and pt.schemaname = 'public' and pt.tablename = r.name
         )
    from expected_realtime r

  union all
  -- 8. سجل الترحيلات
  select 'migration-row', m.version,
         exists (
           select 1 from supabase_migrations.schema_migrations sm
            where sm.version = m.version
         )
    from expected_migrations m

  union all
  -- 9. البذور (6 أقسام و20 منتجًا) + امتداد pg_trgm
  select 'seed', 'grocery_categories = 6',
         (select count(*) = 6 from public.grocery_categories)
  union all
  select 'seed', 'grocery_products = 20',
         (select count(*) = 20 from public.grocery_products)
  union all
  select 'extension', 'pg_trgm',
         exists (select 1 from pg_extension where extname = 'pg_trgm')
)
select section, object,
       case when present then 'OK' else 'MISSING' end as status
  from results
 order by (case when present then 1 else 0 end), section, object;

-- ── المجموع ────────────────────────────────────────────────────────────────
-- بعد الاستعلام أعلاه يجب ألّا يكون هناك أي صف MISSING. وللتحقق السريع:
--
-- select count(*) filter (where status = 'MISSING') as missing, count(*) as total
--   from ( …same query… ) x;
--
-- الأعداد المرجعية قبل/بعد على myptlgscewojxsisulwt:
--   pg_tables     42 → 50
--   pg_indexes   104 → 137   (+21 مسمّاة و+12 مولَّدة تلقائيًا)
--   pg_policies  102 → 120   (+18)
--   pg_proc       35 → 67    (+pay_school_invoice و+31 دالة من pg_trgm)
