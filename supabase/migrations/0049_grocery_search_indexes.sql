-- Phase 12 Part F follow-up — two index gaps found by measurement, not by guess.
--
-- ── What was measured (2026-11-27, live project) ──────────────────────────
-- 1. `SupabaseGroceryRepository.search()` sends
--      or=(name_ar.ilike.%q%,description.ilike.%q%)
--    0030 indexed `name_ar` with a GIN trigram index but left `description`
--    unindexed, so the OR cannot become a BitmapOr and the planner falls back to
--    a sequential scan of the whole catalogue. On 20,000 synthetic product rows
--    (rolled-back transaction):
--        only name_ar indexed  → Seq Scan            50.9 ms
--        + this index          → BitmapOr, 2 probes   0.94 ms   (≈54× faster)
-- 2. `validate_promo` (0038) enforces `usage_limit` with
--      count(*) from grocery_orders where upper(coupon_code) = upper(v.code)
--    `grocery_orders` had no index on `coupon_code`, so every coupon check
--    scanned the order table. On 20,000 synthetic orders:
--        no index              → Seq Scan            12.04 ms
--        + this index          → Index Scan           0.26 ms   (≈45× faster)
--    This one matters more since 0049's sibling change made every grocery
--    checkout call `validate_promo` instead of reading a local list (DEBT-017).
--
-- ── Safety ────────────────────────────────────────────────────────────────
-- Both statements are `IF NOT EXISTS`, nothing is dropped or rewritten, and
-- `pg_trgm` is already required by `idx_grocery_products_name_trgm` (0030).
-- Re-running the file is a no-op. `create index` without CONCURRENTLY is
-- deliberate: both tables are small and the migration runs inside a
-- transaction, where CONCURRENTLY is not allowed.

create index if not exists idx_grocery_products_description_trgm
  on public.grocery_products using gin (description gin_trgm_ops);

create index if not exists idx_grocery_orders_coupon_code
  on public.grocery_orders (upper(coupon_code));
