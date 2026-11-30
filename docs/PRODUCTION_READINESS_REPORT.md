# Production Readiness Report — 2026-11-29

**Project:** Tawsellni / توصّلني — `myptlgscewojxsisulwt`
**Scope:** full pre-Alpha audit (schema, admin controls, six services, payments, edge
cases, automated tests). No new features were written; only tests, fixes and documents.
**Companion documents:**
[FULL_AUDIT_RESULTS.md](../supabase/FULL_AUDIT_RESULTS.md) ·
[ADMIN_CONTROLS_AUDIT.md](../supabase/ADMIN_CONTROLS_AUDIT.md) ·
[PAYMENT_METHODS_MATRIX.md](../supabase/PAYMENT_METHODS_MATRIX.md) ·
[COMPREHENSIVE_TEST_PLAN.md](COMPREHENSIVE_TEST_PLAN.md)

---

## Executive Summary

| metric | count |
|---|---|
| Automated test cases executed | **1,280** (1,188 Flutter + 92 dashboard) |
| Passed | **1,280 (100 %)** |
| Failed | **0** |
| Static schema assertions evaluated | 14 |
| └ pass | 11 |
| └ warnings | 2 |
| └ fail | 1 (`ride-recordings` bucket absent) |
| Static analysis (Flutter) | 0 errors, 0 warnings, 10 style infos |
| TypeScript typecheck (admin) | clean |
| **Live database checks executed** | **0 — blocked, see below** |
| Manual checks still needed | 6 UI + the whole live-DB pass |

### The one thing to read before anything else

The Supabase Management API token in this environment is **invalid**:

```
$ curl -H "Authorization: Bearer $SUPABASE_ACCESS_TOKEN" \
       https://api.supabase.com/v1/projects
HTTP 401 {"message":"Invalid access token"}
```

`/v1/organizations` returns the same. There is no DB password, no `DATABASE_URL` and no
`psql` in the workspace. **Therefore Sections 3, 4 and 6 of the audit request — the live
RPC scenarios against real UUIDs — were not executed.** Everything schema-related in this
report is derived from the 54 migration files and the application source, which is real
evidence about *what the migrations create*, but it is **not** evidence about what
production currently holds.

`supabase/FULL_AUDIT.sql` is written, read-only and ready. `supabase/verify_0055.sql`
proves the new migration. The moment a working token is available, the live pass is one
copy-paste away.

---

## Section 1: Database Schema

| item | target | actual (from migrations) | status |
|---|---|---|---|
| Tables | 50+ | **54** | ✅ |
| Critical columns | all | all present (`shipments.sender/recipient/payment_*`, `users.two_factor_*`) | ✅ |
| RPCs | 20+ | **68** | ✅ |
| RLS enabled | 54/54 | 53/54 → **54/54 after `0055`** | ✅ fixed |
| Indexes | 138+ | 84 explicit + ~56 PK/unique ≈ 140 | ⚠️ confirm live |
| Storage buckets | 4 named | 8 present, **`ride-recordings` missing** | ❌ 1 |
| Realtime tables | 9 | **9** | ✅ |
| Seeds | services 4 / methods 15 / gov 9 / hoods 6 / cats 6 / products 20 | **4 / 15 / 9 / 6 / 6 / 20** | ✅ |
| `pricing_rules` seed | present | absent (app falls back to defaults) | ⚠️ |

**Verdict:** schema is complete and coherent. One real security hole (`otp_requests`) and
one missing bucket were found; the hole is fixed.

---

## Section 2: Admin Controls

| area | controllable | status |
|---|---|---|
| Payment methods | **15/15** (toggle + all-on/all-off + `X/15`) | ✅ |
| Pricing | 9/9 (`tier_multipliers`, surge, commission, tax, cancellation, waiting) | ✅ |
| Vehicle fares & options | 8 vehicle rows + per-vehicle options | ✅ |
| Theme | 5/5 colours + tiers + accent (font behind a flag) | ✅ |
| Booking rules | 3/3 | ✅ |
| Market zones | ✅ | ✅ |
| Service art | ✅ | ✅ |
| **Shipment settings** | **3/3 — added by this audit** | ✅ |
| Feature flags | 22 toggles, **3 actually read** | ⚠️ by design |
| **Missing controls** | `market_delivery_fee`, `market_min_order`, tax not applied, no `market_enabled` flag | ❌ DEBT-069/070/071 |

**Biggest finding:** the three shipment money settings (`shipment_payment_grace_minutes`,
`shipment_auto_assign_deadline_minutes`, `shipment_platform_fee_percent`) had **no
dashboard UI at all**. They are now a first-class card in `/settings` with validation and
6 tests.

---

## Section 3: Services

