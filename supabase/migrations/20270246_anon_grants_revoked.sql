-- 20270246_anon_grants_revoked.sql
--
-- The record hands `anon` more than production ever did.
--
-- A database rebuilt from supabase/migrations gives an unauthenticated caller
-- SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER on
-- `kitchen_ratings`, `kitchen_links`, `shipments_v` and `user_addresses`.
-- TRUNCATE on a ratings table, from a role that never signed in. Production has
-- none of it: there, `anon` holds exactly one privilege on these four relations,
-- SELECT on `user_addresses`, which the guest address flow needs.
--
-- This is a revocation, and it is safe to apply to production precisely because
-- production does not have those grants: it is a no-op there and a fix everywhere
-- the repository is the truth. Production is safe today and the record is not,
-- which means the next person who rebuilds a database from this repo opens a
-- hole nobody put there on purpose. That is the whole argument for fixing the
-- record rather than baselining it.
--
-- Only `anon` is touched. `authenticated` holds the broad grants in production
-- too, and row level security is what constrains it; changing that here would be
-- a different decision, taken with the policies in front of us.

revoke all on public.kitchen_ratings from anon;
revoke all on public.kitchen_links from anon;
revoke all on public.shipments_v from anon;
revoke all on public.user_addresses from anon;

-- The one anon privilege production does have, restored so the two agree.
grant select on public.user_addresses to anon;
