-- ═══════════════════════════════════════════════════════════════════════════
-- 20270115_storage_listing.sql — a public bucket does not need a select policy
-- ═══════════════════════════════════════════════════════════════════════════
-- Six buckets carried `create policy ... for select using (bucket_id = '…')`
-- and nothing else. That policy grants no read of any object a visitor could
-- not already fetch: a public bucket serves every object through
-- /storage/v1/object/public/… with no policy involved. What the policy does
-- grant is LISTING — the ability to enumerate names, sizes and mime types of
-- everything in the bucket. Measured before this change: as anon,
-- service-images returned 2 rows and school-logos 1; the other four returned 0
-- only because they hold nothing yet, which is the same hole with nothing
-- behind it.
--
-- The buckets stay public: object URLs keep working exactly as they did.
-- `kitchen-photos` never had this policy and is untouched.
-- ═══════════════════════════════════════════════════════════════════════════

drop policy if exists "avatar public read"        on storage.objects;
drop policy if exists "market public read"        on storage.objects;
drop policy if exists "school logos public read"  on storage.objects;
drop policy if exists "service art public read"   on storage.objects;
drop policy if exists "service images public read" on storage.objects;
drop policy if exists "vehicle images public read" on storage.objects;
