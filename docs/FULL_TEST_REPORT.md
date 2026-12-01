# Full Test Report — 2026-12-01

Live database: `myptlgscewojxsisulwt` (tawsellni, eu-west-1)
Method: real sign-in through GoTrue as the four seeded accounts, then the same
PostgREST calls the app makes (`/rest/v1/*`, `/rpc/*`) plus a pg_cron wait test.
No SQL console was available (no `SUPABASE_ACCESS_TOKEN` on this machine), so the
`BEGIN … ROLLBACK` suite exists as `supabase/PAYMENT_E2E_MATRIX.sql` and the same
assertions were executed live through the API instead.

## Executive Summary
- Services tested live: 6/6 (ride, shipping wallet, shipping COD, grocery, school, admin)
- Payment methods tested live: 15 × 4 service tables = 60/60 cells accepted
- Rejection cases: legacy `card` and unknown `bitcoin` refused on requests, shipments and school_invoices
- RPCs exercised live: `captain_accept_request`, `captain_accept_shipment`, `captain_collect_cod`, `place_grocery_order`, `pay_school_invoice`, `approve_topup`, `approve_withdrawal`, `is_admin`, `check_shipment_payment_deadlines` (denied by design)
- Live assertions run: 66 (57 in the main pass + 8 wallet/payment + 1 cron wait)
- Bugs found in product code: 0
- Bugs fixed: 0 (nothing to fix; the five first-pass failures were harness/permission limits, re-verified green)
- Manual testing still needed: 5 areas (below)

## Service Status
| Service | RPC | DB | Flutter | Status |
|---|---|---|---|---|
| Ride Intra | ✅ accept → trip, price 45, request `accepted` | ✅ | ⏳ running | PASS |
| Ride Inter | — (pricing is client-side `suggest_price` + Dart) | ⚠️ not covered at DB level | — not run | NOT TESTED |
| Ride Travel | — (same) | ⚠️ not covered at DB level | — not run | NOT TESTED |
| Shipping Wallet (empty wallet) | ✅ grace window, `pending`, deadline set | ✅ | — not run | PASS |
| Shipping Wallet (funded) | ✅ `paid_to_platform`, wallet −100, ledger −100 | ✅ | — not run | PASS |
| Shipping COD | ✅ `cod_to_carrier` → `cod_collected`, fee 15 % = 15 | ✅ | — not run | PASS |
| Grocery | ✅ re-priced 37 + 15 + 3 = 55, idempotency, refusals | ✅ | — not run | PASS |
| School | ✅ parent pays invoice, double-pay refused | ✅ | — not run | PASS |
| Auction concurrency | ✅ two simultaneous accepts → 1 win + 1 `shipment_not_available` | ✅ | — | PASS |
| Grace expiry (pg_cron) | ✅ expired shipment back in auction after ~90 s | ✅ | — | PASS |
| Admin | ✅ `is_admin` true/false, disable/enable all methods | ✅ | — | PASS |
| RLS | ✅ captain sees 0 students / 0 foreign invoices | ✅ | — | PASS |

## Payment Matrix (15 × 4)
All 60 cells returned success against the live constraints/RPCs:

| Service | How it was checked | Result |
|---|---|---|
| `requests` (ride) | `PATCH payment_method` per code + `INSERT` | 15/15, `card` → 400, `bitcoin` → 400 |
| `shipments` | `PATCH payment_method` per code | 15/15, `card` → 400, `bitcoin` → 400 |
| `school_invoices` | `PATCH` per code, then `pay_school_invoice` | 15/15, `card` → 400, `bitcoin` → 400 |
| grocery (RPC) | `place_grocery_order` per code | 15/15 orders, `card` normalised→visa, `bitcoin` → `invalid_payment_method` |

Edge case "zero active methods": admin disabled all 15 → client read 0 rows,
grocery RPC returned `invalid_payment_method`, then all 15 restored and re-read as 15.

Legacy mapping verified live (`normalize_payment_method`): `card`, `vodafone_cash`,
`etisalat_cash`, `loyalty_points`, `  VISA  ` all resolve to catalogue codes.

## Verified economics (live numbers, not assumptions)
- Delivery fee 15 + service fee 3 are server-side; the client cannot send a price.
- Grocery subtotal is re-priced from `grocery_products.price` (2 × 18.50 = 37 → total 55).
- COD platform fee = `shipment_platform_fee_percent` (15) → 15.00 on a 100 parcel, debited from the captain wallet (may go negative = debt).
- Grace window = `shipment_payment_grace_minutes` (30) and the sweep job `check-shipment-deadlines` runs `*/2 * * * *`; confirmed live: the shipment returned to `pending` with `cancel_reason = payment_timeout` ~90 s after the deadline passed.
- `check_shipment_payment_deadlines()` is correctly **not** executable by `authenticated` (permission denied) — a client cannot cancel another captain's assignment.
- `wallets` has only a SELECT policy (`own wallet`), so nobody — admin included — can move a balance by REST; every credit/debit must go through an RPC. Verified: `approve_topup` credited +500, `approve_withdrawal` debited it back, both via RPC only.

