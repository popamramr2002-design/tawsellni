-- Proof-of-delivery photos for shipments (captain uploads at delivery).
-- The bucket is private; riders, the uploading captain and admins can read.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('shipment-proofs', 'shipment-proofs', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

drop policy if exists "captain uploads shipment proof" on storage.objects;
create policy "captain uploads shipment proof" on storage.objects for insert to authenticated
with check (
  bucket_id = 'shipment-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "read shipment proof" on storage.objects;
create policy "read shipment proof" on storage.objects for select to authenticated
using (
  bucket_id = 'shipment-proofs'
  and (
    (storage.foldername(name))[1] = auth.uid()::text
    or is_admin()
    or exists (
      select 1 from public.shipments s
      where s.rider_id = auth.uid()
        and s.proof_photo_url = name
    )
  )
);

drop policy if exists "captain deletes own shipment proof" on storage.objects;
create policy "captain deletes own shipment proof" on storage.objects for delete to authenticated
using (
  bucket_id = 'shipment-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
);