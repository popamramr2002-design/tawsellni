# Ride Lifecycle — Audit + Fix Report

**Bug reported:** «عند قبول الكابتن للرحلة، ثم الضغط على 'تم الوصول'، لا يحدث شيء — الصفحة تبقى كما هي.»

**Scope:** diagnosis, fix, DB hardening, tests. No new features.
**No commit, no push, no migration applied to the live project** (no `SUPABASE_ACCESS_TOKEN`, no `DATABASE_URL`, no `psql` on this machine).

---

## Diagnosis

### What the button actually calls

| Layer | Reality |
|---|---|
| Screen | `lib/features/captain/presentation/active_trip_screen.dart` — **not** `lib/features/captain/presentation/screens/…` |
| Button «لقد وصلت» (`:378`) | `onPressed: () => _advance(TripStatus.arrived)` |
| Main action (`:236`) | `_advance(TripStatus.arrived)` when the stage is not `arrived` |
| Callback | `_advance` → `CaptainRepository.advanceTrip(tripId, status)` |
| RPC | `advance_trip(p_trip_id uuid, p_status trip_status) returns trips` (0003) — **exists** |
| Return | the `trips` row |
| Refresh | `ref.invalidate(tripStreamProvider(id))` + a live `.stream()` on `trips` |

So the callback, the RPC name and the signature were all correct. The failure is not a missing function, a wrong signature, an RLS denial or a thrown error — the screen catches errors and shows a snackbar, and no snackbar appears.

### Root cause

**`public.trips` has no `status` column.**

```
0001_schema.sql:220-238  →  id, request_id, captain_id, accepted_at, arrived_at,
                            started_at, completed_at, final_price, commission_rate,
                            commission_amount, distance_km, duration_min,
                            captain_rating, rider_rating, cancel_reason,
                            created_at, updated_at          ← no `status`
```

...while everything around it assumes one:

```
0001_schema.sql:23    create type trip_status as enum (
                        'accepted','arriving','arrived','started','delivered',
                        'completed','cancelled');        ← an enum nobody stored
0003_business_logic.sql:84  advance_trip(p_trip_id uuid, p_status trip_status)
                            … only `update trips set arrived_at = now()` …   ← the
                            parameter is accepted and thrown away
offer_and_trip.dart:186     status: enumByName(TripStatus.values, map['status'],
                                               TripStatus.accepted)         ← always
                            falls back to `accepted`
```

So the chain is:

1. captain accepts → `trips` row inserted → `requests.status = 'accepted'`;
2. captain taps «لقد وصلت» → `advance_trip('arrived')` runs **successfully** and writes `arrived_at`;
3. the stream re-emits the row → `Trip.fromMap` looks for `status`, finds nothing, returns **`accepted`** again;
4. the screen rebuilds exactly what it showed before: the same «لقد وصلت» button, same stage, no message.

The button works; the stage it produces is unreadable. `started` (and therefore `delivered` and completion) was unreachable from the UI.

### Three more defects found while tracing it