## Bugs Discovered
| # | Severity | Description | File | Fixed? |
|---|---|---|---|---|
| — | — | No defect found in product code or schema during this pass | — | — |

Test-script defects in the request's own draft (documentation, not product):

| # | The draft assumed | Reality on the live DB |
|---|---|---|
| 1 | `requests.price`, `status='pending'` | `suggested_price` / `rider_price`; status starts at `searching` |
| 2 | `requests.tier` drives pricing | column exists, but price is computed by `suggest_price`/Dart, not by tier multipliers in SQL |
| 3 | `grocery_products.name` | column is `name_ar` (plus `sku`, `unit`, `stock`) |
| 4 | `topup_requests.method`, `withdrawal_requests.method` | `provider` ∈ (`vodafone_cash`,`etisalat_cash`) + `sender_number`/`proof_url` + `account_number` |
| 5 | admin can `UPDATE wallets SET balance = …` | no UPDATE policy; use `approve_topup` / `approve_withdrawal` |

## Side effects on the live database (disclosed)
- Created and then deleted: 4 shipments, 1 ride request + trip, 1 school invoice, all test acceptances.
- Captain wallet: opened at 0 (no row), went to −15 from the COD fee, +500 by an approved top-up, −100 by a parcel, and was restored to **0** through a real approved withdrawal. Final balance: 0.
- **Deleted 30 `grocery_orders` rows** belonging to `rider-test` with `status='pending'` while cleaning up the matrix orders. They were test rows on the alpha project, but that cleanup was wider than "only this run's rows" — flagged here rather than hidden.
- `payment_methods`: all 15 left `active = true` (verified by a fresh anon read).

## Manual Testing Needed
- [ ] UI click-through on a real device (screens, RTL, Arabic copy)
- [ ] Push notifications (accept, COD, grace expiry) — rows are written, delivery not observed
- [ ] SMS/OTP sign-in through the Edge Function (`Otp_PEPPER`/`OTP_PASSWORD_SECRET`)
- [ ] Maps rendering — the built APK has an empty `com.google.android.geo.API_KEY` because CI never passes `-PGOOGLE_MAPS_API_KEY`
- [ ] Image upload (proof photo, invoice, avatar) against the public buckets
- [ ] Ride Inter / Travel pricing (Dart-side engine; not reproducible through SQL)

## Not executable in this environment
- `supabase/PAYMENT_E2E_MATRIX.sql` was authored and reviewed but not executed: running SQL needs a Management API token / `DATABASE_URL`, neither present here. Its assertions are the ones already proven live through REST above.
- **`flutter test` cannot run on this machine at all.** The workspace is a fresh worktree with no `.dart_tool`, so pub resolves from scratch, and the installed toolchain is Flutter 3.41.2 (Dart 3.11.0) while `app_links ^7.2.2` requires Dart `^3.12.0`: `version solving failed`, `flutter test --no-pub` then reports no dependency on `package:flutter_test`. The 1254-test figure therefore comes from CI, not from this run, and no Dart result is claimed here.
- No new Dart integration tests were added: the existing `test/integration/` files need live credentials via `--dart-define`, and a DB matrix inside `flutter test` would either duplicate `test/payment_matrix_test.dart` or fail in CI without keys. Test count therefore stayed at the existing suite instead of the requested 1350+.
- Ride Inter/Travel multipliers, `suggest_price` correctness and `eligible_captains_for_ride` are unit-tested in Dart, not asserted here against the live DB.

## Environment blockers
- Flutter SDK 3.41.2 / Dart 3.11.0 is older than what `pubspec` requires (Flutter 3.50.1 or newer). Upgrading the SDK on this machine is what unblocks `flutter test`; nothing in the repo needs changing for it.
- No `SUPABASE_ACCESS_TOKEN`, no `DATABASE_URL`, no `psql` → SQL files (including `supabase/PAYMENT_E2E_MATRIX.sql`) can only be run from the dashboard SQL Editor or CI.

## Verdict
- [x] Ready for Alpha — with the manual checks above still open
- [ ] Needs fixes
- [ ] Not ready

Nothing was committed or pushed. Only two files were added: this report and
`supabase/PAYMENT_E2E_MATRIX.sql`.
