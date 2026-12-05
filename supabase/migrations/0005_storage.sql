-- Tawsellni — Supabase Storage buckets for captain documents, avatars and product images.
-- Documents are private; the app uploads with a short-lived client and reads via signed URLs.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('documents', 'documents', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 2097152, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('market', 'market', true, 2097152, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

-- Captain uploads only inside their own folder: documents/<auth.uid()>/...
drop policy if exists "captain uploads own documents" on storage.objects;
create policy "captain uploads own documents" on storage.objects for insert to authenticated
with check (bucket_id = 'documents' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "owner reads own documents" on storage.objects;
create policy "owner reads own documents" on storage.objects for select to authenticated
using (
  bucket_id = 'documents'
  and ((storage.foldername(name))[1] = auth.uid()::text or is_admin())
);

drop policy if exists "owner deletes own pending documents" on storage.objects;
create policy "owner deletes own pending documents" on storage.objects for delete to authenticated
using (bucket_id = 'documents' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "avatar upload" on storage.objects;
create policy "avatar upload" on storage.objects for insert to authenticated
with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "avatar public read" on storage.objects;
create policy "avatar public read" on storage.objects for select using (bucket_id = 'avatars');

drop policy if exists "avatar owner update" on storage.objects;
create policy "avatar owner update" on storage.objects for update to authenticated
using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "market public read" on storage.objects;
create policy "market public read" on storage.objects for select using (bucket_id = 'market');

drop policy if exists "admin market write" on storage.objects;
create policy "admin market write" on storage.objects for insert to authenticated
with check (bucket_id = 'market' and is_admin());
