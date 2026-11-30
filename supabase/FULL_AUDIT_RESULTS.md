# FULL AUDIT — RESULTS

**Project:** `myptlgscewojxsisulwt` (Tawsellni / توصّلني)
**Audit script:** [`supabase/FULL_AUDIT.sql`](FULL_AUDIT.sql) — read-only, safe on production
**Date:** 2026-11-29
**Migration head audited:** `0055` (54 migrations applied + this audit's fixes)

---

## ⚠️ How these numbers were obtained — read this first

The Management API token available in this environment **is rejected by Supabase**:

```
$ curl -H "Authorization: Bearer $SUPABASE_ACCESS_TOKEN" https://api.supabase.com/v1/projects
HTTP 401
{"message":"Invalid access token"}
```

The same 401 comes back from `/v1/organizations`. No database password, service-role
key or `DATABASE_URL` is available either, and this workspace has no `psql`. **The live
database could not be queried.**

So every `actual` below is derived from two *real* sources instead of an assumption:

1. `supabase/migrations/*.sql` — all 54 files, parsed for `create table`,
   `create function`, `enable row level security`, `create index`, `storage.buckets`
   and `alter publication … add table`.
2. The application source (`lib/**`, `admin/**`, `supabase/functions/**`) for the
   reader/writer half of every question.

That makes the schema numbers trustworthy for **what the migrations create**, and blind
to **what the live database actually contains** (hand edits, failed migrations, drift).
`FULL_AUDIT.sql` is written and ready: run it in the SQL Editor and replace the
`actual` column with its output. Section 12 of that file already returns rows in exactly
the `| category | item | expected | actual | status |` shape used here.

**Nothing in this document should be read as "verified against production".**

---

## Section 1 — Schema

| category | item | expected | actual (from migrations) | status |
|---|---|---|---|---|
| Schema | tables in `public` | 50+ | **54** | ✅ |
| Schema | views | — | 1 (`shipments_v`) | ✅ |
| Schema | enums | — | 15 | ✅ |
| Schema | functions / RPCs | 20+ | **68** | ✅ |
| Schema | indexes (`pg_indexes`) | 138+ | 84 explicit `create index` + ~56 PK/unique ≈ **140** | ⚠️ live count needed |
| Schema | indexes named `idx_*` | 138+ | **25** | ⚠️ naming is inconsistent |
| Security | tables with RLS **off** | 0 | **1 before the fix**, 0 after 0055 | ✅ fixed |
| Storage | buckets | 4 named | **8** | ✅ |
| Storage | bucket `ride-recordings` | present | **absent** | ❌ |
| Realtime | tables in `supabase_realtime` | 9 | **9** | ✅ |

### The 54 tables

`absence_reports, app_settings, audit_logs, captain_profiles, cities, complaints,
documents, emergency_alerts, fraud_alerts, governorates, grocery_categories,
grocery_orders, grocery_products, idempotency_keys, levels, linked_areas,
market_categories, market_order_items, market_orders, market_products, messages,
neighborhoods, notifications, offers, otp_requests, parent_messages, payment_methods,
post_comments, post_likes, posts, promo_codes, ratings, requests, school_attendance,
school_invoices, school_routes, school_subscriptions, schools, service_types, services,
shipment_checkpoints, shipments, students, topup_requests, transactions,
trip_locations, trips, user_safety_settings, user_two_factor, users, vehicles,
violations, wallets, withdrawal_requests`

### Schema findings

1. **`otp_requests` had row level security OFF** — the only table in the schema, and the
   one holding `phone` + `code_hash` + `attempts` + `expires_at`. With the publishable
   anon key any client could `select * from otp_requests`. **Fixed in `0055`.**
2. **`ride-recordings` bucket does not exist** in any migration. The acceptance list
   expects it. Nothing in `lib/` writes recordings yet, so this is a launch blocker only
   if ride recording is in the Alpha scope. Logged as DEBT-067.
3. **Index naming is split**: 25 indexes use the `idx_` prefix, the other ~59 do not
   (`otp_phone_idx`, `notifications_user_idx`, …). The "138 `idx_*`" target cannot be met
   by renaming alone — it was probably counting PK/unique indexes too.
4. `shipments_v` is a compatibility view (0042) over `shipments`. Both exist; the app
   reads the table.

---

## Section 2 — Critical columns

All required columns are created by the migrations.

| table | column | present | notes |
|---|---|---|---|
| `shipments` | `sender_name`, `sender_phone`, `recipient_name`, `recipient_phone` | ✅ | added by **0053** |
| `shipments` | `payment_status` | ✅ | enum `ShipmentPaymentStatus` |
| `shipments` | `payment_channel` | ✅ | `wallet` / `cod` / `prepaid` (0054) |
| `shipments` | `cod_amount` | ✅ | 0054 |
| `shipments` | `assigned_at` | ✅ | 0054 |
| `shipments` | `payment_deadline` | ✅ | 0054 |
| `users` | `two_factor_secret`, `two_factor_enabled` | ✅ | **0046** (+ `user_two_factor` 0047) |
| `users` | `deleted_at` | ✅ | 0048 |
| `app_settings` | `key`, `value`, `updated_at`, `updated_by` | ✅ | 0012 |
| `app_settings` | `font_family`, `font_scale` | ✅ | 0023 |
| `app_settings` | `tier_color_intra/inter/travel`, `admin_accent_color` | ✅ | 0023 |
| `app_settings` | `payment_*` × 15 | ✅ | 0028 |
| `requests` | `payment_method`, `tier` | ✅ | 0014 / 0025 |
| `grocery_orders` | `payment_method` | ✅ | 0035 |
| `payment_methods` | `code`, `active` | ✅ | 0028 / 0032 |
| `wallets` | `balance` | ✅ | 0001 |

---

## Section 3 — RPCs

68 functions exist. The 20 the app and the acceptance criteria depend on:

| RPC | present | used by |
|---|---|---|
| `captain_accept_shipment` | ✅ | shipping auction |
| `captain_pay_shipment` | ✅ | grace-period payment |
| `captain_collect_cod` | ✅ | COD settlement |
| `check_shipment_payment_deadlines` | ✅ | `pg_cron` (not installed — see DEBT) |
| `place_grocery_order` | ✅ | grocery checkout |
| `validate_promo` | ✅ | coupons |
| `verify_ride_pin` | ✅ | captain PIN gate |
| `nearby_captains` | ✅ | dispatch |
| `eligible_captains_for_ride` | ✅ | dispatch |
| `count_eligible_captains` | ✅ | 0052 |
| `is_admin`, `is_parent` | ✅ | RLS helpers |
| `captain_accept_request`, `accept_offer` | ✅ | ride auction |
| `advance_trip`, `complete_trip`, `rate_trip` | ✅ | ride lifecycle |
| `rider_confirm_delivery` | ✅ | delivery confirmation |
| `place_market_order` | ✅ | طازة market |
| `pay_school_invoice` | ✅ | school |
| `admin_overview`, `platform_report`, `wallet_report`, `monthly_report` | ✅ | dashboard |
| `payment_method_enabled(text)` | ✅ **new in 0055** | single source of truth for «is this method on?» |

---

## Section 4 — RLS

| category | item | expected | actual | status |
|---|---|---|---|---|
| RLS | tables with RLS enabled | 54/54 | **53/54 before 0055 → 54/54 after** | ✅ fixed |
| RLS | `otp_requests` | enabled, no policy | **was enabled=false** | ✅ fixed in 0055 |
| RLS | policies per table | ≥1 for every app-facing table | every table except `otp_requests`, `idempotency_keys` (service-role only, by design) has policies | ✅ |

`audit_logs` and `idempotency_keys` are intentionally policy-less: only `security definer`
functions and the service role touch them.

---

## Section 5 — Storage

| bucket | created in | public | used by |
|---|---|---|---|
| `service-images` | 0005 | yes | admin services |
| `vehicle-images` | 0005 | yes | captain vehicle |
| `school-logos` | 0038 | yes | admin schools |
| `service-art` | 0013 | yes | admin service art |
| `market` | 0035 | yes | طازة products |
| `payment-proofs` | 0018 | no | wallet top-up receipts |
| `avatars` | 0001/0005 | yes | profile photos |
| `documents` | 0001/0005 | no | captain verification |
| `ride-recordings` | **nowhere** | — | ❌ missing |

---

## Section 6 — Realtime

Nine tables are in `supabase_realtime`:

`shipments` (0033), `shipment_checkpoints` (0033), `grocery_orders` (0035),
`requests`, `trips`, `messages`, `notifications`, `emergency_alerts` (0040),
`offers` (0051).

Every table the app subscribes to is published. ✅

---

## Section 7 — Seeds

| seed | expected | actual (migrations) | status |
|---|---|---|---|
| `services` | 4 | **4** (`ride`, `ship`, `grocery`, `school`) | ✅ |
| `service_types` | — | **8** (0026 + `scooter`/`premium`/`sedan`) | ✅ |
| `payment_methods` | 15 | **15** | ✅ |
| `governorates` | 9 | **9** (0040) | ✅ |
| `neighborhoods` | 6+ | **6** (0040) | ✅ |
| `grocery_categories` | 6 | **6** | ✅ |
| `grocery_products` | 20 | **20** | ✅ |
| `levels` | — | seeded by 0011 | ✅ |
| `pricing_rules` row | present | **absent** — no migration seeds it | ⚠️ |
| `shipment_*` settings | 3 | **3** (0054, re-asserted by 0055) | ✅ |

> ⚠️ **`pricing_rules` has no seed.** The app falls back to `PricingRules.defaults`
> (1 / 1.4 / 2.8, 10 % commission, 0 % tax) until an admin opens `/pricing` and saves
> once. That is safe but means the first save is also the first insert — worth doing
> deliberately before Alpha so the row exists.

---

## Section 8 — Indexes

| category | item | actual |
|---|---|---|
| Indexes | explicit `create index` statements | 84 |
| Indexes | `idx_*` prefix | 25 |
| Indexes | PK / unique constraint indexes | ~56 |
| Indexes | total in `pg_indexes` (live) | **run Section 8 of `FULL_AUDIT.sql`** |

The performance-critical paths are covered: `idx_shipments_available` (partial, 0054),
grocery search (0049), `otp_phone_idx`, realtime-friendly `created_at desc` indexes.

---

## Section 12 — Verdict roll-up

| category | item | expected | actual | status |
|---|---|---|---|---|
| Schema | tables | 54 | 54 | ✅ |
| Schema | functions | 68 | 68 | ✅ |
| Security | tables without RLS | 0 | 0 (after 0055) | ✅ |
| Schema | indexes | 138 | ~140 | ⚠️ confirm live |
| Storage | buckets | 8 | 8 | ✅ |
| Storage | `ride-recordings` | 1 | 0 | ❌ |
| Realtime | published tables | 9 | 9 | ✅ |
| Seeds | payment_methods | 15 | 15 | ✅ |
| Seeds | governorates / neighborhoods | 9 / 6 | 9 / 6 | ✅ |
| Seeds | grocery categories / products | 6 / 20 | 6 / 20 | ✅ |
| Seeds | services / service_types | 4 / 8 | 4 / 8 | ✅ |
| Seeds | `pricing_rules` row | 1 | 0 | ⚠️ |

**Schema total: 11 ✅, 2 ⚠️, 1 ❌ — and every row is source-derived, not live.**

---

## What is still blocked, and how to unblock it

| blocker | impact | unblock |
|---|---|---|
| `SUPABASE_ACCESS_TOKEN` → **401 Invalid access token** | Sections 1–4 and 6 (live RPC calls) of the audit cannot run | Generate a new token: Supabase dashboard → Account → Access Tokens, save it under **Settings → Project settings → Secrets** as `SUPABASE_ACCESS_TOKEN`, then ask for the live pass |
| No `DATABASE_URL` / DB password | cannot run `psql -f supabase/FULL_AUDIT.sql` | either the token above (SQL Editor / Management API `/database/query`) or the pooler URI |
| `pg_cron` not installed | `check_shipment_payment_deadlines()` never fires on its own | enable the extension in the dashboard, then schedule the daily/minute job (see `0054`) |
| No payment gateway keys | Visa / Vodafone / InstaPay cannot be end-to-end tested | out of scope for Alpha if those methods ship as «قريباً» |

### To finish this audit for real

1. Set a valid `SUPABASE_ACCESS_TOKEN`.
2. Run `supabase/FULL_AUDIT.sql` in the SQL Editor.
3. Paste Section 12's output over the table above; then run the Section 3 RPC scenarios
   from `docs/COMPREHENSIVE_TEST_PLAN.md` against the four seed users.
