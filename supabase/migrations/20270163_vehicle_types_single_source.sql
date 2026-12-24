-- ===========================================================================
-- 20270163_vehicle_types_single_source.sql — مصدر واحد للمركبات
-- ===========================================================================
-- المركبات كانت مكتوبة في الكود في تسع قوائم مختلفة، وكل قائمة بتتكلم بمفردات
-- مختلفة: `vehicles.type` بيقول `private` و`scooter`، و`shipments.vehicle_type`
-- بيقول `car` و`motorcycle`. فمقارنة بسيطة بين الاتنين مستحيلة، وأي فلترة
-- بالمركبة كانت بتتحايل بمطابقة كلمات عربية.
--
-- الملف ده بيعمل المصدر الواحد:
--   • public.vehicle_types — مفتاح ثابت لكل مركبة حقيقية، والاسم بالعربي
--     والإنجليزي، والأيقونة، والحمولة، ومفتاح قديم (legacy_key) بيتقرأ وقت
--     القراءة، فصف لسه مكتوب بـ`car` بيتقري `private` من غير ما يتعدل.
--   • public.service_vehicle_types — كل خدمة بتعرض أنهي مركبات، بسعرها في
--     الخدمة دي. الأدمن هو اللي بيضيف ويعدل ويقفل، من غير نشر.
--
-- وبيحرّك البيانات الموجودة على المفاتيح الجديدة، وبيضم أي مفتاح مالوش صف
-- بدل ما يسقطه. كل جملة واقفة لوحدها: لو جملة متأخرة فشلت، اللي قبلها مطبَّق.
--
-- نفس المحتوى اللي اتشغّل في محرر SQL عند صاحب المشروع، بنفس الترتيب؛ الفرق
-- الوحيد إن ملف الهجرة مالوش begin/commit لكل جملة (زي باقي الهجرات) ولا
-- استعلامات التقارير اللي في آخر الملف اليدوي، لأنها مش بتغيّر حاجة.
-- ===========================================================================

