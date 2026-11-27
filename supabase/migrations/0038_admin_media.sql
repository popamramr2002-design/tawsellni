-- Phase E — Step 11: media buckets for the admin dashboard, a real uniqueness
-- guarantee for the service Arabic name, and coupon usage limits that the
-- database enforces instead of the form only.
--
-- 1) Three public read buckets the dashboard uploads to:
--      service-images → services.image_url
--      vehicle-images → app_settings.service_art[key].image
--      school-logos   → schools.logo_url
--    Writes are restricted to admins (`is_admin()`), reads are public because
--    the Flutter app renders the URLs directly.
-- 2) `services.name_ar` becomes unique: the dashboard validated it in the form,
--    this makes the database refuse a duplicate even from another client.
-- 3) `promo_codes` gains `usage_limit` and `applicable_to`, and `validate_promo`
--    enforces both, so a limit typed in the dashboard is not advisory.

-- ---------- 1. buckets ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('service-images', 'service-images', true, 2097152, array['image/jpeg', 'image/png', 'image/webp']),
  ('vehicle-images', 'vehicle-images', true, 2097152, array['image/jpeg', 'image/png', 'image/webp']),
  ('school-logos',   'school-logos',   true, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists "service images public read" on storage.objects;
create policy "service images public read" on storage.objects for select
using (bucket_id = 'service-images');

drop policy if exists "admin service images write" on storage.objects;
create policy "admin service images write" on storage.objects for insert to authenticated
with check (bucket_id = 'service-images' and is_admin());

drop policy if exists "admin service images update" on storage.objects;
create policy "admin service images update" on storage.objects for update to authenticated
using (bucket_id = 'service-images' and is_admin());

drop policy if exists "admin service images delete" on storage.objects;
create policy "admin service images delete" on storage.objects for delete to authenticated
using (bucket_id = 'service-images' and is_admin());

drop policy if exists "vehicle images public read" on storage.objects;
create policy "vehicle images public read" on storage.objects for select
using (bucket_id = 'vehicle-images');

drop policy if exists "admin vehicle images write" on storage.objects;
create policy "admin vehicle images write" on storage.objects for insert to authenticated
with check (bucket_id = 'vehicle-images' and is_admin());

drop policy if exists "admin vehicle images update" on storage.objects;
create policy "admin vehicle images update" on storage.objects for update to authenticated
using (bucket_id = 'vehicle-images' and is_admin());

drop policy if exists "admin vehicle images delete" on storage.objects;
create policy "admin vehicle images delete" on storage.objects for delete to authenticated
using (bucket_id = 'vehicle-images' and is_admin());

drop policy if exists "school logos public read" on storage.objects;
create policy "school logos public read" on storage.objects for select
using (bucket_id = 'school-logos');

drop policy if exists "admin school logos write" on storage.objects;
create policy "admin school logos write" on storage.objects for insert to authenticated
with check (bucket_id = 'school-logos' and is_admin());

drop policy if exists "admin school logos update" on storage.objects;
create policy "admin school logos update" on storage.objects for update to authenticated
using (bucket_id = 'school-logos' and is_admin());

drop policy if exists "admin school logos delete" on storage.objects;
create policy "admin school logos delete" on storage.objects for delete to authenticated
using (bucket_id = 'school-logos' and is_admin());

-- ---------- 2. unique Arabic service name ----------
create unique index if not exists idx_services_name_ar on public.services (name_ar);

-- ---------- 3. coupon limits ----------
alter table public.promo_codes add column if not exists usage_limit int;

alter table public.promo_codes add column if not exists applicable_to text not null default 'all'
  check (applicable_to in ('all', 'rides', 'shipping', 'grocery', 'school'));

create or replace function public.validate_promo(p_code text, p_subtotal numeric)
returns table(code text, discount numeric, valid boolean, reason text)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v promo_codes;
begin
  select * into v from promo_codes where upper(promo_codes.code) = upper(p_code) and active;
  if v.id is null then
    return query select p_code, 0::numeric, false, 'الكود غير صحيح';
  elsif v.expires_at is not null and v.expires_at < now() then
    return query select v.code, 0::numeric, false, 'انتهت صلاحية الكود';
  elsif p_subtotal < v.min_order then
    return query select v.code, 0::numeric, false,
      'الحد الأدنى للطلب ' || v.min_order::text || ' جنيه';
  elsif v.applicable_to not in ('all', 'grocery') then
    return query select v.code, 0::numeric, false, 'الكود لا ينطبق على طلبات طازة';
  elsif v.usage_limit is not null
        and (select count(*) from grocery_orders g where upper(g.coupon_code) = upper(v.code)) >= v.usage_limit then
    return query select v.code, 0::numeric, false, 'انتهى حد استخدام الكود';
  else
    return query select v.code,
      round(greatest(v.amount_off, p_subtotal * v.percent_off / 100.0), 2), true, null::text;
  end if;
end $function$;
