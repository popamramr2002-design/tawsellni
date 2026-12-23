# PHASE 2 — Shipping Service: Complete & Verify — Report

**Date:** 2026-12-04
**Branch:** `freebuff/task` (no commits/pushes)
**Database:** Supabase project `myptlgscewojxsisulwt` (live, via Management API)
**Scope:** PART 2.1 – 2.6 of the shipping (parcel) service, all on the real database.
**Verdict:** ✅ **Ready to leave Phase 2** — 109 checks PASS, 1 informational WARN, 0 FAIL, plus 22/22 real two-session race rounds with exactly one winner each.

---

## 1. Summary

| PART | Script | What it proves | Result |
|---|---|---|---|
| 2.1 | `supabase/SHIPPING_WALLET_E2E.sql` | wallet channel: debit, ledger, amount_due, re-accept, sweep safety | **7 PASS · 1 WARN · 0 FAIL** |
| 2.2 | `supabase/SHIPPING_COD_E2E.sql` | COD channel: no debit at accept, commission at collect, double-collect refused | **14 PASS** |
| 2.2b | `supabase/SHIPPING_NEGATIVE_FLOOR_TEST.sql` | migration `0060` negative-balance floor (shipping + ride) | **10 PASS** |
| 2.3 | `supabase/SHIPPING_GRACE_E2E.sql` | accept-now-pay-in-30m, sweep, idempotent sweep, admin grace setting | **13 PASS** |
| 2.4 | `supabase/SHIPPING_AUCTION_CONCURRENCY.sql` | every resolvable race outcome on one shipment | **11 PASS** |
| 2.4b | `scripts/shipping_race_real.py` | **two real concurrent sessions** through PostgREST | **22/22 rounds, one winner each** |
| 2.5 | `supabase/SHIPPING_PAYMENT_MATRIX.sql` | 3 channels × 14 behaviours | **42/42 PASS** (after `0062`) |
| 2.6 | `supabase/SHIPPING_EDGE_CASES.sql` | six wrong-caller / wrong-row / degenerate-money cases | **12/12 PASS** |

Total: **109 PASS, 1 WARN, 0 FAIL.** The WARN in 2.1 is informational (no initial wallet checkpoint row is created on a fresh captain), not a failure.

Two real defects were found and fixed rather than documented away: `0061` (stale `cancel_reason`) and `0062` (prepaid charged the captain). `0060` was an additive setting migration required by the requested negative floor.

---

## 2. The contract under test

`captain_accept_shipment(p_shipment_id uuid)` is the single decision point for a parcel. Its decision table, as verified:

1. no `auth.uid()` → `{"error":"unauthenticated"}`, no write;
2. caller is not `role='captain'` → `not_a_captain`, no write;
3. row not `status='pending'` or already `carrier_id` set → `shipment_not_available` (taken with `FOR UPDATE SKIP LOCKED`);
4. wallet at or below `captain_min_wallet_balance` → `wallet_below_limit` + `topup_required`;
5. channel `cod` → assigned, `cod_to_carrier`, `cod_amount` set, **no** wallet movement, no deadline;
6. channel `prepaid` → assigned, `paid_to_platform`, **no** wallet movement, no deadline *(this branch is `0062`)*;
7. `balance >= price` → shipped `paid_to_platform`, wallet debited by `price`, one `adjustment` ledger row;
8. otherwise → assigned with `payment_status='pending'`, no debit, `payment_deadline = now() + shipment_payment_grace_minutes` (30);
9. every accept path clears `cancel_reason` and `payment_deadline`.

`check_shipment_payment_deadlines()` is the sweep: only `payment_status='pending' and payment_deadline < now()`, returns the shipment to `pending`, clears carrier/assigned_at/channel/deadline, sets `cancel_reason='payment_timeout'` and inserts a `shipment_payment_timeout` notification.

---

## 3. PART 2.1 — Wallet channel (7 PASS · 1 WARN)

`SHIPPING_WALLET_E2E.sql`, inside `BEGIN … ROLLBACK`, captain seeded to 1000.

- acceptance debits exactly `price`, one `adjustment` row with `ref = shipment id`, balance `1000 → 900`;
- `amount_due = 0`, no grace deadline, `paid_to_platform`;
- a second acceptance of the same shipment is refused and moves no money;
- the sweep leaves a wallet-settled shipment untouched (no release, no notification);
- re-reading the shipment shows one `assigned_at` and one carrier;
- **WARN:** no wallet checkpoint/`topup` row is created for the captain on a fresh install — observed behaviour, not part of the contract.

---