| Service | Status | Notes |
|---|---|---|
| Ride Intra | ⚠️ | Flutter logic + pricing + PIN gate covered by tests; **live `captain_accept_request` → `advance_trip` → `complete_trip` not run** |
| Ride Inter | ⚠️ | tier multiplier 1.4 parsed and tested; live run blocked |
| Ride Travel | ⚠️ | tier multiplier 2.8 parsed and tested; live run blocked |
| Shipping (Wallet) | ⚠️ | full lifecycle tested in memory (accept → grace → pay → deliver, 12 tests); live `captain_accept_shipment` not run |
| Shipping (COD) | ⚠️ | create → accept (no wallet debit) → collect → 15 %/20 %/0 % fee (10 tests); live `captain_collect_cod` not run |
| Grocery | ⚠️ | RPC re-pricing + idempotency verified by reading `0050`; **no live call**; payment guard fixed for 15 methods |
| School | ⚠️ | tables, RLS and 2 seed students expected; live parent query not run |
| Market (طازة) | ⚠️ | separate from grocery (own tables, own zones, own constraint added); live `place_market_order` not run |

Nothing is marked ✅ for the live backend because nothing live was executed. Everything
marked ⚠️ has automated coverage of the *client and in-memory* implementation.

---

## Section 4: Payment Methods

| item | count |
|---|---|
| Methods seeded (`payment_methods`) | **15/15** |
| Enabled by default | **15/15** |
| Toggles in the dashboard | **15/15** (+ enable-all, disable-all, counter) |
| Stored in all three shapes (`active`, `payment_*`, `value.enabled`) | ✅ |
| App reads them | ✅ columns → legacy JSON → error fallback |
| **Backend accepted them (before this audit)** | **2–4 of 15, per service** |
| **Backend accepts them (after `0055` + `0056`)** | **15/15, per service** |

The critical bug of this audit: enabling a method in the dashboard produced a button whose
RPC answered `invalid_payment_method`. Ride accepted 3 codes, school 2, grocery 4, market
had no constraint at all. See
[PAYMENT_METHODS_MATRIX.md](../supabase/PAYMENT_METHODS_MATRIX.md).

---

## Section 5: Bugs Discovered

