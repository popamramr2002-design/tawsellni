-- 20270249_the_last_three_differences.sql
--
-- The three differences the fingerprint baseline was still tolerating. A
-- baseline with three entries becomes a baseline with thirty, because the next
-- person reads that tolerating a difference is normal. This empties it.
--
-- 1. `kitchen_links` gave a signed-in user INSERT, UPDATE, DELETE, TRUNCATE,
--    REFERENCES and TRIGGER on the links between kitchens and what they point
--    at. Production gives authenticated SELECT and MAINTAIN, and nothing else.
--    Revoked down to exactly that pair: the read is needed, the write is not.
--
-- 2. `shipments_v` gave authenticated MAINTAIN on top of the SELECT production
--    grants. Revoked, leaving the SELECT.
--
-- 3. `app_settings_history.app_settings_history_public_read` let anyone, signed
--    in or not, read every past value of every setting the admin has ever
--    changed - the record of what he decided and when he changed his mind, and
--    not a customer-facing fact. Production has no such policy. Dropped.
--
-- On production this is a no-op by construction: production never had any of
-- the three.
--
-- The sentence that belongs here, because this is where the next person will be
-- standing when they add a file:
--
--   A migration dropped into `supabase/migrations/` that nobody adds to
--   `replay_order.txt` is never run and never reported missing. The replay stays
--   green while a fresh database comes up without it, and the file count in the
--   report goes up by nothing. If you add a migration, name it there in the same
--   commit, and check that the replay's own report prints its filename.

revoke insert, update, delete, truncate, references, trigger
  on public.kitchen_links from authenticated;

revoke maintain on public.shipments_v from authenticated;

drop policy if exists app_settings_history_public_read on public.app_settings_history;
