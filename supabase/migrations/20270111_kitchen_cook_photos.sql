-- ═══════════════════════════════════════════════════════════════════════════
-- 20270111_kitchen_cook_photos.sql — a cook may upload her own dish photos
-- ═══════════════════════════════════════════════════════════════════════════
-- ██ BLOCKED — DO NOT APPLY THIS FILE ON ITS OWN ██
--
-- It reads `public.kitchen_members`, and THAT TABLE DOES NOT EXIST in
-- production myptlgscewojxsisulwt or anywhere on main. It is created by
-- 20270110_kitchen_cook_scoping.sql, on the cook branch, which is not applied.
--
--   20270110  (creates kitchen_members)   →   20270111  (this file)
--
-- Applying this file first does not fail silently and does not half-apply: the
-- `create function public.is_kitchen_member(text)` below is a SQL function, so
-- PostgreSQL resolves its body when the function is created and the whole
-- transaction aborts on `relation "public.kitchen_members" does not exist`
-- before any policy is touched. That is deliberate — it is the guard that makes
-- the order impossible to get wrong. Do not "fix" it by making the function
-- plpgsql, which would move the failure to the first cook who tries to upload.
--
-- Nothing in the rider app, the captain app or the admin panel depends on this
-- file: a cook has no screen of her own yet, and the operator uploads kitchen
-- photos through the admin policy in 20270107.
--
-- 20270107 opened the `kitchen-photos` bucket to two writers: anyone attaching a
-- photo to an application (folder `applications/`) and an admin. A cook editing
-- her menu is neither, so her upload was refused by the bucket even though the
-- dish row itself was hers to write.
--
-- The path carries the scope, the way the application folder already does:
--
--     kitchens/<kitchen_id>/<random>.<ext>
--
-- and the policy reads the kitchen id out of the path and checks it against
-- `kitchen_members`. So a cook can write under her own kitchen and nowhere else,
-- and she cannot aim an upload at another kitchen by editing a form field — the
-- path is what the policy reads.
--
-- The file name stays random for the same reason it does on the application
-- form: the bucket is public to read, and a photo called `sanaa-kitchen.jpg`
-- would carry her name into a URL that ends up on a customer's screen.
--
-- ── Why a definer function and not an inline exists() ─────────────────────
-- The obvious policy spells the check out inline: `exists (select 1 from
-- public.kitchen_members m where m.user_id = auth.uid() and ...)`. That runs as
-- the caller, so the storage policy silently inherits `kitchen_members`' SELECT
-- policy as a second dependency: the day that policy is tightened — a
-- reasonable thing to do — a cook's upload stops working with no error anywhere
-- except a dead button on a screen nobody is watching. A storage policy should
-- depend on a fact, not on another table's policy.
--
-- The function takes ONLY the kitchen id. That is the whole safety of the
-- pattern: it reads the caller from `auth.uid()` itself. A signature like
-- `is_kitchen_member(user_id, kitchen_id)` would be a hole, because the caller
-- supplies user_id and the definer would believe it.
--
-- It takes the id as TEXT and compares `m.kitchen_id::text`, never casting the
-- caller's string to uuid. `is_kitchen_member(((foldername(name))[2])::uuid)`
-- raises `invalid input syntax for type uuid` — a failed request, not a denial —
-- the moment anyone writes an object under `kitchens/not-a-uuid/…`. A policy
-- should answer no, not throw. Comparing text makes a malformed segment simply
-- false, and PostgreSQL renders a uuid in exactly the lowercase canonical form
-- the path carries.

create or replace function public.is_kitchen_member(p_kitchen_id text)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
      from public.kitchen_members m
     where m.user_id = auth.uid()
       and m.kitchen_id::text = lower(btrim(p_kitchen_id))
  );
$$;

comment on function public.is_kitchen_member(text) is
  'True when the caller is a member of this kitchen. SECURITY DEFINER so a storage policy can ask the question without depending on kitchen_members'' RLS policy; takes only the kitchen id and reads the caller from auth.uid(), never from an argument. Takes text and compares m.kitchen_id::text so a malformed path segment is false instead of an error.';

revoke all on function public.is_kitchen_member(text) from public, anon;
grant execute on function public.is_kitchen_member(text) to authenticated;

drop policy if exists "a cook uploads her own kitchen photos" on storage.objects;
create policy "a cook uploads her own kitchen photos" on storage.objects for insert
to authenticated
with check (
  bucket_id = 'kitchen-photos'
  and (storage.foldername(name))[1] = 'kitchens'
  and public.is_kitchen_member((storage.foldername(name))[2])
);

-- Replacing a photo means removing the old object, so delete is the same rule.
drop policy if exists "a cook removes her own kitchen photos" on storage.objects;
create policy "a cook removes her own kitchen photos" on storage.objects for delete
to authenticated
using (
  bucket_id = 'kitchen-photos'
  and (storage.foldername(name))[1] = 'kitchens'
  and public.is_kitchen_member((storage.foldername(name))[2])
);
