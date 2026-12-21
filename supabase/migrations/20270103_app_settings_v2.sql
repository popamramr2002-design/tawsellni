-- Phase: structured, admin-controlled application settings.
-- Extends the existing `app_settings` (key/value) table with metadata, history,
-- validation RPCs, RLS and seeded defaults. Idempotent: safe to run more than once.

-- ---------- 1. extend app_settings ----------
alter table public.app_settings
  add column if not exists value_type text not null default 'json',
  add column if not exists category text not null default 'general',
  add column if not exists label_ar text,
  add column if not exists description_ar text,
  add column if not exists min_value numeric,
  add column if not exists max_value numeric,
  add column if not exists is_public boolean not null default false;

do $$ begin
  if not exists (select 1 from pg_constraint where conname='app_settings_value_type_check') then
    alter table public.app_settings
      add constraint app_settings_value_type_check
      check (value_type in ('number','boolean','string','json','percentage','money','duration_seconds'));
  end if;
end $$;

-- ---------- 2. history table ----------
create table if not exists public.app_settings_history (
  id uuid primary key default gen_random_uuid(),
  key text not null references public.app_settings (key) on delete cascade,
  old_value jsonb,
  new_value jsonb not null,
  changed_by uuid references public.users (id) on delete set null,
  changed_at timestamptz not null default now(),
  note text
);

create index if not exists app_settings_history_key_idx
  on public.app_settings_history (key, changed_at desc);

-- ---------- 3. trigger: log every change ----------
create or replace function public.app_settings_log_change()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into public.app_settings_history (key, old_value, new_value, changed_by)
    values (new.key, null, new.value, coalesce(new.updated_by, auth.uid()));
    return new;
  elsif tg_op = 'UPDATE' and new.value is distinct from old.value then
    insert into public.app_settings_history (key, old_value, new_value, changed_by)
    values (new.key, old.value, new.value, coalesce(new.updated_by, auth.uid()));
    return new;
  end if;
  return new;
end $$;

drop trigger if exists app_settings_log_change_trg on public.app_settings;
create trigger app_settings_log_change_trg
  after insert or update on public.app_settings
  for each row execute function public.app_settings_log_change();

-- ---------- 4. RLS ----------
alter table public.app_settings enable row level security;
alter table public.app_settings_history enable row level security;

drop policy if exists "app settings are readable" on public.app_settings;
drop policy if exists "admins write app settings" on public.app_settings;
drop policy if exists "app_settings_public_read" on public.app_settings;
drop policy if exists "app_settings_admin_read" on public.app_settings;
drop policy if exists "app_settings_admin_write" on public.app_settings;

-- Public settings readable by everyone (signed-in or not) so the app can boot.
create policy "app_settings_public_read" on public.app_settings
  for select using (is_public = true);

-- Admins read every setting.
create policy "app_settings_admin_read" on public.app_settings
  for select using (public.is_admin());

-- Admins write.
create policy "app_settings_admin_write" on public.app_settings
  for all using (public.is_admin()) with check (public.is_admin());

-- History: admins read all; users read history of public settings.
drop policy if exists "app_settings_history_admin_read" on public.app_settings_history;
drop policy if exists "app_settings_history_public_read" on public.app_settings_history;
create policy "app_settings_history_admin_read" on public.app_settings_history
  for select using (public.is_admin());
create policy "app_settings_history_public_read" on public.app_settings_history
  for select using (
    exists (select 1 from public.app_settings s where s.key = app_settings_history.key and s.is_public = true)
  );

-- ---------- 5. RPC: public settings ----------
create or replace function public.get_public_settings()
returns setof public.app_settings
language sql stable security definer set search_path = public as $$
  select * from public.app_settings where is_public = true;
$$;

grant execute on function public.get_public_settings() to anon, authenticated;

-- ---------- 6. RPC: admin update with validation ----------
create or replace function public.admin_update_setting(p_key text, p_value jsonb)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  v_row public.app_settings;
  v_num numeric;
  v_ok boolean := true;
  v_msg text := '';
