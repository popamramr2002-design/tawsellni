-- Service artwork: the admin can upload again.
--
-- What production showed: an admin whose is_admin() returns true got
--   400 {"statusCode":"403","error":"Unauthorized",
--        "message":"new row violates row-level security policy","code":"AccessDenied"}
-- on the panel's own «رفع صورة» button in the artwork dialog, so no service
-- photo could be put in the app at all.
--
-- What the database actually held before this file ran: the insert, update and
-- delete policies from 0013_service_art.sql were present, permissive and
-- `to authenticated`; there was no RESTRICTIVE policy on storage.objects at
-- all; and a plain INSERT by an authenticated admin already passed, checked as
-- both admin users. What the bucket did not have was any SELECT policy. The
-- panel uploads with `upsert: true`, and an upsert has to read the row it
-- would conflict with, so the write is refused before the insert rule is ever
-- reached.
--
-- This file therefore drops every policy on storage.objects that names this
-- bucket, whatever it is called and whoever wrote it, and recreates the four
-- the bucket needs, the read among them.
--
-- The size ceiling stays at 15 MB: 20270320 raised this bucket to that limit
-- and the copy of this file that arrived carried the older 2 MB value.
--
-- Safe to re-run.

-- ---------- 1. the bucket itself ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('service-art', 'service-art', true, 15728640, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = true,
      file_size_limit = 15728640,
      allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];

-- ---------- 2. clear whatever is deciding writes today ----------
do $$
declare
  pol record;
begin
  for pol in
    select p.polname
      from pg_policy p
      join pg_class c on c.oid = p.polrelid
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'storage'
       and c.relname = 'objects'
       and (
         pg_get_expr(p.polqual, p.polrelid) like '%service-art%'
         or pg_get_expr(p.polwithcheck, p.polrelid) like '%service-art%'
       )
  loop
    execute format('drop policy %I on storage.objects', pol.polname);
  end loop;
end
$$;

-- ---------- 3. the four policies the bucket needs ----------
-- Anyone, signed in or not, reads the artwork: the app shows it to riders.
create policy "service art public read" on storage.objects for select
  using (bucket_id = 'service-art');

-- Only an admin writes it, and is_admin() already carries the 2FA window.
create policy "admin service art insert" on storage.objects for insert
  to authenticated
  with check (bucket_id = 'service-art' and is_admin());

create policy "admin service art update" on storage.objects for update
  to authenticated
  using (bucket_id = 'service-art' and is_admin())
  with check (bucket_id = 'service-art' and is_admin());

create policy "admin service art delete" on storage.objects for delete
  to authenticated
  using (bucket_id = 'service-art' and is_admin());