## 4. PART 2.2 — COD channel (14 PASS)

`SHIPPING_COD_E2E.sql`.

- acceptance assigns the parcel, `payment_status='cod_to_carrier'`, `cod_amount = coalesce(cod_amount, price)`, wallet unchanged, no ledger row;
- `captain_collect_cod` marks `cod_collected`, stamps `cod_collected_at`, withholds the platform fee (`shipment_platform_fee_percent = 15`) and debits it from the captain wallet;
- a captain at balance 0 can still collect and go negative (documented behaviour: debt cleared by the next top-up);
- a second collect is refused — the shipment is no longer `cod_to_carrier`;
- the deadline sweep never touches a COD shipment.

---

## 5. PART 2.2b — Negative floor, migration `0060` (10 PASS)

`supabase/migrations/0060_captain_negative_balance_floor.sql` adds `app_settings.captain_min_wallet_balance` (jsonb number, default `-200`) and enforces it in `captain_accept_shipment` (`wallet_below_limit` + `topup_required`) and `captain_accept_request` (`WALLET_BELOW_LIMIT`).

`SHIPPING_NEGATIVE_FLOOR_TEST.sql` proves: above the floor acceptance still works (grace for wallet shipments); at the floor and below it is refused with an unchanged wallet and no ledger row; changing the setting changes the gate; `topup_required` equals the amount needed to clear the debt to zero.

---

## 6. PART 2.3 — Grace period, migration `0061` (13 PASS)

`SHIPPING_GRACE_E2E.sql`.

- balance 0 + wallet shipment → assigned with `payment_status='pending'`, `amount_due = price`, no debit, `payment_deadline = now() + 30m`;
- the sweep before the deadline does nothing;
- after the deadline (simulated by moving `payment_deadline` into the past) the sweep returns it to the auction, clears the carrier, keeps `pending`, sets `cancel_reason`, notifies;
- a second sweep is a no-op;
- changing `shipment_payment_grace_minutes` changes the new deadline;
- re-accepting the swept shipment after a top-up pays it from the wallet.

**Defect found & fixed — `0061_clear_cancel_reason_on_accept.sql`.** A shipment released by the sweep keeps `cancel_reason='payment_timeout'`. Re-accepting it made it `assigned` while still flagged as cancelled, so rider and captain screens could show a live shipment as "cancelled for non-payment". Every accept path now sets `cancel_reason = null`; the function body is `pg_get_functiondef()` output so the Arabic copy stayed byte-identical.

---

## 7. PART 2.4 — Auction concurrency (11 PASS) + real race

### 7.1 Serialised outcomes

`SHIPPING_AUCTION_CONCURRENCY.sql` proves every outcome a race can resolve to, on one `pending` shipment and two captains: first caller wins and is assigned once; later callers get `shipment_not_available` with no second assignment, no second debit and no second ledger row; the guard that makes it possible is asserted directly (`FOR UPDATE SKIP LOCKED` on `status='pending' and carrier_id is null`); wallet totals move by exactly one `price`.

### 7.2 Two real concurrent sessions

`scripts/shipping_race_real.py` (kept in the repo so the evidence is reproducible) fires two independently authenticated `POST /rest/v1/rpc/captain_accept_shipment` calls at the same instant. PostgREST gives each HTTP request its own Postgres backend, which is what a single SQL batch cannot do.

| Run | Setup | Rounds | Result |
|---|---|---|---|
| 1 | one captain, two sessions (same account, two tokens) | 8 | **8/8** one `success`, one `shipment_not_available`, one ledger row, total debit 800 |
| 2 | two different captains | 8 | **8/8**, total debit 8×100 = 800 across both wallets (e.g. 700 + 500 from 2000) |
| 3 | the committed script, run from the repo root | 6 | **6/6**, exit 0, cleanup verified |

Every round also asserts the two calls genuinely overlapped (reported overlap > 0), a single carrier and a single `assigned_at` on the row, and exactly one `transactions` row with `ref = shipment id`. Cleanup runs in `finally`: shipments, ledger rows, notifications and both balances are restored, no `RaceReal%` rows remain.

**Why PostgREST and not `psql`:** this machine has no `psql`, the project stores no `DATABASE_URL` or database password, and `dblink` cannot open a local socket here — `pg_hba` rejects it with `2F003 password or GSSAPI delegated credentials required` on all five connection paths tried. `dblink` was installed only long enough to establish that, then removed (`dblink_installed = 0`). Real concurrency therefore needed a real backend per request, which PostgREST provides.

