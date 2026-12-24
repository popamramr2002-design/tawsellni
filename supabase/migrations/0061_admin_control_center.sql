-- 0061 — مركز التحكم: مرحلة الإطلاق، حالة النظام، صلاحيات الأدمن، وسجل التعديلات.
--
-- يطبّق هذا الملف ما تحتاجه صفحة /control في لوحة التحكم:
--   1. مفاتيح app_settings الجديدة (launch_phase, system_state, general).
--   2. مرحلة أولى: خدمة السكوتر مفعّلة فقط، وباقي الخدمات تبقى معطّلة بدون حذف.
--   3. أدوار فرعية للأدمن (owner / manager / support) للتحقق من الصلاحيات (RBAC).
--   4. مشغّل (trigger) يكتب كل تعديل على app_settings في audit_logs.
--
-- لا يُطبَّق تلقائيًا. شغّله من Supabase → SQL Editor بعد المراجعة.

-- ---------- 1. مفاتيح الإعدادات ----------
insert into public.app_settings (key, value) values
  ('launch_phase', '"mvp"'::jsonb),
  ('system_state', '"online"'::jsonb),
  ('general', jsonb_build_object(
    'currency', 'EGP',
    'language', 'ar',
    'min_order', 0,
    'maintenance_message', 'التطبيق في الصيانة، نعود قريبًا.'
  ))
on conflict (key) do nothing;

-- ---------- 2. الإطلاق المحدود: السكوتر فقط ----------
-- الصفوف تبقى كما هي (الاسم، الأيقونة، الترتيب، الصور)؛ يُغيّر عمود active فقط.
update public.services set active = (code in ('scooter', 'ride')), updated_at = now();

-- المزايا التي يحتاجها مسار السكوتر تبقى مفتوحة، وباقي المراحل مغلقة.
insert into public.app_settings (key, value) values
  ('ride_booking_enabled',      'true'::jsonb),
  ('ride_tracking_enabled',     'true'::jsonb),
  ('ride_chat_enabled',         'true'::jsonb),
  ('ride_rating_enabled',       'true'::jsonb),
  ('captain_pin_enabled',       'true'::jsonb),
  ('captain_trip_enabled',      'true'::jsonb),
  ('captain_vehicle_enabled',   'true'::jsonb),
  ('realtime_enabled',          'true'::jsonb),
  ('grocery_enabled',           'false'::jsonb),
  ('school_parent_enabled',     'false'::jsonb),
  ('school_tracking_enabled',   'false'::jsonb),
  ('school_captain_enabled',    'false'::jsonb),
  ('ship_booking_enabled',      'false'::jsonb),
  ('ship_tracking_enabled',     'false'::jsonb)
on conflict (key) do update
  set value = excluded.value, updated_at = now();

-- ---------- 3. أدوار الأدمن الفرعية (RBAC) ----------
-- users.role يبقى 'admin' كما هو (نوع user_role). هذا الجدول يضيف نطاقًا:
--   owner   كل شيء، شامل تعديل الأدوار
--   manager إدارة التشغيل والتسعير والخدمات
--   support قراءة + الرد على الشكاوى ومراجعة الوثائق
do $$
begin
  if not exists (select 1 from pg_type where typname = 'admin_scope') then
    create type admin_scope as enum ('owner', 'manager', 'support');
  end if;
end $$;

create table if not exists public.admin_roles (
  user_id uuid primary key references public.users (id) on delete cascade,
  scope admin_scope not null default 'support',
  granted_by uuid references public.users (id) on delete set null,
  updated_at timestamptz not null default now()
);

alter table public.admin_roles enable row level security;

drop policy if exists "admins read admin roles" on public.admin_roles;
create policy "admins read admin roles" on public.admin_roles
  for select using (is_admin());

-- The predicate reads admin_roles through a security-definer function: asking
-- the table directly from a policy on the table is 42P17 infinite recursion.
create or replace function public.is_admin_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.admin_roles
     where user_id = auth.uid() and scope = 'owner'
  );
$$;

drop policy if exists "owners write admin roles" on public.admin_roles;
create policy "owners write admin roles" on public.admin_roles
  for all using (public.is_admin_owner()) with check (public.is_admin_owner());

-- النطاق الحالي. غياب صف يعني 'owner' للأدمن الأول حتى يبدأ التوزيع،
-- حتى لا تُقفل اللوحة على نفسها بعد الترحيل مباشرة.
create or replace function public.admin_scope_of() returns admin_scope
language sql security definer set search_path = public stable as $$
  select coalesce(
    (select scope from public.admin_roles where user_id = auth.uid()),
    'owner'::admin_scope
  );
$$;

-- ---------- 4. سجل التعديلات ----------
create or replace function public.log_app_settings_change() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.audit_logs (user_id, action, entity_type, entity_id, old_data, new_data)
  values (
    auth.uid(),
    lower(tg_op),
    'app_settings',
    null,
    case when tg_op = 'INSERT' then null else jsonb_build_object('key', old.key, 'value', old.value) end,
    jsonb_build_object('key', new.key, 'value', new.value)
  );
  return new;
end $$;

drop trigger if exists trg_audit_app_settings on public.app_settings;
create trigger trg_audit_app_settings
  after insert or update on public.app_settings
  for each row execute function public.log_app_settings_change();

-- ---------- تحقق ----------
select key, value from public.app_settings
where key in ('launch_phase', 'system_state', 'general')
order by key;

select code, name_ar, active from public.services order by sort_order;

-- ---------- رجوع (اختياري) ----------
-- update public.services set active = true, updated_at = now();
-- update public.app_settings set value = '"expansion"'::jsonb where key = 'launch_phase';