begin
  if not public.is_admin() then
    raise exception 'غير مصرح: هذه الإعدادات للأدمن فقط.' using errcode = '42501';
  end if;

  select * into v_row from public.app_settings where key = p_key;
  if not found then
    raise exception 'الإعداد «%» غير موجود.', p_key using errcode = 'P0002';
  end if;

  -- type validation
  if v_row.value_type in ('number','percentage','money','duration_seconds') then
    if jsonb_typeof(p_value) <> 'number' then
      raise exception 'القيمة يجب أن تكون رقمًا.' using errcode = 'P0001';
    end if;
    v_num := (p_value #>> '{}')::numeric;
    if v_row.min_value is not null and v_num < v_row.min_value then
      raise exception 'القيمة أصغر من الحد الأدنى (%).', v_row.min_value using errcode = 'P0001';
    end if;
    if v_row.max_value is not null and v_num > v_row.max_value then
      raise exception 'القيمة أكبر من الحد الأقصى (%).', v_row.max_value using errcode = 'P0001';
    end if;
  elsif v_row.value_type = 'boolean' then
    if jsonb_typeof(p_value) <> 'boolean' then
      raise exception 'القيمة يجب أن تكون صحيحة/خطأ.' using errcode = 'P0001';
    end if;
  elsif v_row.value_type = 'string' then
    if jsonb_typeof(p_value) <> 'string' then
      raise exception 'القيمة يجب أن تكون نصًا.' using errcode = 'P0001';
    end if;
  end if;

  update public.app_settings
     set value = p_value,
         updated_at = now(),
         updated_by = auth.uid()
   where key = p_key;

  return jsonb_build_object('ok', true, 'key', p_key);
end $$;

revoke all on function public.admin_update_setting(text, jsonb) from public, anon;
grant execute on function public.admin_update_setting(text, jsonb) to authenticated;

-- ---------- 7. RPC: revert to a history entry ----------
create or replace function public.revert_setting(p_key text, p_history_id uuid)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  v_hist public.app_settings_history;
  v_old jsonb;
begin
  if not public.is_admin() then
    raise exception 'غير مصرح: هذه الإعدادات للأدمن فقط.' using errcode = '42501';
  end if;
  select * into v_hist from public.app_settings_history
   where id = p_history_id and key = p_key;
  if not found then
    raise exception 'سجل التغيير غير موجود.' using errcode = 'P0002';
  end if;
  v_old := v_hist.old_value;
  if v_old is null then
    raise exception 'لا توجد قيمة قديمة للرجوع إليها.' using errcode = 'P0001';
  end if;
  update public.app_settings
     set value = v_old, updated_at = now(), updated_by = auth.uid()
   where key = p_key;
  return jsonb_build_object('ok', true, 'key', p_key);
end $$;

revoke all on function public.revert_setting(text, uuid) from public, anon;
grant execute on function public.revert_setting(text, uuid) to authenticated;

-- ---------- 8. seed defaults (idempotent) ----------
insert into public.app_settings (key, value, value_type, category, label_ar, description_ar, min_value, max_value, is_public) values
  ('commission_delivery', '12'::jsonb, 'percentage', 'commission', 'نسبة عمولة التوصيل', 'نسبة عمولة المنصة على طلبات التوصيل', 0, 30, true),
  ('commission_rides', '10'::jsonb, 'percentage', 'commission', 'نسبة عمولة المشاوير', 'نسبة عمولة المنصة على المشاوير', 0, 30, true),
  ('commission_craftsman', '8'::jsonb, 'percentage', 'commission', 'نسبة عمولة الصنايعي', 'نسبة عمولة المنصة على الصنايعي', 0, 30, true),
  ('commission_tutoring', '10'::jsonb, 'percentage', 'commission', 'نسبة عمولة الدروس', 'نسبة عمولة المنصة على الدروس', 0, 30, true),
  ('commission_food', '15'::jsonb, 'percentage', 'commission', 'نسبة عمولة الأكل البيتي', 'نسبة عمولة المنصة على الأكل البيتي', 0, 30, true),
  ('base_fare', '1000'::jsonb, 'money', 'pricing', 'السعر الأساسي', 'السعر الأساسي للرحلة (فلس/أصغر وحدة)', 0, 100000, true),
  ('price_per_km', '500'::jsonb, 'money', 'pricing', 'سعر الكيلومتر', 'سعر الكيلومتر (فلس/أصغر وحدة)', 0, 100000, true),
  ('price_per_min', '100'::jsonb, 'money', 'pricing', 'سعر الدقيقة', 'سعر الدقيقة (فلس/أصغر وحدة)', 0, 100000, true),
  ('min_fare', '2000'::jsonb, 'money', 'pricing', 'أقل أجرة', 'أقل أجرة ممكنة للرحلة', 0, 100000, true),
  ('peak_multiplier', '1.25'::jsonb, 'number', 'pricing', 'معامل وقت الذروة', 'مضاعف السعر في وقت الذروة', 1, 3, true),
  ('peak_start_hour', '7'::jsonb, 'number', 'pricing', 'بداية الذروة (ساعة)', 'ساعة بداية وقت الذروة', 0, 23, true),
  ('peak_end_hour', '10'::jsonb, 'number', 'pricing', 'نهاية الذروة (ساعة)', 'ساعة نهاية وقت الذروة', 0, 23, true),
  ('vehicle_class_multiplier', '1'::jsonb, 'number', 'pricing', 'معامل فئة العربية', 'مضاعف سعر فئة المركبة', 0.5, 5, true),
  ('service_fee', '0'::jsonb, 'money', 'pricing', 'رسوم الخدمة', 'رسوم خدمة ثابتة', 0, 100000, true),
  ('free_cancel_minutes', '5'::jsonb, 'duration_seconds', 'cancellation', 'مدة الإلغاء المجاني (دقائق)', 'دقائق الإلغاء بدون رسوم', 0, 60, true),
  ('cancel_fee', '0'::jsonb, 'money', 'cancellation', 'قيمة رسوم الإلغاء', 'رسوم الإلغاء بعد المدة', 0, 100000, true),
  ('min_withdrawal', '200'::jsonb, 'money', 'wallet', 'حد السحب الأدنى', 'أقل مبلغ للسحب (EGP)', 0, 100000, true),
  ('max_withdrawal_daily', '5000'::jsonb, 'money', 'wallet', 'حد السحب اليومي', 'أقصى مبلغ سحب يومي (EGP)', 0, 1000000, true),
  ('offer_countdown_seconds', '25'::jsonb, 'duration_seconds', 'dispatch', 'مدة العد التنازلي للعرض (ث)', 'ثواني قبل إعادة التوزيع', 20, 30, true),
  ('redistribution_count', '3'::jsonb, 'number', 'dispatch', 'عدد مرات إعادة التوزيع', 'كم مرة يُعاد توزيع الطلب', 1, 10, true),
  ('max_dispatch_distance_km', '10'::jsonb, 'number', 'dispatch', 'أقصى مسافة توزيع (كم)', 'أقصى مسافة (كم) لتوزيع الطلب', 1, 100, true),
  ('captain_location_validity_seconds', '60'::jsonb, 'duration_seconds', 'dispatch', 'مدة صلاحية موقع الكابتن (ث)', 'ثواني قبل اعتبار موقع الكابتن قديمًا', 30, 300, true),
  ('min_rating_to_receive', '4'::jsonb, 'number', 'captain', 'أقل تقييم لاستلام طلبات', 'أقل تقييم (نجوم) يسمح باستلام طلبات', 1, 5, true),
  ('insurance_required', 'false'::jsonb, 'boolean', 'insurance', 'شرط التأمين', 'هل التأمين مطلوب للكابتن', null, null, true),
  ('insurance_min_trips', '50'::jsonb, 'number', 'insurance', 'عدد الرحلات للتأمين', 'عدد الرحلات قبل تفعيل التأمين', 0, 10000, true),
  ('insurance_paid_by', '"platform"'::jsonb, 'string', 'insurance', 'من يدفع التأمين', 'من يتحمل رسوم التأمين', null, null, true),
  ('deposit_pct', '20'::jsonb, 'percentage', 'payment', 'نسبة العربون', 'نسبة العربون عند الحجز', 0, 100, true),
  ('deposit_min', '5000'::jsonb, 'money', 'payment', 'حد العربون الأدنى', 'أقل مبلغ للعربون', 0, 100000, true),
  ('deposit_max', '50000'::jsonb, 'money', 'payment', 'حد العربون الأقصى', 'أقصى مبلغ للعربون', 0, 1000000, true),
  ('food_delivery_minutes', '45'::jsonb, 'duration_seconds', 'food', 'مدة توصيل الأكل (دقائق)', 'الوقت المتوقع لتوصيل الأكل', 10, 180, true),
  ('default_lessons', '1'::jsonb, 'number', 'tutoring', 'عدد الحصص الافتراضي', 'عدد الحصص الافتراضي في حجز درس', 1, 100, true),
  ('captain_ready_minutes_before', '15'::jsonb, 'duration_seconds', 'captain', 'دقائق قبل الجاهزية', 'دقائق قبل إرسال طلب الكابتن', 0, 120, true),
  ('wait_at_door_minutes', '5'::jsonb, 'duration_seconds', 'trip', 'مدة الانتظار عند باب العميل', 'دقائق انتظار الكابتن عند باب العميل', 0, 30, true),
  ('payout_delay_days', '7'::jsonb, 'duration_seconds', 'wallet', 'مدة صرف مستحقات الكابتن (أيام)', 'أيام قبل صرف مستحقات الكابتن', 0, 30, true),
  ('refund_policy_no_show', '"credit"'::jsonb, 'string', 'refund', 'سياسة الاسترداد (عميل غير موجود)', 'credit أو refund أو none', null, null, true),
  ('payment_mode_delivery', '"full"'::jsonb, 'string', 'payment', 'طريقة دفع التوصيل', 'full أو deposit', null, null, true),
  ('payment_mode_rides', '"full"'::jsonb, 'string', 'payment', 'طريقة دفع المشاوير', 'full أو deposit', null, null, true),
  ('payment_mode_craftsman', '"full"'::jsonb, 'string', 'payment', 'طريقة دفع الصنايعي', 'full أو deposit', null, null, true),
  ('payment_mode_tutoring', '"full"'::jsonb, 'string', 'payment', 'طريقة دفع الدروس', 'full أو deposit', null, null, true),
  ('payment_mode_food', '"full"'::jsonb, 'string', 'payment', 'طريقة دفع الأكل البيتي', 'full (العربون مقفول)', null, null, true)
on conflict (key) do nothing;

-- mark food deposit as locked (description note) - store as extra? keep simple.
update public.app_settings set is_public = true where is_public is false and key like 'payment_mode_%';

-- food: deposit locked => ensure value full (already seeded full)