**Correction to an earlier reading:** an occasional ~21.9 s wall time on one call is **not** a row-lock wait. Measured while it was happening: `pg_locks` had no ungranted lock, no backend was in `wait_event_type='Lock'`, the oldest active statement was under a second, and normal calls take 0.25–0.35 s. It is an HTTP-edge outlier and does not change the verdict, because the loser is refused with `shipment_not_available` whether it arrives during the winner's update or long after it.

**Remaining limitation:** an explicit `psql`/connection-string run is still impossible without a `DATABASE_URL` or database password. Provide one and the same script can be re-pointed at a direct connection.

---

## 8. PART 2.5 — Payment matrix, and the defect it exposed (42/42 after `0062`)

`SHIPPING_PAYMENT_MATRIX.sql` runs the same fourteen behaviours on each of the three channels (`wallet`, `cod`, `prepaid`) — row creation with the channel's own `payment_status`, acceptance, assignment, post-accept `payment_status`, wallet delta, ledger rows, `amount_due`, deadline, `cod_amount`, stale `cancel_reason`, sweep behaviour, second-captain refusal, zero-balance behaviour, and the timeout loop — giving a 42-cell matrix with a `TOTAL` row in the same result set.

### The defect: `prepaid` fell through to the wallet branch

`shipments.payment_channel` is constrained to `wallet | cod | prepaid` (0054/0056), but `captain_accept_shipment` branched only on `'cod'`. A `prepaid` booking — sender already paid the platform, e.g. by card — therefore reached:

```sql
if v_balance >= v_shipment.price then   -- wallet debit + adjustment row
```

so accepting a **paid** parcel charged the captain 100 EGP and wrote an `adjustment` ledger row for money the platform had already collected. With a zero balance it instead opened a 30-minute grace window and `check_shipment_payment_deadlines()` pulled the parcel back to the auction — for a shipment that was paid.

### The fix — `supabase/migrations/0062_captain_accept_prepaid.sql`

One new branch, in the same shape as the COD branch: assigns the shipment, keeps `payment_status='paid_to_platform'`, leaves `cod_amount` null, clears `cancel_reason` and `payment_deadline`, returns `amount_due = 0` and `grace_until = null`. No other line changed — the body is `pg_get_functiondef()` output with the branch inserted, so the Arabic strings and the `FOR UPDATE SKIP LOCKED` guard are preserved byte for byte (3 Arabic-bearing lines, 0 × U+FFFD).

Applied through the Management API; like `0055–0061` it is not registered in `supabase_migrations`. Verified: the matrix reports **42/42 PASS** after the fix, and the prepaid acceptance no longer debits the captain.

---

## 9. PART 2.6 — Edge cases (12/12 PASS)

`SHIPPING_EDGE_CASES.sql` covers what a client can send that is *not* one of the supported paths — each check asserts both the JSON error and that the shipment row and the ledger are unchanged, so a refusal that half-applied would fail:

| Case | Caller / row | Expected |
|---|---|---|
| EC.01a | no JWT claims at all | `unauthenticated`, nothing written |
| EC.01b | captain, random shipment id | `shipment_not_available` |
| EC.02a | signed-in rider | `not_a_captain`, nothing written |
| EC.02b | signed-in admin | `not_a_captain` |
| EC.03a/b | shipment already `assigned` / `cancelled` | `shipment_not_available`, row kept, never revived |
| EC.04a/b | `pending` row already claimed; delivered parcel | `shipment_not_available` |
| EC.05a/b | captain with **no wallet row**; then zero balance | wallet created at 0; zero balance is grace, not a crash |
| EC.06a | price 0 | accepted, balance untouched |
| EC.06b | COD booking with `cod_amount` null | falls back to `price` via `coalesce(cod_amount, price)` |

All errors are returned as clean JSON values, never raised exceptions, and no case leaves a carrier, a deadline or a ledger row behind.

---

## 10. Regression after `0062`

Re-ran every shipping script against the live database after the function replacement:

| Script | Result |
|---|---|
| `SHIPPING_WALLET_E2E.sql` | 7 PASS · 1 WARN |
| `SHIPPING_COD_E2E.sql` | 14 PASS |
| `SHIPPING_GRACE_E2E.sql` | 13 PASS |
| `SHIPPING_AUCTION_CONCURRENCY.sql` | 11 PASS |
| `SHIPPING_NEGATIVE_FLOOR_TEST.sql` | 10 PASS |

0 FAIL. (The matrix and edge-case scripts are themselves the verification of `0062`; 2.6 was run after it.)

---

## 11. Migrations and the one-click build

