-- Rider home — vehicles under «خارج المدينة» + admin-managed artwork.
--
-- 1) The intercity service gains its vehicle labels, exactly like «داخل المدينة»:
--    the trip keeps the intercity fare while the rider picks ملاكي / مميز / فان.
--    Existing variants are never overwritten.
-- 2) `app_settings` row key = 'service_art' holds the tab/vehicle artwork chosen
--    in the dashboard (`admin/app/service-art`). The mobile app reads it once at
--    startup (lib/features/rider_orders/data/service_art_settings.dart).
-- 3) A public bucket for the images the admin uploads from the dashboard.

update service_types
set variants = array['ملاكي', 'مميز', 'فان']
where code = 'intercity'
  and coalesce(cardinality(variants), 0) = 0;

insert into public.app_settings (key, value)
values ('service_art', '{}'::jsonb)
on conflict (key) do nothing;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('service-art', 'service-art', true, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists "service art public read" on storage.objects;
create policy "service art public read" on storage.objects for select
using (bucket_id = 'service-art');

drop policy if exists "admin service art write" on storage.objects;
create policy "admin service art write" on storage.objects for insert to authenticated
with check (bucket_id = 'service-art' and is_admin());

drop policy if exists "admin service art update" on storage.objects;
create policy "admin service art update" on storage.objects for update to authenticated
using (bucket_id = 'service-art' and is_admin());

drop policy if exists "admin service art delete" on storage.objects;
create policy "admin service art delete" on storage.objects for delete to authenticated
using (bucket_id = 'service-art' and is_admin());
