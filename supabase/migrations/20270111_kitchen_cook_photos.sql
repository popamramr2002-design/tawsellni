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
-- first `create policy` below references `public.is_kitchen_member(uuid)`, which
-- 20270110 creates, and PostgreSQL resolves a policy expression when the policy
-- is created. Without 20270110 the statement stops on
-- `function public.is_kitchen_member(uuid) does not exist` and nothing is
-- written. That is the guard, and it is the reason this file does not define
-- the function itself.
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
-- It lives in 20270110, next to the table it reads, and is defined exactly once.
-- This file used to carry its own copy; two copies of one predicate is the same
-- failure this migration chain has already produced twice, so the copy is gone
-- and 20270111 is policies only.
--
-- One known cost of the uuid signature: a hand-written object path under
-- `kitchens/not-a-uuid/…` raises `invalid input syntax for type uuid` instead of
-- being denied, because the policy casts the segment before the function runs.
-- That is a failed request for the caller who sent it, not a leak and not
-- something another person can trigger; the app only ever writes a real kitchen
-- id. Recorded here so nobody rediscovers it as a mystery 400.

drop policy if exists "a cook uploads her own kitchen photos" on storage.objects;
create policy "a cook uploads her own kitchen photos" on storage.objects for insert
to authenticated
with check (
  bucket_id = 'kitchen-photos'
  and (storage.foldername(name))[1] = 'kitchens'
  and public.is_kitchen_member(((storage.foldername(name))[2])::uuid)
);

-- Replacing a photo means removing the old object, so delete is the same rule.
drop policy if exists "a cook removes her own kitchen photos" on storage.objects;
create policy "a cook removes her own kitchen photos" on storage.objects for delete
to authenticated
using (
  bucket_id = 'kitchen-photos'
  and (storage.foldername(name))[1] = 'kitchens'
  and public.is_kitchen_member(((storage.foldername(name))[2])::uuid)
);
