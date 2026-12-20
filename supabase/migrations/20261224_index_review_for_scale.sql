-- Index review for 1000 concurrent users
-- ─────────────────────────────────────────────────────────────────────────────
-- Adds indexes that are missing for the load-test query paths and the RLS
-- subqueries that run on every SELECT/UPDATE. Every statement uses
-- `IF NOT EXISTS` so re-running is a no-op.
--
-- Verified against production pg_indexes before writing: the following indexes
-- already existed and are NOT recreated here:
--   requests: requests_status_created_idx (status, created_at desc)
--   requests: requests_status_idx (status, scheduled_at)
--   captain_profiles: captain_active_idx (active, docs_verified)
--   notifications: notifications_user_idx (user_id, created_at desc)
--   notifications: notifications_user_unread_idx (partial read_at IS NULL)
--   services: services_active_idx (active)
--   trips: idx_trips_captain_accepted, idx_trips_captain_completed
--   offers: offers_request_idx (request_id, status), offers_captain_idx
--
-- Missing (created below):
--   governorates had no index on active
--   offers had no index leading with status

-- ── governorates ─────────────────────────────────────────────────────────────
-- Home/booking screens query `governorates?active=eq.true` on every load.
-- Previously only governorates_code_key and governorates_pkey existed, so every
-- load did a seq scan.
create index if not exists idx_governorates_active
  on public.governorates (active)
  where active = true;

-- ── offers ───────────────────────────────────────────────────────────────────
-- Captains poll `offers?status=eq.pending` every 3 s. Existing indexes lead
-- with request_id/captain_id; none leads with status, so the poll seq-scanned.
create index if not exists idx_offers_status_created
  on public.offers (status, created_at desc);