create table if not exists public.vehicle_types (
  key text primary key,
  name_ar text not null,
  name_en text not null default '',
  icon text not null default '',
  description_ar text not null default '',
  max_weight_kg integer,
  active boolean not null default true,
  sort_order integer not null default 0,
  legacy_key text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.service_vehicle_types (
  service_type_id uuid not null references public.service_types (id) on delete cascade,
  vehicle_type_key text not null references public.vehicle_types (key) on delete cascade,
  base_fare numeric(10,2),
  per_km numeric(10,2),
  min_fare numeric(10,2),
  sort_order integer not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (service_type_id, vehicle_type_key)
);

create index if not exists service_vehicle_types_vehicle_idx
  on public.service_vehicle_types (vehicle_type_key);

insert into public.vehicle_types (key, name_ar, name_en, icon, description_ar, max_weight_kg, sort_order, legacy_key) values
  ('private',     'ملاكي',    'Private car',  'directions_car_rounded',     'سيارة ملاكي للركاب والطرود المتوسطة', 400,   10, 'car'),
  ('scooter',     'موتوسيكل', 'Motorcycle',   'two_wheeler_rounded',        'موتوسيكل أو سكوتر للطرود الصغيرة',    20,    20, 'motorcycle'),
  ('bicycle',     'دراجة',    'Bicycle',      'pedal_bike_rounded',         'دراجة للمستندات داخل الحي',           5,     30, ''),
  ('tuk_tuk',     'توك توك',  'Tuk-tuk',      'electric_rickshaw_rounded',  'توك توك للأحياء الضيقة',              15,    40, ''),
  ('tricycle',    'تروسيكل',  'Tricycle',     'electric_rickshaw_rounded',  'تروسيكل للطرود الخفيفة',              250,   50, ''),
  ('fine',        'كيوت',     'Kei truck',    'local_shipping_rounded',     'كيوت للطرود المتوسطة',                500,   60, ''),
  ('van',         'فان',      'Van',          'airport_shuttle_rounded',    'فان للركاب والأحمال المتوسطة',        1000,  70, ''),
  ('quarter_ton', 'ربع نقل',  'Quarter ton',  'local_shipping_rounded',     'ربع نقل حتى ٢٥٠ كجم',                 250,   80, ''),
  ('half_ton',    'نصف نقل',  'Half ton',     'local_shipping_rounded',     'نصف نقل حتى ٥٠٠ كجم',                 500,   90, ''),
  ('truck',       'نقل',      'Truck',        'local_shipping_rounded',     'نقل للأحمال الثقيلة',                 5000,  100, ''),
  ('dyna',        'دينا',     'Dyna',         'fire_truck_rounded',         'دينا بين المحافظات',                  3000,  110, ''),
  ('trailer',     'تريلا',    'Trailer',      'fire_truck_rounded',         'تريلا للأحمال الكبيرة',               20000, 120, ''),
  ('bus',         'أتوبيس',   'Bus',          'directions_bus_rounded',     'أتوبيس للرحلات والمدارس',             null,  130, '')
on conflict (key) do nothing;

with label_map(label, vehicle_type_key) as (
  values
    ('ملاكي', 'private'),
    ('سيارة', 'private'),
    ('سكوتر', 'scooter'),
    ('موتوسيكل', 'scooter'),
    ('دراجة', 'bicycle'),
    ('توك توك', 'tuk_tuk'),
    ('تروسيكل', 'tricycle'),
    ('كيوت', 'fine'),
    ('فان', 'van'),
    ('ربع نقل', 'quarter_ton'),
    ('نص نقل', 'half_ton'),
    ('نصف نقل', 'half_ton'),
    ('نقل', 'truck'),
    ('دينا', 'dyna'),
    ('تريلا', 'trailer'),
    ('أتوبيس', 'bus'),
    ('باص', 'bus')
)
insert into public.service_vehicle_types (service_type_id, vehicle_type_key, sort_order)
select st.id, lm.vehicle_type_key, (v.ord)::int
  from public.service_types st
  cross join lateral unnest(coalesce(st.variants, '{}'::text[])) with ordinality as v(label, ord)
  join label_map lm on lm.label = btrim(v.label)
on conflict (service_type_id, vehicle_type_key) do nothing;

insert into public.service_vehicle_types (service_type_id, vehicle_type_key, sort_order)
select st.id, d.vehicle_type_key, d.sort_order
  from public.service_types st
  join (values
          ('inside_city', 'scooter', 1),
          ('inside_city', 'private', 2),
          ('parcel', 'scooter', 1),
          ('parcel', 'private', 2),
          ('freight', 'private', 1),
          ('freight', 'quarter_ton', 2),
          ('freight', 'half_ton', 3),
          ('freight', 'truck', 4)
       ) as d(code, vehicle_type_key, sort_order) on d.code = st.code
on conflict (service_type_id, vehicle_type_key) do nothing;

update public.service_vehicle_types s
   set base_fare = coalesce(s.base_fare, st.base_fare),
       per_km = coalesce(s.per_km, st.per_km),
       min_fare = coalesce(s.min_fare, st.min_fare)
  from public.service_types st
 where st.id = s.service_type_id;

update public.shipments set vehicle_type = 'private' where vehicle_type = 'car';

update public.shipments set vehicle_type = 'scooter' where vehicle_type = 'motorcycle';

insert into public.vehicle_types (key, name_ar, name_en, sort_order)
select distinct btrim(v.type), btrim(v.type), btrim(v.type), 900
  from public.vehicles v
 where v.type is not null
   and btrim(v.type) <> ''
   and not exists (select 1 from public.vehicle_types t where t.key = btrim(v.type))
on conflict (key) do nothing;

insert into public.vehicle_types (key, name_ar, name_en, sort_order)
select distinct btrim(s.vehicle_type), btrim(s.vehicle_type), btrim(s.vehicle_type), 900
  from public.shipments s
 where s.vehicle_type is not null
   and btrim(s.vehicle_type) <> ''
   and not exists (select 1 from public.vehicle_types t where t.key = btrim(s.vehicle_type))
on conflict (key) do nothing;

alter table public.vehicle_types enable row level security;

drop policy if exists "vehicle types readable" on public.vehicle_types;

create policy "vehicle types readable" on public.vehicle_types for select using (true);

drop policy if exists "admin writes vehicle_types" on public.vehicle_types;

create policy "admin writes vehicle_types" on public.vehicle_types for all using (public.is_admin()) with check (public.is_admin());

alter table public.service_vehicle_types enable row level security;

drop policy if exists "service vehicle types readable" on public.service_vehicle_types;

create policy "service vehicle types readable" on public.service_vehicle_types for select using (true);

drop policy if exists "admin writes service_vehicle_types" on public.service_vehicle_types;

create policy "admin writes service_vehicle_types" on public.service_vehicle_types for all using (public.is_admin()) with check (public.is_admin());
