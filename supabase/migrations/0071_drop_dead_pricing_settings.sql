-- ═══════════════════════════════════════════════════════════════════════════
-- 0073— Drop the pricing rows nothing reads
-- ═══════════════════════════════════════════════════════════════════════════
--
-- `app_settings` collected a few pricing keys over the redesign that no code
-- path reads any more. Proof, from the code, not from memory:
--
--   key            read by                    written by
--   -------------  -------------------------  --------------------------------
--   pricing_rules  rides only                 admin/app/pricing/page.tsx:277
--                  lib/features/rides/data/pricing_repository.dart:31-49
--                  (NOT the delivery price — PricingEngine never reads it)
--   pricing        nothing                     nothing (no commit in the repo
--                                              ever wrote it; admin/docs/
--                                              ADMIN_REDESIGN.md:73 still
--                                              describes it as if it existed)
--   commission     nothing                     nothing (the live commission comes
--                                              from the company_commission_rate()
--                                              RPC, 0001/0003)
--   service_fee    nothing                     nothing (the service fee is a
--                                              constant in the app: 3 EGP in
--                                              ride_pricing.dart:46, 5 EGP in
--                                              ship_pricing.dart:51)
--
-- `pricing_rules` MUST stay: the rides screens read it
-- (pricing_repository.dart:31-49 → RidePricingCalculator.quote).
--
-- Run step 1 first and read the output. If it shows keys other than the three
-- below, stop and check them before deleting anything — this file only ever
-- removes the three keys it can prove are dead, so it is a no-op when they are
-- not there.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. what is actually in the table (read-only) ────────────────────────────
select key, value, updated_at, updated_by
  from public.app_settings
 where key in ('pricing', 'commission', 'service_fee', 'pricing_rules')
 order by key;

-- ── 2. remove only the rows with no reader ─────────────────────────────────
-- `returning` prints exactly what went; an empty result means nothing matched.
delete from public.app_settings
 where key in ('pricing', 'commission', 'service_fee')
returning key, value;

-- ── 3. after ───────────────────────────────────────────────────────────────
-- The dashboard's pricing page still works: it reads and writes `pricing_rules`
-- and the fares in `service_types`, both untouched.
--
-- Left alone on purpose: `pricing_rules.cancellation_fee` and
-- `pricing_rules.waiting_fee` are parsed (pricing_rules.dart:95-96) but never
-- applied anywhere. Deleting the two JSON fields would be undone by the next
-- save of admin/app/pricing/page.tsx (its DEFAULT_RULES still contains them);
-- the honest fix is to drop them from that form, which is a dashboard change,
-- not a data cleanup.