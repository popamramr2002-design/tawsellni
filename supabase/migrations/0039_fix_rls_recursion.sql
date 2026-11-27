-- توصّلني — إصلاح تكرار سياسات RLS (infinite recursion in policy)
--
-- المشكلة:
--   سياسة القراءة على `requests` تتحقق من وجود عرض عبر `offers`، وسياسة القراءة
--   على `offers` تتحقق من ملكية الطلب عبر `requests`، فيدخل Postgres في تقييم
--   متبادل لا نهائي ويرجع: 42P17 infinite recursion detected in policy for
--   relation "requests". النتيجة أن أي قراءة على users/requests/offers/trips
--   تفشل بـ 500، ولوحة التحكم تفشل في قراءة دور المستخدم فتظهر رسالة
--   «هذا الحساب لا يملك صلاحية الإدارة» حتى للحساب الذي دوره admin.
--
-- الحل:
--   نقل الفحوص العابرة للجداول إلى دوال security definer تتجاوز RLS، ثم إعادة
--   بناء السياسات عليها. نفس الصلاحيات تمامًا، بلا تكرار.
--
-- الرجوع للخلف (إن لزم): أعد إنشاء السياسات الخمس بنصوص 0002_rls.sql الأصلية
--   واحذف الدوال الأربع في نهاية هذا الملف.

-- ---------- helpers (security definer ⇒ bypass RLS) ----------
create or replace function public.rider_owns_request(p_request uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from requests r where r.id = p_request and r.rider_id = auth.uid()
  );
$$;

create or replace function public.captain_has_offer(p_request uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from offers o where o.request_id = p_request and o.captain_id = auth.uid()
  );
$$;

-- الكابتن ظهر للراكب صاحب الطلب بعرض قائم (pending/accepted)
create or replace function public.captain_offered_to_rider(p_captain uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from offers o
    join requests r on r.id = o.request_id
    where o.captain_id = p_captain
      and r.rider_id = auth.uid()
      and o.status in ('pending', 'accepted')
  );
$$;

-- المستخدم طرف في رحلة مع المستخدم الحالي (كابتن/راكب)
create or replace function public.is_trip_counterpart(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from trips t
    join requests r on r.id = t.request_id
    where (t.captain_id = p_user and r.rider_id = auth.uid())
       or (r.rider_id = p_user and t.captain_id = auth.uid())
  );
$$;

revoke all on function public.rider_owns_request(uuid) from public;
revoke all on function public.captain_has_offer(uuid) from public;
revoke all on function public.captain_offered_to_rider(uuid) from public;
revoke all on function public.is_trip_counterpart(uuid) from public;
grant execute on function public.rider_owns_request(uuid) to authenticated;
grant execute on function public.captain_has_offer(uuid) to authenticated;
grant execute on function public.captain_offered_to_rider(uuid) to authenticated;
grant execute on function public.is_trip_counterpart(uuid) to authenticated;

-- ---------- offers ----------
drop policy if exists "read offers" on offers;
create policy "read offers" on offers for select
  using (captain_id = auth.uid() or is_admin() or public.rider_owns_request(request_id));

-- ---------- requests ----------
drop policy if exists "rider reads own requests" on requests;
create policy "rider reads own requests" on requests for select
  using (
    rider_id = auth.uid()
    or is_admin()
    or (status in ('searching', 'offered') and my_captain_verified())
    or public.captain_has_offer(id)
  );

-- ---------- trips ----------
drop policy if exists "read trips" on trips;
create policy "read trips" on trips for select
  using (captain_id = auth.uid() or is_admin() or public.rider_owns_request(request_id));

-- ---------- users ----------
drop policy if exists "rider sees captains who offered" on users;
create policy "rider sees captains who offered" on users for select
  using (public.captain_offered_to_rider(id));

drop policy if exists "trip counterpart user" on users;
create policy "trip counterpart user" on users for select
  using (public.is_trip_counterpart(id));