| # | Severity | Description | File | Fix |
|---|---|---|---|---|
| 1 | **Critical** | `otp_requests` was the only table with RLS **off**; the anon key could read every pending OTP `code_hash`, `phone` and `attempts` | `migrations/0001_schema.sql` | `0055`: enable RLS, no policy (service-role only), revoke anon/authenticated |
| 2 | **Critical** | The backend stored 2–4 of the 15 admin-enabled payment methods; ride rejected 12, school 13, grocery 11, and `grocery_orders` / `shipments` / `school_invoices` carried the method with no constraint at all | `0014`, `0022`, `0033`, `0035`, `0027`, `0050` | `0055`: widen `requests` / `school_subscriptions`; grocery RPC asks `payment_methods.active`; `normalize_payment_method` maps `card` / `vodafone_cash`. `0056`: constraints on `grocery_orders`, `shipments`, `school_invoices`; `pay_school_invoice` asks `payment_method_enabled` |
| 3 | High | `shipment_payment_grace_minutes`, `shipment_platform_fee_percent`, `shipment_auto_assign_deadline_minutes` had no dashboard control — SQL only | `admin/app/settings/page.tsx` | new «إعدادات الشحن» card, validation, 6 tests |
| 4 | High | A طازة order records **no payment method at all**: `market_orders` has no `payment_method` column, so the method exists only on the linked `requests` row (the audit's first claim — an unconstrained text column — was wrong and aborted 0055 with `42703`) | `0001_schema.sql:278` | not a constraint problem: `requests.payment_method` is constrained by `0055`; storing the method on the order itself is DEBT-076 |
| 5 | Medium | The wallet card wrote legacy `vodafone_cash` / `etisalat_cash`, so the same switch could exist twice in `payments.value.enabled` | `admin/app/settings/page.tsx` | normalise aliases before flipping the three switches |
| 6 | Medium | Demo shipping could never reach the grace state: `walletBalance` was the literal `500` and the 15 % fee was hardcoded, so «top up then pay» and «deadline sweep» were untestable | `lib/features/shipping/data/demo_shipment_repository.dart` | `walletBalance`, `platformFeePercent`, `graceMinutes` fields + `expireUnpaid()`; accept/pay/collect now mirror 0054 |
| 7 | Medium | A shipped demo shipment had no `paymentChannel`, so `awaitsWalletPayment` was always `false` and the grace banner could never show | same | seeded as `ShipmentPaymentChannel.wallet` |
| 8 | Low | Index naming is split: 25 `idx_*` vs ~59 other names; the «138 `idx_*`» target is unreachable without renaming | migrations | documented, not renamed (renaming is not a test-time change) |
| 9 | Low | `pricing_rules` is never seeded, so the first admin save is also the first insert | `0012` | documented |
| 10 | Low | `ride-recordings` bucket does not exist anywhere | — | DEBT-067 |

Bugs found **inside this pass's own code** and fixed before finishing: an operator
precedence error in the fee/wallet rounding (`(a - b * 100) / 100`) and a hard-coded
Arabic string that tripped `i18n_hardcoded_guard_test`.

---

## Section 6: Manual Testing Needed

- [ ] **Live DB pass** — run `supabase/FULL_AUDIT.sql` and the RPC scenarios in
      `docs/COMPREHENSIVE_TEST_PLAN.md` with a valid token (blocked: 401)
- [ ] UI click-through on a real device (`flutter run`), not just widget tests
- [ ] Real payment flow — Visa / Vodafone Cash / InstaPay (**no gateway is wired**; these
      methods only store a code)
- [ ] Push notifications (no sender exists server-side)
- [ ] SMS / OTP end-to-end (`request-otp` → `verify-otp` Edge Functions, needs WhatsApp/SMS
      provider credentials)
- [ ] Maps rendering and geocoding on a device
- [ ] `pg_cron` scheduling for `check_shipment_payment_deadlines()` (extension not installed)
- [ ] APK install + smoke test (`artifacts/` holds the last build; nothing was installed here)

---

## Section 7: DEBTs to Fix Before Alpha

### Priority 1 — blocking

| id | debt | why blocking |
|---|---|---|
| DEBT-065 | **No live database verification.** The audit's RPC scenarios have never run against `myptlgscewojxsisulwt` with a valid token | Alpha sign-off cannot rest on source reading alone |
| DEBT-066 | **Apply migration `0055`.** It is written and verified statically, **not applied** | Until it runs, OTPs stay publicly readable and 11 of 15 payment methods stay unstorable |
| DEBT-067 | `ride-recordings` bucket missing | Blocks any ride-recording feature and the acceptance checklist |
| DEBT-068 | `pg_cron` not installed → grace deadlines never expire by themselves | A captain can hold a parcel forever with an unpaid balance |

### Priority 2 — should fix before Alpha

| id | debt |
|---|---|
| DEBT-069 | Market (طازة) has no `market_enabled` flag — the dashboard cannot hide it |
| DEBT-070 | `marketDeliveryFee = 15` and `marketMinOrder = 50` are hardcoded in `AppConfig` |
| DEBT-071 | `tax_pct`, `cancellation_fee`, `waiting_fee` are editable but never applied to a total |
| DEBT-072 | `pricing_rules` is not seeded; the app silently runs on defaults until first save |
| DEBT-073 | 19 of 22 dashboard feature-flag toggles are inert (copy corrected in this pass) |
| DEBT-074 | No payment gateway for any of the 15 methods — codes are storable only |

### Priority 3 — post-Alpha

| id | debt |
|---|---|
| DEBT-075 | Index naming inconsistency (25 `idx_*` of 84) |
| DEBT-076 | طازة orders keep no `payment_method` of their own (`market_orders` has no such column); the method lives on the linked `requests` row | A market order alone cannot answer «كيف دفع؟» without joining `requests` |
| DEBT-077 | Demo mode now has the knobs (`walletBalance`, `platformFeePercent`, `graceMinutes`) but no UI to drive the «insufficient balance» scenario for demos |

---

## Verdict

- [ ] Ready for Alpha
- [x] **Needs fixes (list above) — code-level blockers fixed, deployment-level blockers open**
- [ ] Not ready

**Reasoning.** The application code is in good shape: 1,280 automated tests pass, static
analysis is clean, every admin-editable value now has a dashboard control *except* the
three documented gaps, and the two critical defects found (publicly readable OTPs, and a
payment-method catalogue the backend refused) are fixed in code.

What is **not** done is the part that needs credentials: nothing was executed against the
live database, migrations `0055` + `0056` are not applied, and no gateway, SMS provider or
`pg_cron` job exists. Calling this Alpha-ready would mean certifying behaviour that was never
observed on the real backend — so the honest answer is **needs fixes**, with a short,
well-defined list.

### Fastest path to a green verdict

1. Set a valid `SUPABASE_ACCESS_TOKEN` (Settings → Project settings → Secrets).
2. Apply `supabase/migrations/0055_alpha_audit_fixes.sql` then
   `supabase/migrations/0056_payment_methods_unify.sql`, and run `supabase/verify_0055.sql`
   and `supabase/verify_0056.sql` — expect all `PASS`.
2b. Run the rollback-safe blocks of `supabase/test_0056_payment_rpc.sql` (enabled code,
   legacy `card`, disabled code, unknown code, school invoice guard).
3. Run `supabase/FULL_AUDIT.sql`; paste Section 12's output into
   `FULL_AUDIT_RESULTS.md`.
4. Run the RPC scenarios in `docs/COMPREHENSIVE_TEST_PLAN.md` for ride (3 tiers),
   shipping (wallet + COD), grocery, school and market.
5. Install the APK and walk the six manual checks in Section 6.

Steps 1–4 are the difference between «tested» and «verified».