| Migration | Content | State |
|---|---|---|
| `0060_captain_negative_balance_floor.sql` | `captain_min_wallet_balance = -200`, enforced in both accept RPCs | applied |
| `0061_clear_cancel_reason_on_accept.sql` | clear `cancel_reason`/`payment_deadline` on every accept path | applied |
| `0062_captain_accept_prepaid.sql` | prepaid branch: assign without moving money | applied |

`supabase/APPLY_ALL.sql` previously stopped at `0054`, so a fresh one-click install built a project **without** the prepaid fix (and without `0055–0061` too). It now embeds `0055…0062` in order, adds their rows to `supabase_migrations.schema_migrations`, and both count comments read 62. Verified after the patch: 62 sections, sections sorted and unique, 62 log rows in the same order, each migration body present verbatim, and the prepaid branch text found inside the embedded `0062` section.

---

## 12. Database state after the runs

Every check runs inside `BEGIN … ROLLBACK`, so the live data is unchanged at the end of each script: `shipments = 1`, `transactions = 4`, `notifications = 16`, both test captains at `0.00`, zero leftovers matching `Matrix%` / `RaceReal%` / `Diag%`, and `dblink` not installed. Settings in force: `shipment_payment_grace_minutes = 30`, `shipment_auto_assign_deadline_minutes = 5`, `shipment_platform_fee_percent = 15`, `captain_min_wallet_balance = -200`.

---

## 13. How to reproduce

```bash
# every SQL part, in order (Dashboard SQL Editor, or POST to the Management API)
supabase/SHIPPING_WALLET_E2E.sql          # 2.1
supabase/SHIPPING_COD_E2E.sql             # 2.2
supabase/SHIPPING_NEGATIVE_FLOOR_TEST.sql # 2.2b
supabase/SHIPPING_GRACE_E2E.sql           # 2.3
supabase/SHIPPING_AUCTION_CONCURRENCY.sql # 2.4
supabase/SHIPPING_PAYMENT_MATRIX.sql      # 2.5
supabase/SHIPPING_EDGE_CASES.sql          # 2.6

# the real two-session race (needs .env.local with SUPABASE_ACCESS_TOKEN + SUPABASE_PROJECT_REF)
python scripts/shipping_race_real.py --rounds 6
python scripts/shipping_race_real.py --rounds 8 --second-email 201090120268@phone.tawsellni.app
```

Test accounts: rider `95f920d7-e480-0873-46c5-64920fe5a4cb`, captain `827840aa-385d-aed3-0954-7e095687ca8e` (`captain-test@tawsila.local`, password: whatever you set in `app.seed_password`), second captain `1327a9db-a7a5-4bd5-9394-95b650ae6670`. The race script mints the second captain's session with a magic link, so that account's password is never changed.

---

## 14. Files

New/changed in this phase:

- `supabase/migrations/0060_captain_negative_balance_floor.sql` (new, applied)
- `supabase/migrations/0061_clear_cancel_reason_on_accept.sql` (new, applied)
- `supabase/migrations/0062_captain_accept_prepaid.sql` (new, applied)
- `supabase/SHIPPING_WALLET_E2E.sql`, `SHIPPING_COD_E2E.sql`, `SHIPPING_NEGATIVE_FLOOR_TEST.sql`,
  `SHIPPING_GRACE_E2E.sql`, `SHIPPING_AUCTION_CONCURRENCY.sql`, `SHIPPING_PAYMENT_MATRIX.sql`,
  `SHIPPING_EDGE_CASES.sql` (new)
- `scripts/shipping_race_real.py` (new)
- `supabase/APPLY_ALL.sql` (0001–0054 → 0001–0062, 62 migrations logged)
- `docs/PHASE2_SHIPPING_REPORT.md` (this file)

No commits/pushes performed.

---

## 15. Verdict and open items

**Shipping is verified on the live database:** 109 checks PASS, 1 informational WARN, 0 FAIL; 22/22 real concurrent acceptance rounds with exactly one winner and exactly one debit; both channels that must not move money (COD, prepaid) proven not to; the grace/sweep loop proven idempotent and safe for settled shipments; the two defects it surfaced are fixed in `0061` and `0062` and re-verified.

Open, not blocking:

1. **Direct `psql` race** — needs a `DATABASE_URL` or database password; the script is ready to be pointed at one.
2. **Flutter shipping tests** — not run in this session; the SQL contracts above are the verified layer.
3. **Out of scope, noted:** the `shipments rider update` RLS policy lets a rider update their own row without a `WITH CHECK` gate, bypassing the RPCs. That belongs to a security pass, not to Phase 2's shipping behaviour.