| # | Severity | Defect | Where |
|---|---|---|---|
| 2 | Critical | «تم التسليم» called `complete_trip` directly, which raises `TRIP_NOT_DELIVERED` unless `advance_trip('delivered')` ran first. Nothing ever ran it. | `active_trip_screen.dart:_complete`, `0003:113` |
| 3 | High | `complete_trip` was **not idempotent**: a retried request charged the commission twice. | `0003:113-160` |
| 4 | Medium | `advance_trip` / `complete_trip` / `cancel_request` / `rider_confirm_delivery` were never `revoke`d from `PUBLIC` (Postgres' default grant), so `anon` could reach them (blocked only by the `auth.uid()` guard inside). | `0003:248-253`, `0009` |

---

## Fixes applied

### 1. `supabase/migrations/0057_trip_lifecycle.sql` (new, not applied here)

* `trips.status trip_status not null default 'accepted'`, backfilled from the timestamps (`cancel_reason` → `cancelled`, `completed_at` → `completed`, `started_at` → `started`, `arrived_at` → `arrived`, else `accepted`).
* `requests.ride_pin_verified_at` — the PIN is verified by `verify_ride_pin`, which now leaves a single-use 10-minute marker.
* `advance_trip` rewritten: validates the transition graph, **stores the stage**, syncs `requests.status`, and enforces:
  * `NOT_TRIP_CAPTAIN` — only the trip's captain (or an admin);
  * `PIN_NOT_VERIFIED` — `started` requires a fresh successful PIN (marker cleared on use);
  * `TOO_EARLY_TO_COMPLETE` — `delivered` requires `started_at` older than 2 minutes;
  * `TRIP_CANCELLED` / `TRIP_ALREADY_FINISHED` — a dead trip never moves;
  * `INVALID_TRANSITION` — any other jump (with `detail` naming both stages);
  * idempotent for `arrived` / `started` / `delivered`.
* `complete_trip`: idempotent on the ledger (`transactions.type = 'commission'`), refuses `TRIP_NOT_STARTED` / `TRIP_NOT_DELIVERED`, sets `status = 'completed'`.
* `cancel_request` / `rider_confirm_delivery` keep the stage truthful.
* `unique index trips_one_active_per_captain` — one live ride per captain (`accepted`/`arriving`/`arrived`/`started`; a `delivered` trip does not lock the captain out). Created inside a guard that records a `notice` instead of failing if the live data already violates it.
* `revoke all … from public` + `grant execute … to authenticated` for the five functions.

### 2. Client can read the stage — before *and* after the migration

`lib/features/rider_orders/domain/entities/offer_and_trip.dart`

* `Trip.fromMap` now falls back to `_stageFromTimestamps` (same order as the backfill) instead of `accepted`.
* Consequence: the reported symptom disappears as soon as this build ships, **even on a database where 0057 has not been applied** — `advance_trip` was already writing `arrived_at`, and that is now enough to render `arrived`.
* `trips.status` is deliberately **not** added to the explicit `_tripColumns` lists (`CaptainRepository`, `OrdersRepository`): selecting a column that does not exist yet would break every trip query. Streams and RPC results carry it automatically once 0057 is applied, and the model prefers it when present.

### 3. `completeTrip` now delivers before closing

`CaptainRepository.completeTrip` calls `advance_trip('delivered')` then `complete_trip` (idempotent in 0057), which fixes defect #2.

### 4. UI

* «تم التسليم» asks for confirmation first (`ConfirmationDialog`, `ي/n`) — Section 7.3.
* Failure messages are now specific: `TOO_EARLY_TO_COMPLETE`, `PIN_NOT_VERIFIED`, `TRIP_NOT_STARTED`, `INVALID_TRANSITION` were mapped in `AppErrors` (ARB keys `captainRideTooShort`, `captainRidePinNotVerified`, `captainRideNotStarted`, `captainRideInvalidStep`), and `AppErrors.codeOf` now inspects the underlying cause — `AppException.backend` used to label everything `backend`, hiding the real DB code.
* No Realtime work was needed: `watchTrip` already subscribes to `trips` (published by 0040) and the screen invalidates the provider after every action.

### 5. Tests

* `test/trip_lifecycle_test.dart` — **29 tests**: stage resolution (9), `0057` structure (13), screen lifecycle in the demo store (7, including the exact «لقد وصلت» tap that was broken).
* `supabase/RIDE_LIFECYCLE_TEST.sql` — 19 live checks (four transitions + the anti-fraud scenarios + the cancellation branch), all inside `begin … rollback`.

### Deviation from the sketch in the request

The sketch in Section 6 put `arrived_at/started_at/completed_at/pin_attempts` on `requests`. They live on `trips` (`arrived_at`, `started_at`, `completed_at`) and on `requests` (`ride_pin_attempts`, `ride_pin_locked_until`) and have since 0001/0037. Moving them would have been a destructive change, so the migration hardens the existing shape instead. Likewise no `captain_mark_arrived` / `captain_start_trip` / `captain_complete_trip` were created: `advance_trip` + `complete_trip` already exist, are wired in the app, and adding parallel RPCs would create the same two-implementations debt as DEBT-023.

---

## Lifecycle verification

| Transition | RPC | Code path | Live DB |
|---|---|---|---|
| searching → accepted | `captain_accept_request` | ✅ implemented | ⛔ not run |
| accepted → arrived | `advance_trip('arrived')` | ✅ fixed (stage stored) | ⛔ not run |
| arrived → started | `verify_ride_pin` + `advance_trip('started')` | ✅ gated | ⛔ not run |
| started → delivered → completed | `advance_trip('delivered')` + `complete_trip` | ✅ fixed | ⛔ not run |
| any → cancelled | `cancel_request` | ✅ stage kept | ⛔ not run |

**Why the live column is ⛔:** this machine has no Management API token, no `DATABASE_URL` and no `psql`, so no SQL can be executed against `myptlgscewojxsisulwt`. `supabase/RIDE_LIFECYCLE_TEST.sql` is written and ready to paste into the SQL Editor; it prints PASS/FAIL per step and rolls back.

## Anti-fraud checks

| Check | Enforcement | Test written | Live |
|---|---|---|---|
| PIN required (DB, not UI) | `advance_trip('started')` → `PIN_NOT_VERIFIED` | ✅ | ⛔ |
| Wrong PIN returns a value + attempts left | `verify_ride_pin` (0037, unchanged contract) | ✅ | ⛔ |
| 3 wrong attempts → 60s lock | `verify_ride_pin` | ✅ | ⛔ |
| Lockout honoured, then cleared | `verify_ride_pin` | ✅ | ⛔ |
| Min ride duration (2 min) | `TOO_EARLY_TO_COMPLETE` | ✅ (structure) | ⛔ |
| Cannot complete an unstarted ride | `TRIP_NOT_STARTED` / `TRIP_NOT_DELIVERED` | ✅ | ⛔ |
| Cannot complete another captain's ride | `NOT_TRIP_CAPTAIN` | ✅ | ⛔ |
| No two live rides per captain | partial unique index | ✅ (structure) | ⛔ |
| Distance checks (pickup < 200 m, dropoff < 500 m) | **not implemented** — needs PostGIS coordinates on `trip_locations` and a product decision (warn vs block). Recorded as DEBT, not silently added. | ❌ | ❌ |

## What was verified here, and what was not

* ✅ Read the real code and schema (no guessing): `active_trip_screen.dart`, `captain_repository.dart`, `orders_repository.dart`, `offer_and_trip.dart`, `0001`, `0003`, `0009`, `0037`, `0040`.
* ✅ ARB files parse and stay in parity (312 keys each), fallback map regenerated (`dart scripts/gen_l10n_fallback.dart` → 318 lines).
* ✅ Edited Dart files parse (no syntax errors reported).
* ⛔ **`flutter test` cannot run on this machine**: `flutter pub get` fails — `app_links 7.2.2 requires Dart ^3.12.0`, installed SDK is Flutter 3.41.2 / Dart 3.11.0, and there is no `.dart_tool/package_config.json`. The new tests therefore **compile-check only through the analyzer**, they have never been executed.
* ⛔ The migration has not been applied; the live script has not been run.
* ⛔ No click-through on a device or emulator.

## Manual testing needed

- [ ] Apply `0057_trip_lifecycle.sql`, then run `supabase/RIDE_LIFECYCLE_TEST.sql` — all 19 rows PASS.
- [ ] Rebuild with an SDK ≥ 3.50.1 and run `flutter test` (whole suite, not only the new file).
- [ ] On the APK: accept → «لقد وصلت» must change the badge to «وصل نقطة الالتقاء» and the button to «ابدأ التوصيلة».
- [ ] Wrong PIN three times → countdown/lock copy; correct PIN → «جاري التوصيل».
- [ ] «تم التسليم» → confirmation dialog → wallet screen; the balance moves by net earning only.
- [ ] Rider side: the tracking screen must show «وصل الكابتن» at the same moment.
- [ ] Cancel from `accepted` / `arrived` → trip becomes `cancelled` and the captain can accept a new request.

## Bugs found

| # | Severity | Description | Fix |
|---|---|---|---|
| 1 | Critical | `trips` had no `status`; `advance_trip` discarded its `p_status`; every trip read back `accepted`, so «لقد وصلت» changed nothing | 0057 + `Trip.fromMap` timestamp fallback |
| 2 | Critical | Completion called `complete_trip` without `advance_trip('delivered')` → always `TRIP_NOT_DELIVERED` | `CaptainRepository.completeTrip` |
| 3 | High | `complete_trip` charged the commission on every call | ledger-keyed idempotency in 0057 |
| 4 | Medium | Lifecycle RPCs executable by `PUBLIC`/`anon` | revoke/grant in 0057 |
| 5 | Low | `AppException.backend` hid every DB code behind `backend` | `AppErrors.codeOf` scans the cause |

## Verdict

- [x] Root cause identified and fixed in code + schema (no guesswork).
- [x] Anti-fraud rules moved into the database (except the two distance rules, which need a product decision).
- [x] 29 tests written; 19-check live script ready.
- [ ] **Not verified live** — migration, live script and the Flutter suite could not run in this environment.
- [ ] Distance-based fraud rules deliberately deferred.
