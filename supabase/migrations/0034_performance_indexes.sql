-- Phase B — pre-Step 8: the indexes the *actual* queries need, and nothing else.
--
-- ── Method ────────────────────────────────────────────────────────────────
-- 1. Every client data layer was read line by line: rides, shipping, safety,
--    wallet, school, market, orders/captain, docs, support, news, auth, feature
--    flags (`lib/features/**/data/*.dart`, `lib/core/config/feature_flags.dart`).
-- 2. Every RLS policy in 0002…0033 was read for `auth.uid() = <column>` and for
--    subqueries (`exists (select 1 from …)`).
-- 3. Every RPC body was read for its WHERE/JOIN columns: accept_offer,
--    captain_accept_request, advance_trip, complete_trip, cancel_request,
--    rider_confirm_delivery, rate_trip, monthly_report, wallet_report,
--    admin_overview, platform_report, news_feed, toggle_post_like,
--    place_market_order, validate_promo, accept_school_line, is_parent,
--    eligible_captains_for_ride.
-- 4. The index list of 0030 + 0033 was diffed against those queries; this file
--    only adds what is *not* already served.
--
-- ── Already covered by 0030 / 0033 (do not recreate) ──────────────────────
--   requests_status_created_idx      (status, created_at desc)          0030
--   offers_request_id_idx            (request_id)                       0030
--   notifications_user_unread_idx    (user_id, created_at desc) partial 0030
--   messages_order_created_perf_idx  (order_id, created_at)             0030
--   ratings_trip_idx                 (trip_id)                          0033
--   shipments_rider_idx              (rider_id, created_at desc)        0033
--   shipments_carrier_idx            (carrier_id, status)               0033
--   shipments_status_idx             (status, scheduled_at)             0033
--   shipment_checkpoints_shipment_idx(shipment_id, timestamp)           0033
--   shipment_checkpoints_status_key  unique (shipment_id, status)       0033
--
-- ── Naming ────────────────────────────────────────────────────────────────
-- This migration uses the requested `idx_<table>_<columns>` template. The 40+
-- older indexes keep their `<table>_<columns>_idx` names: renaming a live index
-- is a full rewrite, so the two styles coexist and the structured comment above
-- each new index is the source of truth.
--
-- ── Safety ────────────────────────────────────────────────────────────────
-- Every statement is `IF NOT EXISTS` (or guarded), nothing is dropped, and no
-- existing index is redefined. Re-running the file is a no-op.

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_trips_captain_accepted
-- Table: trips
-- Columns: (captain_id, accepted_at desc)
-- Type: Composite B-tree
-- Reason: the captain home reads the newest unfinished trip
--         `where captain_id = auth.uid() and completed_at is null
--          order by accepted_at desc limit 1`, and the captain trip list is
--         `order by accepted_at desc`. The existing trips_captain_idx is
--         (captain_id, created_at desc) — the wrong sort column, so Postgres
--         sorts the whole captain history on every open.
-- Source: lib/features/captain/data/captain_repository.dart:231-236,
--         lib/features/rider_orders/data/orders_repository.dart:207-209
-- Priority: CRITICAL
-- Impact: HIGH (every captain dashboard open + every trip list)
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists idx_trips_captain_accepted
  on public.trips (captain_id, accepted_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_trips_captain_completed
-- Table: trips
-- Columns: (captain_id, completed_at desc)
-- Type: Composite B-tree
-- Reason: three report paths filter one captain by completion range:
--         monthly_report(p_user, p_month) (`completed_at >= p_month and
--         < p_month + 1 month`), wallet_report(p_user, p_from, p_to), and
--         admin_overview's completed/cancelled counters.
-- Source: supabase/migrations/0003_business_logic.sql:234-244,
--         0018_wallet_manual_payments.sql:210-240,
--         0020_admin_dashboard.sql:18-27,
--         lib/features/wallet/data/wallet_repository.dart:54-66
-- Priority: CRITICAL
-- Impact: HIGH (wallet screen, monthly report, admin dashboard)
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists idx_trips_captain_completed
  on public.trips (captain_id, completed_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_ratings_to_user_created
-- Table: ratings
-- Columns: (to_user, created_at desc)
-- Type: Composite B-tree
-- Reason: the captain ratings archive reads `where to_user = auth.uid()
--         order by created_at desc limit 50`, and rate_trip() recomputes
--         avg(stars)/count(*) `where to_user = v_to` after every rating.
--         The unique (trip_id, from_user) cannot serve either.
-- Source: lib/features/captain/data/captain_repository.dart:250-253,
--         supabase/migrations/0006_offer_visibility_and_rpcs.sql:63-68
-- Priority: CRITICAL
-- Impact: HIGH (ratings archive + every rating submit)
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists idx_ratings_to_user_created
  on public.ratings (to_user, created_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_ratings_from_user
-- Table: ratings
-- Columns: (from_user)
-- Type: B-tree
-- Reason: RLS on ratings is `from_user = auth.uid() or to_user = auth.uid()
--         or is_admin() or exists(...)`. The `to_user` arm has the composite
--         above; without a `from_user` index the OR falls back to a seq scan
--         for the rider side. Also backs `on conflict (trip_id, from_user)`.
-- Source: supabase/migrations/0002_rls.sql:148-150,
--         0006_offer_visibility_and_rpcs.sql:59-61
-- Priority: IMPORTANT
-- Impact: MEDIUM (rider reading a rating; RLS check on every select)
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists idx_ratings_from_user
  on public.ratings (from_user);

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_complaints_from_user_created
-- Table: complaints
-- Columns: (from_user, created_at desc)
-- Type: Composite B-tree
-- Reason: the support screen lists `where from_user = <uid>
--         order by created_at desc`, and the RLS policy is
--         `from_user = auth.uid() or is_admin()`. 0001 only indexed
--         (status, created_at) — the admin queue — so the rider path seq-scans.
-- Source: lib/features/support/data/support_repository.dart:30-34,
--         supabase/migrations/0002_rls.sql:158-162
-- Priority: CRITICAL
-- Impact: MEDIUM (complaints are low-volume, but this is an RLS column)
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists idx_complaints_from_user_created
  on public.complaints (from_user, created_at desc);

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_market_orders_request
-- Table: market_orders
-- Columns: (request_id)
-- Type: B-tree
-- Reason: the delivery screen resolves the grocery order behind a request with
--         `where request_id = … maybeSingle()`. `request_id` is also a FK to
--         requests without an index, so every requests delete/update scans
--         market_orders.
-- Source: lib/features/rider_orders/data/orders_repository.dart:312-315,
--         supabase/migrations/0001_schema.sql:278-291
-- Priority: IMPORTANT
-- Impact: MEDIUM (deliveries screen + FK maintenance)
-- ═══════════════════════════════════════════════════════════════════════════
create index if not exists idx_market_orders_request
  on public.market_orders (request_id);

-- ═══════════════════════════════════════════════════════════════════════════
-- INDEX: idx_vehicles_captain_unique
-- Table: vehicles
-- Columns: (captain_id) UNIQUE
-- Type: Unique B-tree
-- Reason: not a speed index — a correctness one. `saveVehicle()` calls
--         `.upsert(..., onConflict: 'captain_id')`, which Postgres rejects
--         with 42P10 unless a unique constraint/index exists on that column.
--         0001 created only a *plain* `vehicles_captain_idx`, so saving a
--         vehicle fails on a real database today.
--         One vehicle per captain is the model used by every screen
--         (`vehicle()` uses `maybeSingle()`), so the uniqueness is intended.
--         Guarded: a database that already holds duplicate rows for one
--         captain skips the index and raises a warning instead of failing the
--         migration; clean the duplicates and re-run.
-- Source: lib/features/docs/data/documents_repository.dart:147-162,
--         lib/features/rides/data/supabase_ride_repository.dart:246-248
-- Priority: CRITICAL
-- Impact: HIGH (saving captain vehicle data is broken without it)
-- ═══════════════════════════════════════════════════════════════════════════
do $$
begin
  if exists (
    select 1
      from public.vehicles
     group by captain_id
    having count(*) > 1
  ) then
    raise warning
      'vehicles has captains with more than one row: idx_vehicles_captain_unique skipped. Merge the duplicates and re-run 0034.';
  else
    execute 'create unique index if not exists idx_vehicles_captain_unique on public.vehicles (captain_id)';
  end if;
end $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- Documented, deliberately NOT created
-- ═══════════════════════════════════════════════════════════════════════════
-- Redundant (already served by another index — kept, never dropped here):
--   messages_order_created_idx        duplicate of messages_order_created_perf_idx (0030)
--   offers_request_id_idx             prefix of offers_request_idx (request_id, status)
--   ratings_trip_idx                  prefix of the unique (trip_id, from_user)
--   notifications_user_idx            prefix of notifications_user_unread_idx
--   vehicles_captain_idx              superseded by idx_vehicles_captain_unique above
--
-- No client query today (left in place for admin/RPC/report paths):
--   requests_tier_idx        (tier, status)      — 0025; no code filters by tier
--   shipments_status_idx     (status, scheduled_at) — 0033; screening is client-side
--   offers_captain_idx       (captain_id, …)     — 0001; no screen lists a captain's offers
--   emergency_alerts_user_idx(user_id, …)        — 0024; SOS goes through an Edge Function
--   notifications_user_unread_idx (partial)      — 0030; no `read_at is null` filter yet
--
-- Considered and rejected (write cost > read win):
--   service_types (active, sort_order)        ~12 rows, read on every booking
--   documents (captain_id, created_at)        at most 7 rows per captain
--   school_subscriptions (captain_id, created_at desc)
--                                             (captain_id, status) already narrows the set
--   market_products (category_id, active, name)
--                                             (category_id, active) + small sort per category
--   promo_codes (upper(code))                 handful of rows, validated once per checkout
--   trips (accepted_at desc) alone            the RLS parent lookup scans trips; the
--                                             captain path is covered by the composite
--
-- ═══════════════════════════════════════════════════════════════════════════
-- Verification: run after the migration
-- ═══════════════════════════════════════════════════════════════════════════
select tablename, indexname, indexdef
  from pg_indexes
 where schemaname = 'public'
   and indexname in (
     'idx_trips_captain_accepted',
     'idx_trips_captain_completed',
     'idx_ratings_to_user_created',
     'idx_ratings_from_user',
     'idx_complaints_from_user_created',
     'idx_market_orders_request',
     'idx_vehicles_captain_unique'
   )
 order by tablename, indexname;
