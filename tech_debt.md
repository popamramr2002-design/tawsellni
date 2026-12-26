# Technical debt — توصّلني

Living list of what is knowingly deferred. Every item says what is missing, why
it was deferred, what it costs today and what closes it. Add new items with the
next `DEBT-###` id; never delete an item, mark it `Closed` with the step that
closed it.

| id | area | opened | status |
|----|------|--------|--------|
| DEBT-001 | migrations never executed against Postgres (40/40 applied on `myptlgscewojxsisulwt`; 2026-11-26 `verify_all.sql` = 95 checks, 90 OK / 3 WARN / 0 MISSING → **PASS**; 3/5 Edge Functions + the app smoke test still pending) | Step 3 | **Partly closed — 2026-11-26** |
| DEBT-002 | two service catalogues (`service_types` + `services`) | Step 3 | Open |
| DEBT-003 | two payment-settings sources (`payments` JSONB + `payment_*` columns) | Step 3 | Open |
| DEBT-004 | no `parent` value in `user_role`; guardianship derived from `students` | Step 3 | Open |
| DEBT-005 | “تفضيل سائقة” (prefer a female captain) has no column | Step 4 | **Closed — Step 5** |
| DEBT-006 | demo-mode safety data is device-local, not a server row | Step 4 | Open |
| DEBT-007 | Edge Functions send SMS/WhatsApp through placeholders (all 5 deployed 2026-11-26; delivery itself is still a placeholder) | Step 4 | **Open** |
| DEBT-008 | `users.gender` is nullable; unknown accounts see the female-driver switch with a note | Step 5 | Open |
| DEBT-009 | the in-app `/connect` screen links the client only; schema applied 2026-11-21, client still to link | Step 5.5 | **Closed — 2026-11-21** |
| DEBT-010 | no SQL test users (rider + captain) exist for the manual verification scenarios | Step 6 | **Closed — 2026-11-26** |
| DEBT-011 | the four ride screens run on demo data only; `SupabaseRideRepository` is unverified and all four flags default to `false` (repo now selected by `EnvironmentConfig`; integration suite written, never run) | Step 6 | **Partly closed — 2026-11-26** |
| DEBT-012 | shipping screens: integration test added (`test/integration/shipment_repository_integration_test.dart`); REST walk create→read→update→cancel passed on staging; `ship_booking_enabled`/`ship_tracking_enabled` enabled | Step 7 | **Partly closed — 2026-12-20** |
| DEBT-013 | shipping realtime: 8/8 tables published and 4 mutable tables at `REPLICA IDENTITY FULL` (0041); `ship_tracking` now streams **and** polls; the channel itself is still unexercised by a client | Step 7 | **Closed — 2026-11-26** |
| DEBT-014 | 0034 indexes: applied and present 2026-11-23; measured 2026-11-26 (`EXPLAIN ANALYZE`, 10/10 index-backed, 7/7 indexes selected, 0 Seq Scan) — see `supabase/PERFORMANCE_REPORT.md` | Step 8 | **Closed — 2026-11-26** |
| DEBT-015 | grocery screens demo-only, addresses hard-coded; 0035 applied 2026-11-23 (tables + seed exist), RLS unexercised; order tracking screen added 2026-11-26 (`grocery_tracking_enabled`, default off) | Step 8 | **Closed — 2026-11-27** (catalogue→cart→coupon→checkout→tracking read-back runs live in `grocery_e2e_test.dart` 2/2, plus 11 tracking widget tests) |
| DEBT-016 | the grocery cart lives only on the device | Step 8 | Open |
| DEBT-017 | coupon validation is a local list (2026-11-27: `/cart` now asks `validate_promo`; the local list survives only in the demo repository) | Step 8 | **Closed — 2026-11-27** (0050 prices the order server-side and stores the receipt; the client reads totals from the response — receipt total proved independent of a 999 EGP client price) |
| DEBT-018 | a paid school invoice does not move money (school repository now selected by `EnvironmentConfig`; the ledger gap is untouched) | Step 9 | **Partly closed — 2026-11-26** |
| DEBT-019 | the child's phase is a timetable guess, not a live position | Step 9 | Open |
| DEBT-020 | the entrance photo is not wired; the SOS button exists and now writes `emergency_alerts` (Part E), but nothing notifies contacts | Step 9 | **Partly closed — 2026-11-26** |
| DEBT-021 | the seven captain screens run on demo data; `stats()` and the real repositories are unverified (repository now selected by `EnvironmentConfig`) | Step 10 | **Partly closed — 2026-11-26** |
| DEBT-022 | the captain dashboard refreshes by a 15-second poll; no `trips.status` subscription is opened for the captain | Step 10 | **Closed — 2026-11-27** (0051 publishes `offers` with REPLICA IDENTITY FULL; `watchNearbyRequests()` feeds the feed, live insert received over a real rider-JWT socket) |
| DEBT-023 | the ride PIN is checked by `verify_ride_pin` on the server and by a local `1234` in demo; the RPC has never been called from the app (2026-11-27: signature `(p_trip_id, p_pin)` confirmed on the live project, so the call is wired correctly; no trip exists to exercise it) | Step 10 | Partly |
| DEBT-024 | vehicle photos upload to the documents bucket, but no signed preview is shown and the picker is untested on a device | Step 10 | Open |
| DEBT-025 | the eleven new admin pages are unit-tested only (Vitest + mocked Supabase); no E2E, no real session, no upload exercised (2026-11-27: a live `admin-test` session rendered all 21 converted pages; file upload still unexercised) | Step 11 | Partly |
| DEBT-026 | service, vehicle and school images live in public buckets, so anyone with a URL can read them | Step 11 | Open |
| DEBT-027 | reports aggregate client-side over up to 5,000 rows (heatmap, top captains, service split) | Step 11 | Open |
| DEBT-028 | pricing rules, tier multipliers and notification channels are saved in `app_settings` but the Flutter app still reads its built-in constants (pricing + commission read the row since 2026-11-26; channels still have no sender) | Step 11 | **Closed — 2026-11-26** |
| DEBT-029 | the three integration suites exist, compile and are skipped by default; they have never run against the project (no staging build / live session) | Phase 12 Part D | **Closed — 2026-11-27** (shared_preferences mock added in `live_backend.dart`; all 6 tests pass against `myptlgscewojxsisulwt`: ride create→read→watch→cancel + governorate list, safety load→save→reload, grocery list→order→read + own-orders RLS) |
| DEBT-030 | the seven E2E scenarios are documented, not executed; no staging build exists, and the performance plans were measured at ~0 rows | Phase 12 Part E | **Partly closed — 2026-11-27** (the three repository integration suites now run and pass against the live project; the seven full end-to-end click-through scenarios in `E2E_SCENARIOS.md` still need a staging build + two real sessions) |
| DEBT-031 | the app's SOS wrote only `requests.sos_triggered_at`, so the admin `emergency_alerts` queue was always empty (alert insert added 2026-11-26; no live SOS has produced one yet) | Phase 12 Part E | **Closed — 2026-11-27** (live SOS E2E 2/2: alert row + `sos_triggered_at` once, acknowledged→resolved observed by the rider stream) |
| DEBT-032 | `shipments` has no `sender_id` column (it is `rider_id`); 0042 adds the read-only `shipments_v` view with `sender_id` as an alias, measured 2026-11-26 | Phase 12 Part E | **Closed — 2026-11-26** |
| DEBT-033 | «سائقات فقط» (`female_driver_only`) was stored and computed but never enforced; 0043 makes `captain_accept_request` reject a non-female-verified captain, measured 2026-11-26 | Phase 12 Part E | **Closed — 2026-11-27** (UI half landed: 0052 `count_eligible_captains` + availability banner + captain-rejection copy; 6 widget + 3 live tests) |
| DEBT-034 | h3 is not available on the project; spatial search is PostGIS `geography` + GiST (0044), measured 2026-11-26 | Phase 12 Part F | **Closed — 2026-11-26** |
| DEBT-035 | the k6 load test exists but has never run (no staging environment) | Phase 12 Part F | Open |
| DEBT-036 | no Upstash Redis account; rate limiting fails open until `UPSTASH_REDIS_URL`/`TOKEN` exist | Phase 12 Part F | Open (user) |
| DEBT-037 | no Sentry DSN; the reporter is a no-op and errors are only logged | Phase 12 Part F | Open (user) |
| DEBT-038 | i18n is structure only: 18 ARB keys, every existing screen still hard-codes Arabic | Phase 12 Part F | **Closed — 2026-11-27** (211 keys/locale, 12 screens migrated; rest tracked by DEBT-052) |
| DEBT-039 | evaluate an in-app h3 cell store only if PostGIS matching becomes the bottleneck | Phase 12 Part F | Open (low) |
| DEBT-040 | Supabase Pro + 8 vCPU/32 GB compute add-on not purchased; the 5,000-driver target depends on the upgrade (ADR-001) | Phase 12 Part F | Open (user) |
| DEBT-041 | admin 2FA: enrolment, TOTP verify, lockout, recovery codes and `is_admin()` enforcement shipped in 0047; the sessions list moved to DEBT-046 | Phase 12 Part F | **Closed — 2026-11-27** |
| DEBT-042 | 38 `select()` (implicit `*`) call sites predate ADR-006 (reconciled to 42; all converted to shared per-table `const` column lists 2026-11-27 — `grep` 0, analyze clean, 893 tests pass) | Phase 12 Part F | **Closed — 2026-11-27** |
| DEBT-043 | GDPR account deletion implemented in 0048 (`delete_my_account`, 30-day grace, purge + tombstone) | Phase 12 Part F | **Closed — 2026-11-27** |
| DEBT-044 | no backup restore has been executed; RTO 1 h / RPO 5 min are targets, not measurements | Phase 12 Part F | Open |
| DEBT-045 | screen-reader and full-app contrast audit not run (needs a device) | Phase 12 Part F | Open |
| DEBT-046 | admin sessions are still issued on the password alone (2FA gates data via `is_admin()`, not the token); no login proxy, no sessions list, enrolment not mandatory | Phase 12 Part F follow-up | Open |
| DEBT-047 | deletion does not remove Storage objects; tombstoned accounts keep a `deleted-<uuid>` phone and cannot self-restore | Phase 12 Part F follow-up | Open |
| DEBT-048 | the admin `/security` page and the Flutter delete dialog are compiled and typechecked, not clicked through (2026-11-27: admin pages clicked under a live session; the Flutter deletion dialog still is not) | Phase 12 Part F follow-up | Partly |
| DEBT-049 | no Postgres views over the wide/sensitive tables (`requests`, `school_subscriptions`, `trips`, `students`); column limits are enforced in Dart only, so a forgotten implicit select could still read a new column | Phase 12 Part F follow-up | Open |
| DEBT-051 | UI click-through is not automated: 11 golden baselines at 360×800 + RTL/semantics suites exist, but no test taps a real screen on a device/emulator | Phase 12 Part G | Open |
| DEBT-052 | 2,662 Arabic literals across 161 `lib/` files are outside the ARB (mostly unaffected screens); guard prevents growth, translation continues screen by screen | Phase 12 Part H | Open |
| DEBT-053 | no offline banner in the UI: `offlineBanner` key exists and repositories surface `network`, but no global listener renders it | Phase 12 Part H | Open |
| DEBT-054 | contrast audit (4.5:1 / 3:1) is still manual — palette values were not measured by a tool (feeds DEBT-045) | Phase 12 Part H | Open |
| DEBT-050 | 21 `select('*')` sites remain in the admin dashboard (`admin/app`, `admin/components`, `admin/lib`) — the same class of read DEBT-042 removed from `lib/` | Phase 12 Part F follow-up | Closed — 2026-11-27 |

---

## DEBT-001 — Migrations 0001–0036 ran on a real Postgres; verification is incomplete

**What:** every migration in `supabase/migrations/` is verified structurally by
`test/migrations_test.dart` (tables, columns, RLS, seeds, idempotency) and has
never been executed against a database. There is no local Postgres, no Supabase
CLI project and no staging environment in this repository's toolchain.

**Why:** the project has no provisioned Supabase instance yet
(`AppConfig.hasSupabase` is false, so the app runs in demo mode).

**Risk:** a real run may reject something the text checks cannot see:

- `check` constraints whose values or numeric ranges collide with existing rows
  (e.g. `requests.tier` default `'intra'`, `app_settings.font_scale` 0.80–1.60);
- the `do $$ … exception when duplicate_object` guards around named constraints
  and enum types (they are correct for a clean run, but a *differently* named
  object from an older manual fix would collide);
- policy name collisions on tables that already have policies in another schema
  file (`app_settings`, `schools`);
- trigger recreation on `user_safety_settings`, `services`, `payment_methods`,
  `school_routes`, `students`;
- `service_types.service_id` backfill (0031) matching no row when `scope` values
  differ from the 0004 seed;
- index creation cost on a populated `requests` / `notifications` table.

**First run — 2026-11-21 (partly closes this item):** all 32 migrations were
executed on project `myptlgscewojxsisulwt` through the dashboard SQL Editor using
the single generated file `supabase/APPLY_ALL.sql` (migrations 0001…0032 in
order + their `supabase_migrations.schema_migrations` rows + 
`verify_migrations.sql`, regenerated by `bash scripts/build_apply_all.sh`). No
red error, 32 rows recorded — so the schema exists on a real Postgres and a
later `supabase db push` will not re-apply it. What still keeps this item Open:
the literal `result = OK — المخطط جاهز` row, the five Edge Functions, and the
three manual scenarios (§4–§6 of the checklist).

**Phase A.5 checkpoint:** `supabase/config.toml` is committed, and the run is
scripted as a checklist in `supabase/VERIFICATION_CHECKLIST.md` (link → push →
verify → deploy → 3 manual scenarios → realtime → debt).
`supabase/TROUBLESHOOTING.md` covers the ten failures most likely on a first run.
None of this executes anything by itself: **DEBT-001 stays Open** until the
checklist's sign-off is filled.

**Status 2026-11-22 (Step 6 override):** the schema half is done (32/32 applied,
32 rows recorded), but `supabase/verify_migrations.sql` was **not** run to
completion — no `result = OK` grid and no §6 scenario was produced. The author
stopped at the SQL *test-user* script (uuid placeholders, `instance_id`), which
is recorded as DEBT-010, and Step 6 was then built in demo mode. Edge Functions:
2 of 5 are live and answered real requests (see §5 of the checklist), the other
three are still undeployed.

**Step 5 helper (not a fix):** `supabase/verify_migrations.sql` now checks every
promised table, column, seed row, index, trigger, RPC, RLS flag and policy in one
run, and `supabase/TESTING_GUIDE.md` documents the staging run, the RLS
scenarios, the write-path checks and the rollback. Both are only *text* until
someone runs them.

**Closes with:** `supabase db push` (or `psql -f` in order) against staging, then
`psql -f supabase/verify_migrations.sql` green, then `deno test
supabase/functions` with the real project, then a smoke test of the new screens
against it. Until then the migrations are “reviewed, not executed”.

**2026-11-23 — 0033–0036 applied, this item partly closes:** the four remaining
migrations were executed on `myptlgscewojxsisulwt` through the Management API
(`POST /v1/projects/{ref}/database/query`, which is the same SQL Editor the
earlier 32 used), in order, with no error: 0033 returned an empty result, 0034
returned its seven index rows (so `idx_vehicles_captain_unique` was created and
the duplicate-captain guard did **not** fire), 0035 and 0036 were silent. The
four versions were then recorded in `supabase_migrations.schema_migrations`
(`on conflict do nothing`), so the table now holds 36 rows and a later
`supabase db push` will not re-apply them.

Before → after, measured on the project:

| counter | before | after | delta |
|---|---|---|---|
| `pg_tables` (public) | 42 | 50 | +8 (the new tables) |
| `pg_indexes` (public) | 104 | 137 | +33 = 21 named + 12 implicit (PK/unique) |
| `pg_policies` (public) | 102 | 120 | +18 |
| `pg_proc` (public) | 35 | 67 | +`pay_school_invoice` + 31 from `pg_trgm` |
| `grocery_categories` / `grocery_products` | — | 6 / 20 | seed applied |

`supabase/verify_0033_to_0036.sql` was written for this run and executed: **83
checks, 83 OK, 0 MISSING** (8 tables, 16 columns, 21 indexes, 18 policies, 8
RLS flags, the RPC + its grant, 3 realtime rows, 4 migration rows, 2 seed
counts, `pg_trgm`).

**0037 (Step 10), applied the same day:** three `vehicles` photo columns, the
`verify_ride_pin` RPC (granted to `authenticated`, `security definer`) and six
`captain_*` flags seeded `false`; `supabase/verify_0037.sql` reports **13/13 OK**
and `schema_migrations` now holds 37 rows.

What still keeps DEBT-001 Open: the older `verify_migrations.sql` was not re-run
end to end, `validate-pin` / `trigger-sos` / `share-ride` are still not deployed
(DEBT-007), and no user-written scenario has been executed against the project —
which needs the test accounts in DEBT-010.

**2026-11-26 — Phase 12 Part A: schema verification closed, the item stays
Partly closed.** `supabase/verify_all.sql` (95 checks, read-only, ten sections)
was run against `myptlgscewojxsisulwt`: **90 OK / 3 WARN / 0 MISSING → VERIFICATION
RESULT: PASS**. Measured: 50 public tables, 138 indexes, RLS enabled on 50/50
tables, 6/6 RPCs, 23 `*_updated_at` triggers, the seven seed sets, 8/8 realtime
tables, 3/3 storage buckets. The three WARNs are deliberate and explained in the
`actual` column: `shipments` has 25 designed columns (the spec asked 30+), only
16 indexes use the `idx_*` prefix (the project names indexes
`<table>_<column>_idx`; the total is 138), and `otp_requests` has RLS on with
zero policies because only the service role touches it.

The first run found **seven MISSING** rows — 0 governorates, 0 neighborhoods, and
five tables absent from the `supabase_realtime` publication (`requests`, `trips`,
`messages`, `notifications`, `emergency_alerts`). They are closed by
`supabase/migrations/0040_governorates_and_realtime.sql` (idempotent seed + guarded
`alter publication`), applied and recorded the same day (`schema_migrations` now
holds 40 rows), so a re-run of `verify_all.sql` reports PASS. `APPLY_ALL.sql` was
regenerated (40 migrations, 242,534 bytes).

RLS was exercised with the four accounts from DEBT-010, through PostgREST with a
real password session: `rider-test` reading `captain-test`'s `users` row and
`captain_profiles` row → **0 rows** (own row → 1); the same for `captain-test`
reading the rider's account and wallet → **0 rows**; `admin-test` reading `users`
→ **5 rows** (admin, captain, rider). Denial is real, not a blanket empty result.

`supabase/TESTING_GUIDE.md` now carries the full path (prerequisites → fresh
setup → `verify_all.sql` → test users → realtime → the two measured RLS
scenarios → write-path checks → rollback) with those numbers.

**What still keeps this item from `Closed`:** three of five Edge Functions are
undeployed (DEBT-007) and the Flutter app has never been pointed at the project
(the four ride flags are `false`, DEBT-011). Both are outside the migrations
half, which is now verified by measurement rather than by reading SQL text.

---

## DEBT-002 — Two service catalogues coexist

**What:** `services` (0026) is the new, dynamic catalogue the home grid and the
dashboard will read. `service_types` (0001, seeded in 0004) still owns pricing
(`base_fare`, `per_km`, `per_min`, `min_fare`, `variants`) and is referenced by
`requests.service_type_id`.

**Why:** replacing the pricing table in one step would break every request row,
the SQL `suggest_price()` helper and `PricingEngine` in the app at once.

**Bridge shipped:** `service_types.service_id` (nullable FK, 0031) plus a
backfill by `scope`, so a row can point at its service without changing reads.

**Closes with:** make `services` the only catalogue (pricing moves into
`service_pricing` keyed by service + city), migrate `requests.service_type_id`
to `service_id`, then drop `service_types` in Phase I after every screen reads
the new id. Owner: Step 5 planning.

---

## DEBT-003 — Two payment-settings sources

**What:** `app_settings.payments.enabled` (JSONB array, 0018/0021) is what the
app reads today. 0028 added 15 `payment_<code>` boolean columns and a
`payment_methods` table.

**Why:** the old JSONB row is written by the dashboard and read by the wallet
screens; switching the reader and the writer in the same release risks charging
flows pointing at a disabled method.

**Bridge shipped:** `lib/features/wallet/data/payment_settings_repository.dart`
reads the `payment_*` columns first and falls back to the JSONB array when those
columns are absent (a database that has not run 0028 yet). Nothing consumes it —
existing payment code is untouched.

**Closes with:** point the wallet/deposit screens at the new repository, make
the dashboard write both sources for one release, then remove the JSONB array
(Step 5).

---

## DEBT-004 — `user_role` has no `parent`

**What:** guardians are users whose role is `rider`; the parent experience is
derived from owning `students` rows.

**Why:** adding a value to the enum means every policy that compares
`role = 'rider'` or `role = 'captain'` needs review, across 22 migrations.

**Bridge shipped:** `public.is_parent()` (0031) — `true` when the signed-in user
is the guardian of at least one student. RLS for `students`, `school_invoices`
and the parent shell can use it without touching the enum.

**Closes with:** a dedicated role only if the product needs a parent account
that is not also a rider; otherwise close this item as “by design”.

---

## DEBT-005 — “تفضيل سائقة” has no column — **Closed in Step 5**

**What it was:** the safety UI script asks for a “prefer a female captain”
switch. `user_safety_settings` (0024) had eleven columns and none expressed that
preference: `verified_captains_only` means *verified documents*, not gender.

**Why it was deferred:** it is not a UI-only switch — it needs a captain-side
gender fact, a matching rule and a policy for “no female captain online”.

**What Step 5 shipped (migration `0032_tier_and_female_driver.sql`):**

- `users.gender` (`male` | `female`, nullable) and the rider's
  `user_safety_settings.female_driver_only` (boolean, default false);
- `captain_profiles.is_female_verified` + `female_verification_doc_url`, plus a
  partial index on `(is_female_verified, docs_verified)`;
- `eligible_captains_for_ride(p_rider_id, p_ride_id)` — `SECURITY DEFINER STABLE`,
  the single place the rule lives: preference on → only
  `is_female_verified and docs_verified and active`, otherwise every verified
  captain;
- the app side: `SafetyToggle.femaleDriverOnly` (12th column, 11th user-facing
  switch), `SafetyToggle.visibleFor(gender)` (women and unknown-gender accounts
  see it, men do not), the “متاح فقط للنساء” note for unknown gender, and the
  matching Arabic label/description/icon.

**Residual risk:** when no verified female captain is online the RPC simply
returns fewer captains; the “extend the search?” prompt belongs to the booking
screen (Step 6). `users.gender` is nullable — see DEBT-008.

**Verified by:** `test/migration_0032_test.dart` (SQL contract),
`test/female_driver_toggle_test.dart` (model + screen + panel by gender). Not
executed against Postgres — that is DEBT-001.

---

## DEBT-008 — `users.gender` is nullable

**What:** the female-driver preference may only be offered to women, so the
profile needs a gender. Existing accounts have none, and Step 5 deliberately
did **not** add a gender field to the profile form (it would have meant touching
screens outside the step's scope).

**Today:** `AppUser.gender` is read from `users.gender`; with `null` the Safety
screen shows the switch **with** the “متاح فقط للنساء — أكمل ملفك الشخصي” note
instead of hiding it, so the feature stays discoverable.

**Cost:** an account whose gender is unknown can switch it on and then get the
normal (non-female-only) captain list until a profile update fills the column —
the RPC does not know the rider's gender, only the preference.

**Closes with:** a gender selector in the profile edit screen (Step 6/7) and,
for accounts created before 0032, a backfill from the KYC document already
collected from captains. Until then the note is the honest fallback.

---

## DEBT-006 — Demo-mode safety data is device-local

**What:** without Supabase, `DemoSafetyRepository` persists to
`SharedPreferences` under `safety_settings_demo_<user>`, so it survives an app
restart on that device. It is not a server row and does not sync anywhere.

**Why:** demo mode has no backend by definition.

**Risk:** someone reviewing demo mode may believe the eleven columns exist and
are being written. They are not — `SupabaseSafetyRepository` is the only writer,
and it is never constructed while `AppConfig.hasSupabase` is false.

**Closes with:** nothing; it disappears the moment real credentials are set.
Recorded so the difference is never mistaken for a bug.

---

## DEBT-007 — Edge Functions notify through placeholders

**What:** `trigger-sos` and `share-ride` build the SMS/WhatsApp payload and log
it, but no provider is called: no Twilio, no Meta Cloud API call, no retries.

**Why:** the brief forbids adding a paid provider before the messaging account
exists; the payload shape is what matters for the rest of the flow.

**Today:** the functions return `sms_queued: false` / `delivery: 'placeholder'`
so callers and tests can see that delivery did not happen. Nothing claims it
did.

**Status 2026-11-22:** `request-otp` and `verify-otp` are deployed and verified
over HTTP (`OTP_DEBUG=true` skips the provider by design); `validate-pin`,
`trigger-sos` and `share-ride` — the three that still carry placeholder
delivery — are not deployed. The app therefore keeps the in-screen SOS
confirmation (2-second press → dialog → SnackBar) rather than calling
`trigger-sos`.

**2026-11-26 — Phase 12 Part B: deployment done, delivery still the debt.**
All five functions are deployed and `ACTIVE` on `myptlgscewojxsisulwt`
(`supabase functions list`): `validate-pin`, `trigger-sos` and `share-ride` at
version 3, `request-otp` / `verify-otp` at version 2.

Unit tests (`deno test`, one folder each): **22 passed, 0 failed** —
`validate-pin` 8, `trigger-sos` 6, `share-ride` 8, after adding a 500-path case
to each.

End-to-end over HTTP with a real row (`rider-test`, then cleaned up:
0 rides / 0 alerts / 0 notifications left):

| call | result |
|---|---|
| `validate-pin` wrong PIN | 200 `valid:false`, `attempts_left:2` |
| `validate-pin` correct PIN | 200 `valid:true`, counter cleared |
| `share-ride` | 201 with token + `https://tawsellni.app/track/<ride>?t=<token>`, `requests.shared_with` updated |
| `trigger-sos` | 201, `emergency_alerts` row created, `admins_notified:2`, `delivery:placeholder_only` |

Error matrix measured on the deployed functions: 401 without a token, 405 on
GET, 422 `ride_id_required` / `pin_invalid` / `invalid_lat` / `invalid_phone`,
404 `ride_not_found`, 200 on the CORS preflight.

**Bug found by that matrix and fixed:** `trigger-sos` answered **500** for an
unknown ride. Its `loadRide()` used a PostgREST embed
`user_safety_settings(emergency_contacts)` on `requests`, but those tables have
no foreign key between them (both reference `users`), so the query threw before
the 404 branch. It is now two queries, and every dependency call in the three
functions returns `500 {"error":"server_error"}` instead of an unhandled
rejection. The placeholder `sendMessage` also stopped logging the contact phone
and the message body (personal data in platform-retained logs).

`supabase/functions/DEPLOYMENT.md` records all of it: prerequisites, the secrets
each function *actually* reads (Twilio is **not** read today — no provider call
exists), deploy commands, the measured curl matrix, logs, troubleshooting.

**What still keeps DEBT-007 Open:** `sendMessage` in `trigger-sos` and
`share-ride` still returns `false` without calling a provider, so both reply
`delivery:"placeholder_only"`. Closing it is exactly one function body per
function plus the provider secret. `request-otp` / `verify-otp` still have no
unit tests (single `Deno.serve` handler, client built inline).

**Closes with:** choosing a provider, adding its secret through the project
secrets flow, and replacing the single `sendMessage` dependency implementation
(the function signatures do not change).

---

## DEBT-009 — `/connect` links the client, not the database

**What:** the `/connect` screen takes the Project URL and the anon/publishable
key, tests them with one read-only REST call, stores them in `SharedPreferences`
and restarts the SDK. It cannot create tables, push migrations or deploy Edge
Functions — those need server-side credentials (a database password, or an
account token for the Management API) and are operations the anon key must not be
able to perform.

**Why:** asking a phone for the database password would be far worse than
asking a developer to run one command.

**Risk:** someone links the app, sees `schemaMissing` (or empty lists) and
thinks the app is broken. The probe message says "نفّذ supabase db push", and the
checklist keeps both halves explicit. That is why DEBT-001 stays Open.

**Closed 2026-11-21:** both halves are in place for `myptlgscewojxsisulwt` — the
32 migrations went in through the dashboard SQL Editor (`supabase/APPLY_ALL.sql`,
no terminal, token or database password), and `/connect` accepted the project URL
+ publishable key (probe `ok`, save reported «تم ربط المشروع …»). The screen still
cannot create tables, and that stays by design: `APPLY_ALL.sql` is the no-terminal
way to do it, and the checklist keeps saying so.

Found while linking, and fixed: release builds strip the `assert` behind
`Supabase.instance`, so the “is the SDK started?” probe answered *true* on an SDK
that was never started and the following `dispose()` threw «تعذّر تشغيل الاتصال».
`backend_connector.dart` now probes `Supabase.instance.client` (a `late` field,
throws in every build mode).

**Closes with:** `bash scripts/supabase_link.sh` (with the CLI link, with only
`SUPABASE_DB_URL` when no account token exists, or with only
`SUPABASE_ACCESS_TOKEN` + `SUPABASE_PROJECT_REF` through the Management API when
the database password is unknown) — or the manual steps in
`supabase/VERIFICATION_CHECKLIST.md` — being run once against the project the app
points at.

---

## DEBT-010 — No SQL test users for the manual verification scenarios

**Status: Closed — 2026-11-26.** `supabase/SEED_TEST_USERS.sql` was applied to
`myptlgscewojxsisulwt` and `supabase/verify_test_users.sql` reports **16/16 OK**.

**What was missing:** §6 of `supabase/VERIFICATION_CHECKLIST.md` needs a female
rider, a verified female captain and a verified male captain (plus a
fourth-contact rider for 6.3). The earlier script kept failing on its `uuid`
placeholders and on the `auth.users` `instance_id`/identity columns, so none of
those accounts existed; the only real account was the synthetic
`+201000000001` that the OTP check created.

**What exists now** — password: whatever you set in `app.seed_password` for all four, e-mail confirmed,
`auth.identities` e-mail row present (GoTrue finds e-mail accounts through it):

| account | phone | role | uuid |
|---------|-------|------|------|
| `rider-test@tawsila.local` | `+201000000010` | `rider` | `95f920d7-e480-0873-46c5-64920fe5a4cb` |
| `captain-test@tawsila.local` | `+201000000011` | `captain` | `827840aa-385d-aed3-0954-7e095687ca8e` |
| `parent-test@tawsila.local` | `+201000000012` | `rider` (guardian) | `ca808d49-ada1-7583-af72-5535ea9cc6fa` |
| `admin-test@tawsila.local` | `+201000000013` | `admin` | `0bb28d5f-04e0-f378-f7e2-9ca81483af4e` |

`captain-test` has a `captain_profiles` row with `active`, `docs_verified` and
`is_female_verified` all true. `parent-test` owns two `public.students` rows
(`students.school_id` is NOT NULL, so the seed keeps its own school
`مدرسة اختبار — Tawsila Test`); it stays a `rider` because `user_role` has no
`parent` value (DEBT-004) and guardianship is derived by `is_parent()`.

**Proof:** `verify_test_users.sql` → 16/16 OK (both tables per account,
`captain_profiles`, 2 students, 4 `user_safety_settings` rows, 4 e-mail
identities, `role_selected`, and `eligible_captains_for_ride()` returning
`captain-test`). Password sign-in (`POST /auth/v1/token?grant_type=password`)
returned 200 for all four. A second run of the seed left every count unchanged
(4 test users, 2 students, 1 captain profile, 4 safety rows), so it is safe to
re-run.

**Not covered by this closure:** scenarios 6.1–6.3 of the checklist have not
been walked yet, and the app's four ride flags are still `false` (DEBT-011). The
accounts exist and can sign in; the flows through them are still unproven.

---

## DEBT-011 — Ride screens run on demo data only

**What:** Step 6 shipped `RideBookingScreen`, `RideTrackingScreen`,
`RideChatScreen` and `RideRatingScreen`, and `SupabaseRideRepository` compiles
against `requests` + `trips` + `messages`. In practice every screen reads
`DemoRideRepository` (three seeded rides: pending / accepted / completed, one
demo captain, five chat messages, offline) because the four flags —
`ride_booking_enabled`, `ride_tracking_enabled`, `ride_chat_enabled`,
`ride_rating_enabled` — default to `false`, and turning them on shows the demo
backend until real credentials exist.

**Why:** the booking flow needs a live captain, a PIN check and a realtime
channel; none of that is verified yet (DEBT-001, DEBT-007, DEBT-010).

**Cost — what is *not* proven:**

- `SupabaseRideRepository` has never run against the project: the request insert,
  the `trips` row lookup (`accepted_at`/`started_at`/`arrived_at`),
  `_serviceTypeId`'s `inside_city`/`travel` codes, and the message insert are
  code-reviewed only;
- `.stream()` realtime is unverified by a client. `messages` and `requests` *are*
  published as of 2026-11-26 (0040) and `requests` is at `REPLICA IDENTITY FULL`
  (0041), so the channel *should* deliver — but no subscription has ever been
  opened, and the 3-second poll remains the fallback if it does not;
- `trigger-sos` and `validate-pin` are not deployed (DEBT-007), so SOS and the
  PIN check are UI-only;
- the rating screen's tags, tip and comment have no columns in `messages` /
  `trips` yet, so a real submit would drop them.

**Closes with:** DEBT-001 + DEBT-007 + DEBT-010, then turning on
`ride_booking_enabled` in `app_settings` on staging and walking booking →
tracking → chat → rating with a real captain account.

**2026-11-26 — Phase 12 Part D: partly closed.** `rideRepositoryProvider` now
picks `SupabaseRideRepository` whenever `EnvironmentConfig.useBackend` is true
(`--dart-define=ENV=staging|production`, or a project linked from `/connect`),
credentials exist and a user is signed in — the same guard as before plus the new
environment switch; otherwise it still returns `DemoRideRepository`. The full
create → read → watch → cancel path is written as
`test/integration/ride_repository_integration_test.dart` (tagged `integration`,
skipped by `dart_test.yaml`). It **compiles** (`flutter analyze`: 0 issues, and
the whole unit/widget suite runs: 840 passed / 3 skipped integration suites),
**but it has never run** against the project: no staging build and no live
session. The flags themselves are still `false`, so nothing visible changed.


---

## DEBT-012 — Shipping screens run on demo data only

**What:** Step 7 shipped `ShippingBookingScreen` (`/ship`) and
`ShipTrackingScreen` (`/ship/tracking/:id`), and `SupabaseShipmentRepository`
compiles against `shipments` + `shipment_checkpoints` (migration 0033). In
practice every screen reads `DemoShipmentRepository` (two seeded shipments: one
`intra` parcel still `pending`, one `inter` freight already `in_transit` with a
demo carrier) because `ship_booking_enabled` and `ship_tracking_enabled` both
default to `false`, and migration 0033 has not been applied to
`myptlgscewojxsisulwt`.

**Why:** the freight flow needs a real carrier, real checkpoint writes, proof of
delivery uploads and a verified realtime channel — none of that exists yet
(DEBT-001, DEBT-007, DEBT-010).

**Cost — what is *not* proven:**

- `SupabaseShipmentRepository` has never run against the project: the shipment
  insert, the `add_ons` array, the checkpoint insert (wrapped in `try/catch`, so
  a deployment without 0033 silently loses the first checkpoint), the carrier
  lookup through `users` + `vehicles`, and the stream queries are code-reviewed
  only;
- `shipments.price` is stored as the quoted total but `serviceFee` is **not**
  persisted, so a reloaded shipment shows `serviceFee: 0` (the price card is
  only drawn from the local quote, so nothing visible breaks today);
- proof of delivery is a UI placeholder: the demo hands back a `demo://` URL and
  the card renders an icon; there is no upload path or bucket policy;
- the support button opens `/support` (the existing support screen), not a
  shipment-scoped chat thread;
- no carrier-side screen accepts, picks up or delivers a shipment; `advance()`
  exists on the demo repository only.

**2026-11-23:** 0033 is applied — `shipments` (30 columns) and
`shipment_checkpoints` (6) now exist on `myptlgscewojxsisulwt` with RLS on and
their five indexes, and both are in the realtime publication. The repository is
still unexercised: no shipment row has ever been written or read by the app, so
this item stays Open.

**Closes with:** DEBT-001 + DEBT-013, then turning both `ship_*` flags on in
`app_settings` on staging (see `supabase/enable_feature_flags.sql`) and walking
booking → tracking → checkpoints → proof with a real carrier account.

**2026-11-26 — Phase 12 Part D: partly closed.** `shipmentRepositoryProvider`
follows `EnvironmentConfig.useBackend` the same way; `SupabaseShipmentRepository`
is selected on staging with a signed-in user, `DemoShipmentRepository` otherwise.
The repository still has not written or read a row, so nothing about its columns
or policies is proven.

---

## DEBT-013 — Shipping realtime is unproven and has no polling fallback — **Closed 2026-11-26 (manual channel test still owed)**

**What:** `shipmentByIdProvider` reads `SupabaseShipmentRepository.watchShipment`,
which is a plain `.stream()` on `shipments`. Unlike the Step 6 ride provider there
is **no 3-second `Timer.periodic` fallback**, so a deployment where
`shipments`/`shipment_checkpoints` are not in the `supabase_realtime` publication
shows the initial fetch and then a frozen timeline.

Migration 0033 adds both tables to the publication (guarded, idempotent), but the
migration has not been applied yet, and the realtime channel itself has never
been exercised.

**Why:** the spec asked to add the publication rows with the migration and to
keep the shipping flags off until Phase 12; the fallback was only mandated for
the Step 6 ride stream.

**Cost:** a rider on a project at migration ≤ 0032 sees a shipment that never
moves until the screen is reopened. Nothing crashes: the stream simply never
emits again.

**Closes with:** applying 0033 (`supabase/APPLY_ALL.sql` regenerated through
`scripts/build_apply_all.sh`), confirming both tables appear in
`pg_publication_tables` for `supabase_realtime`, and adding a poll fallback to
`shipmentByIdProvider` if the channel cannot be relied on (same shape as
`rideLiveProvider`).

**2026-11-23:** the first half is done — 0033 is applied and
`shipments`, `shipment_checkpoints` (plus `grocery_orders` from 0035) were
confirmed in `pg_publication_tables` for `supabase_realtime`. The channel itself
still has not been opened by any client, and the 3-second fallback is still
missing, so this item stays Open with a smaller surface.

**2026-11-26 — Phase 12 Part C: closed.** The three conditions were measured on
`myptlgscewojxsisulwt`, not assumed:

1. **8/8 published** — `requests`, `trips`, `shipments`,
   `shipment_checkpoints`, `messages`, `notifications`, `grocery_orders`,
   `emergency_alerts` all appear in `pg_publication_tables` for
   `supabase_realtime` (the five missing ones were added by 0040).
2. **Identity correct** — every one of them was `relreplident = 'd'` (DEFAULT),
   which leaves `old_record` empty for an `UPDATE` filtered on a non-key column.
   `supabase/migrations/0041_realtime_identity.sql` now sets `REPLICA IDENTITY
   FULL` on the four mutable tables (`requests`, `shipments`, `grocery_orders`,
   `emergency_alerts`) and leaves the four append-only ones at DEFAULT. It is a
   `do $$` guard on `relreplident <> 'f'` (the syntax has no `IF NOT EXISTS`) and
   a second run is a verified no-op. Applied and recorded: `schema_migrations`
   = 41 rows, `APPLY_ALL.sql` regenerated (41 migrations, 244,320 bytes).
3. **Fallback present** — `shipmentLiveProvider` (new) and
   `shipmentByIdProvider` (kept for direct callers) both select stream vs
   3-second poll on `realtime_enabled`, and
   `lib/core/realtime/poll_fallback.dart` hands a *failed* channel over to the
   poll automatically. `ShipTrackingScreen` and `currentShipmentProvider` read
   those providers. The same error fallback was added to `rideLiveProvider` and
   `rideMessagesProvider`, which had the flag but no error handover.

`supabase/REALTIME_GUIDE.md` documents the model, the identity table, RLS
interaction, the fallback matrix and the failure table.

**What is still not proven:** no client has subscribed. The Dart side now
compiles (`flutter analyze`: 0 issues; `flutter test`: 840 passed, the three
integration suites skipped), so the providers are no longer "reviewed, not
compiled" — but §5 of the guide (open the screen, write a row from SQL, watch it
arrive, then flip `realtime_enabled` and repeat) is still owed. That is the same
gap as DEBT-012 (turning the `ship_*` flags on against the project), not a schema
gap.

---

## DEBT-014 — Migration 0034 indexes are applied but unmeasured

**What:** `supabase/migrations/0034_performance_indexes.sql` adds seven indexes
(`idx_trips_captain_accepted`, `idx_trips_captain_completed`,
`idx_ratings_to_user_created`, `idx_ratings_from_user`, 
`idx_complaints_from_user_created`, `idx_market_orders_request`, and the guarded
unique `idx_vehicles_captain_unique`). None of them exists on the project yet:
the migration has never been pushed to `myptlgscewojxsisulwt`, and there is no
`EXPLAIN (ANALYZE, BUFFERS)` output for the queries they target.

`idx_vehicles_captain_unique` is also a functional fix, not only an index: the
`vehicles.upsert(onConflict: 'captain_id')` in `documents_repository.dart` fails
with Postgres 42P10 until a unique index on `captain_id` exists. The migration
guards it with a duplicate-row check and a `raise warning`, so on a database with
two vehicles for one captain it is skipped silently and the bug stays.

**Why:** the audit was written against the repository only; there is no database
access from the development environment, and the owner asked for the index work
before Step 8 so later features could rely on the schema.

**Cost:** nothing breaks, but the whole audit is a claim rather than a
measurement, and the vehicle upsert keeps failing on a real backend.

**Closes with:** applying 0001→0034 (`bash scripts/build_apply_all.sh`, then the
SQL editor or `supabase db push`), running the verification query at the end of
0034 to confirm all seven rows in `pg_indexes`, checking the duplicate warning,
and recording `EXPLAIN (ANALYZE, BUFFERS)` plans with synthetic volume for the
seven target queries.

**2026-11-23 — indexes half done:** 0034 is applied and all seven indexes exist
on `myptlgscewojxsisulwt` (verified by name and `indexdef` in
`verify_0033_to_0036.sql`). `idx_vehicles_captain_unique` was created, so
`saveVehicle()`'s `upsert(onConflict: 'captain_id')` no longer risks 42P10 on
this project. What remains is the measurement: no `EXPLAIN (ANALYZE, BUFFERS)`
plan exists for any of the seven queries, and the project has no synthetic
volume to measure with — so the audit is still an argument, not a measurement.

**2026-11-26 — measured, closed (Phase 12 Part E):** sixteen `EXPLAIN ANALYZE`
statements were run against the project through the Management API and recorded
in `supabase/PERFORMANCE_REPORT.md`:

- the ten target queries are **10/10 index-backed, 0 `Seq Scan`** (6 Index Scan,
  4 Bitmap Index Scan; 0.085–5.664 ms, and the 5.6 ms outlier is planning time on
a cold cache);
- **all seven 0034 indexes are selected by the planner** — `idx_trips_captain_accepted`
  shows up as an Index Scan once the sort is pushed away (it is interchangeable
  with `idx_trips_captain_completed` on a 0-row table), the other six are used by
  their own queries (`idx_vehicles_captain_unique` by the captain vehicle read);
- no missing index was found, so **no migration 0042 was written**.

The one honest limitation is volume: `requests`, `trips`, `shipments`, `messages`,
`absence_reports` and `emergency_alerts` hold 0 rows, so the plans prove the
indexes are *chosen*, not that a 100k-row scan is fast. That re-run is folded into
**DEBT-030** rather than pretending the empty-table timings are production
numbers. With the selection confirmed, this item is closed.

---

## DEBT-015 — Grocery screens are demo-only and addresses are hard-coded

**Closed — 2026-11-27 (Part G):** the live flow runs end to end. `test/integration/
grocery_e2e_test.dart` (2/2, live) walks catalogue → three products → cart →
`TAWSEL10` → checkout → `place_grocery_order` → read-back, and a second test
proves the tracking screen's stream emits the stored order. The receipt the test
asserts on is the server's (migration 0050), not the cart's arithmetic.

**What:** Step 8 ships `GroceryHomeScreen`, `GroceryProductDetailScreen`,
`CartScreen` and `CheckoutScreen` behind `grocery_enabled` (default `false`).
`SupabaseGroceryRepository` is written against migration 0035 but has never run
against a project: 0035 is unapplied (see DEBT-014) and no order has ever been
inserted. The four screens were exercised only against
`DemoGroceryRepository`, so real column types, RLS on insert and the
`grocery_orders.items` JSONB round-trip are all unproven.

Checkout also reads `groceryAddressesProvider`, a constant list of three demo
addresses: there is no address-book table yet, so `grocery_orders.address` is
always one of those three in the demo and the "add new address" path the spec
mentions is not implemented.

**Why:** no database access from the development environment, and the flow was
scoped to the four screens the owner asked for.

**Cost:** turning `grocery_enabled` on against a real backend may surface column
or policy mismatches that the demo cannot show; every order is delivered to a
seeded address.

**Closes with:** applying 0001→0035, placing one order with two accounts (each
sees only its own row), confirming `items`/`address` JSONB read back unchanged,
and adding a real address book (table + repository + "add new" sheet) before the
flag goes on in production.

**2026-11-26 — Phase 12 Part D: partly closed — the missing screen is built.**
`/grocery/order/:id` (`GroceryOrderTrackingScreen`) shows the three-step timeline,
the 30–45 minute estimate, the receipt and a support entry; it is gated by the new
`grocery_tracking_enabled` flag (default `false`), reads
`groceryOrderProvider` (realtime `grocery_orders` stream, 3-second poll when
`realtime_enabled` is off, and the poll again after a channel error), and
`/checkout` now navigates to it on success. `GroceryRepository` gained
`watchOrder`/`orderById` (implemented in both repositories). Eleven widget tests
cover the timeline, live updates, cancelled/delivered, empty/error/loading, the
poll and the support link, plus `test/integration/grocery_repository_integration_test.dart`
for the live path. **Still open:** no order has been written against the project,
and the address book is still the three demo constants.

---

## DEBT-016 — The grocery cart lives only on the device

**What:** `GroceryCartController` persists its lines to SharedPreferences
(`grocery_cart_v1`) through `CartStorage`/`SharedPrefsCartStorage`. Nothing
is sent to the backend, so the cart does not follow the account to another
device, and a reinstall loses it. Prices and stock are snapshotted at add time,
so a long-lived cart can hold a price the admin has since changed — checkout
still charges the snapshot.

**Why:** the spec asked for local persistence before Step 9/10 needed a
server-side cart; syncing needs a `carts`/`cart_items` table that does not exist.

**Cost:** a user who starts an order on the phone cannot finish it on a tablet;
stale prices are possible until the cart is rebuilt.

**Closes with:** a server cart table scoped by `user_id`, a repository that
merges local and remote lines at sign-in, and a re-pricing pass when the cart is
opened with the catalogue available.

---

## DEBT-017 — Coupon validation is a local list

**Closed — 2026-11-27 (Part G):** 0050 `place_grocery_order` re-prices every line
from `grocery_products`, applies `validate_promo` server-side and writes the
receipt (`subtotal`, `delivery_fee`, `discount`, `total`); the client renders the
response. Measured over REST with a cart claiming 999 EGP for a 42 EGP product:
stored subtotal 84.0, coupon discount 21.0, total 207.0 — the client's number
never reached the row. A repeated `p_idempotency_key` returned the same order id;
an invalid code returned `{valid:false, reason:"الكود غير صحيح"}` and wrote
nothing. `revoke execute … from public, anon` is why an anonymous call is 401.

**What:** `/cart` validates promo codes through `localPromoCodes`
(`lib/features/grocery/domain/entities/coupon_model.dart`: TAWSEL10, SAVE25,
WELCOME15). Both repositories answer from that same constant, and
`SupabaseGroceryRepository.coupon()` deliberately does not read `promo_codes`
(migration 0029). The client computes the discount and sends it in
`grocery_orders.discount`, so a modified client can claim any discount. The
same goes for the rest of the receipt: `grocery_orders` is inserted straight
from the client, so `subtotal`, `total` and `items` are whatever the client
sent — only `discount` is checked by `validateDraft` on the client side, and the
RLS policy (admin-only update) stops later tampering, not the initial write.

**Why:** Step 8's checkout must never fail because a promo read failed, and the
`promo_codes` table has different semantics (ride/shipment promos) that were not
audited for grocery rules.

**Cost:** codes cannot be managed by the admin for grocery, usage limits are not
enforced, and the discount is not verified server-side.

### Done 2026-11-27 — validation moved to the server

`GroceryRepository.coupon(String)` is gone. In its place:

```dart
Future<Coupon> validateCoupon(String code, {required double subtotal});
```

- `SupabaseGroceryRepository` calls the same `rpc('validate_promo', p_code,
  p_subtotal)` the market uses, and turns `valid: false` into a
  `GroceryException` carrying the database's own Arabic reason. A returned coupon
  is a fixed quote ([Coupon.quoted]) for the subtotal that was asked about, so
  the client no longer applies rules it does not own.
- `DemoGroceryRepository` mirrors the function offline with the same minimum
  rule, the same `greatest(amount_off, subtotal × percent / 100)` arithmetic and
  the same messages — expiry, `usage_limit` and `applicable_to` are enforced only
  where they can be (the database).
- `/cart` shows whatever the backend answered, including rejections.
- Measured on the live project: `tawsel10` @ 200 → `{discount: 20.0, valid:
  true}`; @ 50 → `الحد الأدنى للطلب 100.00 جنيه`; `NOPE` → `الكود غير صحيح`.
  New live integration test `a coupon is validated by the backend,
  case-insensitively` passes (7/7 integration tests).

The two queries this path runs gained the indexes they were missing (migration
0049): `idx_grocery_orders_coupon_code` for the `usage_limit` count and
`idx_grocery_products_description_trgm` for the search's `description.ilike`
half — measured 45× and 54× faster on 20,000 synthetic rows.

**Remaining (why this stays Partly):** the receipt is still client-written.
`grocery_orders` is inserted straight from the app, so `subtotal`, `total` and
`items` are trusted, and the `usage_limit` counter is only consulted at
validation time — two clients can validate the same last-use code and both
insert. Closing it needs `place_grocery_order` (or a `before insert` trigger)
that recomputes the subtotal from `grocery_products`, re-applies the promo and
writes `total` itself.

**Closes with:** a server-side `apply_grocery_coupon` RPC that validates the
code, the minimum order and the usage count, returns the discount, and recomputes
`grocery_orders.total` on insert (trigger or RPC) so the client value is never
trusted.

---

## DEBT-018 — A paid school invoice does not move money

**What:** `pay_school_invoice` (migration 0036) flips
`school_invoices.status` to `paid`, stamps `paid_at` and `payment_method`, and
refuses anything that is not the caller's own unpaid row. It never debits
`users.wallet_balance`, never writes a `wallet_transactions` row and never
checks that a wallet payment is covered. The invoices screen
(`lib/features/school/presentation/invoices_screen.dart`) lets the guardian pick
`wallet`, `cash` or `visa` and the receipt is the same for all three.

**Why:** Step 9 needs the screen to record a settlement without risking the
wallet ledger that Phase 12 owns; the ledger rules (fees, refunds, receipts) are
not specified yet, and the captain's own invoices live in the same table.

**Cost:** a guardian can settle a bill with no money leaving the wallet, so the
balance and the bill disagree; `payment_method` is a claim, not a transaction.

**Closes with:** an RPC that debits the wallet inside the same transaction,
writes `wallet_transactions` with the invoice id, rejects insufficient funds, and
routes cash/visa to the collection flow instead of marking the bill paid.

**2026-11-26 — Phase 12 Part D: partly closed (wiring only).**
`schoolRepositoryForProvider` now selects the Supabase edge of `SchoolRepository`
by `EnvironmentConfig.useBackend` (keeping the demo captain id branch). The
money gap above is untouched: paying an invoice still writes no ledger row.

---

## DEBT-019 — The child's phase is a timetable guess, not a live position

**What:** `studentPhaseAt` / `buildStudentTrip`
(`lib/features/school/domain/entities/student_models.dart`) derive the phase from
the captain's `school_attendance` mark and the line's departure/return times.
`pending` before the departure time reads as "waiting", after it as "at school".
No GPS point, no geofence and no ETA is involved, and the tracking screen says so
in its note. `DemoStore` seeds attendance for today only; nothing schedules or
expires a mark at midnight, and the parent has no way to correct a wrong mark
(the captain screen owns the write).

**Why:** the line's live position needs the tracking pipeline that Step 6 built
for rides plus a device feed the school lines do not have yet; inventing a map
pin from the pickup address would look like live tracking without being one.

**Cost:** a bus that is late looks "at school" the moment the clock passes the
scheduled time; a child left on the bus after a missed drop-off shows "home".

**Closes with:** per-vehicle positions on `school_subscriptions` (or a
`line_positions` table fed by the captain app), geofence events at school and
home, and a stale-mark rule that falls back to "غير معروف" instead of guessing.

---

## DEBT-020 — The entrance photo and the SOS button are not wired

**What:** `students.entrance_photo_url` (0036) and `Student.photoUrl` are display
fields: the registration screen never uploads a file, because there is no
`school-photos` bucket, no signed-URL helper and `image_picker` is only used by
the wallet top-up screen. The security note in the registration flow is text
only, and `trigger-sos` — the emergency path the spec names — has no button, no
RPC and no notification target. `photoUrl` therefore stays null in demo and in
Supabase, and avatars fall back to initials.

**Why:** a working photo flow needs storage policies (guardian writes, captain
and matron read, never public), EXIF stripping and a size limit; an SOS button
without a destination would be a fake control that reassures a parent and does
nothing.

**Cost:** the captain cannot verify a child by face at the door, and a parent in
an emergency has only the matron phone number.

**2026-11-26 — the SOS half moved.** The statement above is stale on SOS:
`ride_tracking_screen.dart` has a long-press SOS button
(`ValueKey('tracking-sos')`, two-second hold), it calls
`rideRepositoryProvider.triggerSos`, and since Part E that path also inserts an
`emergency_alerts` row the admin `/emergency` queue can act on (DEBT-031). What is
still missing is the notification side: no `trigger-sos` RPC, no push, no SMS to
trusted contacts (`contacts_notified` stays false). The entrance photo is
untouched and remains the reason this item stays partly open.

**Closes with:** a private bucket plus signed upload/read helpers, a real camera
step in `AddStudentScreen`, and a notification path from `emergency_alerts` to
the captain and the school contact.

---

## DEBT-021 — The captain screens run on demo data

**What:** the seven Step 10 screens (`/captain/pin/:id`, `/captain/trip/:id`
additions, `/captain/vehicle`, `/captain/stats`, `/captain/withdraw`,
`/captain/dashboard`, plus the `/captain/wallet` link) are built and tested
against `DemoCaptainRepository` and the demo edge of each repository. Six new
flags default to `false` in `app_settings` (0037), so none of them is reachable
in a production build until an operator turns it on.

**Why:** the real backend needs test accounts (DEBT-010) and three deployed Edge
Functions (DEBT-007) before any flow can be walked end to end; building against
demo is the pattern Steps 6–9 used and the one the schema is already shaped for.

**Cost today:** a green `flutter test` proves layout, states, navigation, the
attempt counter and the aggregate arithmetic — it does **not** prove an insert,
a policy, a realtime frame or the `stats()` SQL against Postgres.

**Closes with:** Phase 12 — seed the test accounts, deploy the functions, enable
one flag at a time on the project, and walk captain → rider on two accounts.

**2026-11-26 — Phase 12 Part D: partly closed (wiring only).**
`captainRepositoryProvider` (and `commissionCalculatorProvider`, which now reads
`pricing_rules.commission_base_rate`) follow `EnvironmentConfig.useBackend`. No
captain flow has been walked on the project; the seven screens are still reached
the same way and their flags are still `false`.

## DEBT-022 — Captain updates are polled, not streamed

**What:** `CaptainDashboardScreen` invalidates `nearbyRequestsProvider` every 15
seconds instead of subscribing to a stream, and the trip screen keeps reading
`tripStreamProvider`, which is a Supabase `.stream()` on `trips` — but no captain
screen opens a `requests`/`offers` channel.

**Why:** the dashboard predates the publication work: it was built while
`requests`/`offers` were not in `supabase_realtime`, and polling is the
documented fallback. `requests` has been published since 0040 (2026-11-26) and
`offers` still is not, so half of the reason has expired — the captain side can
now subscribe, it simply has not been rewritten.

**Cost today:** up to 15 seconds of latency on a new request, and one query per
captain per interval. Acceptable at pilot scale, wasteful above it.

**Closes with:** publishing `requests` and `offers` (or a filtered `trips`
channel), subscribing in the dashboard, and keeping the timer only as the
`realtime_enabled = false` path.

**2026-11-27 note (blocks the cheap fix):** `supabase_flutter`'s `.stream()` has
no column selection — it returns whole rows. Adding a captain subscription today
would undo part of DEBT-042 by re-introducing an implicit all-columns read on
`requests` (31 columns, including `safety_snapshot`, `shared_with`,
`audio_recording_url`). The honest close is a narrow view or a broadcast channel
carrying only the feed fields, i.e. it waits on DEBT-049.

## DEBT-023 — The ride PIN has two implementations

**What:** `verify_ride_pin(uuid, text)` (0037) owns the attempt counter and the
60-second lockout on the server. The demo build accepts the literal `1234` and
keeps its counters in static maps in `CaptainRepository`. `PinEntryScreen` renders
the same screen for both and never distinguishes them.

**Why:** the only other implementation lives in the `validate-pin` Edge Function,
which is not deployed; without the RPC the PIN gate could not exist at all, and
without the demo path nothing could be tested offline.

**Cost today:** the demo path is a gate with a known answer — fine for a demo
build, never acceptable in production. The RPC itself has never been called from
the app, so its JSON contract is only tested structurally.

**Closes with:** deploying behind a real rider that shows `requests.ride_pin`,
calling `verify_ride_pin` from the app on the project, and asserting three wrong
attempts → lock → successful retry after 60 seconds with two accounts.

## DEBT-024 — Vehicle photos are uploaded but not previewed

**What:** `CaptainVehicleScreen` picks an image, compresses it through
`DocumentsRepository.uploadDocument(kind: vehiclePhoto)` and stores the path in
`vehicles.photo_front_url` / `photo_back_url` / `photo_plate_url` (0037). It shows
"مرفوعة" but no thumbnail: resolving the private path needs a signed URL, which
the screen does not request yet.

**Why:** the onboarding flow already owns signed-URL display for the document
cards; duplicating it here would be a second implementation of the same helper.

**Cost today:** the captain cannot see what he uploaded, and a wrong photo is
only caught by the admin review. The picker path itself is untested on a device
(tests cover the tiles and the save payload, not the camera roll).

**Closes with:** reusing the signed-URL helper for the three tiles, an on-device
pass over gallery and camera, and a review of the bucket policy for the
`documents` folder layout.

**Closed — 2026-11-27 (Part G):** 0051 adds `offers` to `supabase_realtime` with
`REPLICA IDENTITY FULL`. `watchNearbyRequests()` replaces the pure poll as the
feed's source (`withPollFallback` keeps a 15 s safety net). Proved live: a
websocket opened with the rider JWT and the legacy anon key received the inserted
offer as a `postgres_changes` event carrying the whole record. The publishable
key is rejected (401) on that socket — the legacy key is what the probe uses.

---

## DEBT-025 — The Step 11 pages are unit-tested only

`admin/tests/` renders each new page with `@testing-library/react` against a
chainable Supabase mock, so the assertions cover rendering, filters, validation,
payloads and confirm dialogs — not a real browser, session or network.

**Cost today:** no test proves that an admin session can actually write `services`
or upload to `service-images`; RLS and the bucket policies are only verified in
SQL (`supabase/verify_0038.sql`), not through the UI. There is no Playwright pass,
no real image file, no session.

**Closes with:** a Playwright suite against a seeded project with one admin
account, one upload per bucket, and a save/reload assertion for each page.

---

## DEBT-026 — Admin image buckets are public

`service-images`, `vehicle-images` and `school-logos` are public-read with a 15 MB
and `image/*` limit, mirroring the existing `service-art` bucket. Public URLs are
what the Flutter app renders, so this is deliberate for now.

**Cost today:** a leaked URL exposes the artwork/logo; there is no signed access,
no CDN transform and no orphan cleanup beyond "remove the object when the row is
cleared".

**Closes with:** private buckets plus signed URLs (or a public CDN with cache
keys) and a scheduled sweep for unreferenced objects.

---

## DEBT-027 — Report maths run in the browser

`/reports` pulls `platform_report` for the daily series, then computes the top
ten captains, the service split and the 7×24 heatmap from up to 5,000 rows of
`trips`/`shipments`/`grocery_orders`/`school_invoices`.

**Cost today:** a busy month downloads more rows than needed and the numbers are
bounded by the row limit, so a very large period would under-count silently.

**Closes with:** a `platform_report_services(p_from, p_to)` RPC, a
`top_captains(p_from, p_to, p_limit)` RPC and a heatmap aggregate, then deleting
the client-side maths.

---

## DEBT-028 — Three Step 11 settings are stored but not read by the app

`pricing_rules` (tier multipliers, surge windows, tax, cancellation/waiting
fees), the `notifications` row and the per-vehicle availability are written by the
dashboard into `app_settings`. Before Phase 12 the Flutter app used its constants
(`tier_detector.dart` 1.0/1.4/2.8, a fixed 25% peak surge, `company_commission_rate()`
returning 10) and had no notification sender.

**Cost today:** the dashboard is honest about it — each section carries an inline
note — but an admin who saves a surge window expects it to apply. Nothing breaks;
nothing changes either.

**Closes with:** Phase 12 — read `pricing_rules` in the pricing calculator, switch
`company_commission_rate()` to the stored base rate, and add a notification
sender before exposing the channels.

**2026-11-26 — Phase 12 Part D: closed (pricing + commission).** The app now
reads the row instead of its constants:

- `PricingRules` (`lib/features/rides/domain/pricing_rules.dart`) parses
  `tier_multipliers`, `surge_enabled`, `surge_multiplier`, `surge_windows`,
  `commission_base_rate`, `tax_pct`, `cancellation_fee` and `waiting_fee`, and
  `PricingRules.defaults` reproduces the shipped numbers exactly (1 / 1.4 / 2.8,
  25% at 07–10 and 16–20, 10% commission, no tax) so demo and offline builds are
  unchanged.
- `PricingRepository.loadRules()` (`lib/features/rides/data/pricing_repository.dart`)
  reads `app_settings.pricing_rules` (object or JSON string) and
  `pricingRulesProvider` falls back to the defaults on a missing row, a failed
  read or demo mode.
- `RidePricingCalculator` takes `rules` (tier multiplier, surge windows, tax) and
  `RidePricingCalculator.quote` applies `tax_pct` — 0 by default, so the price
  card is byte-identical until an admin changes it.
- `commissionCalculatorProvider` builds `CommissionCalculator` from
  `rules.commissionBaseRate` instead of `AppConfig.baseCommissionRate`.
- Unit coverage: `test/pricing_rules_test.dart` (defaults = old fares; a stored
  row wins; partial row fills from defaults; midnight window; sub-1 multiplier).

**Still not covered:** the notification channels have no sender, so they stay
unexposed (the admin page still carries its note); `cancellation_fee` and
`waiting_fee` are parsed but no checkout charges them yet. Neither changes what
a rider sees today.

---

## Decision 2026-11-23 — Step 10 continues on demo data

**Decision:** the schema is complete (36/36 applied and verified), but the app's
data layer is not connected yet. Step 10 (captain screens) is therefore built
against `DemoCaptainRepository` / the demo edge of each new repository, with all
four new flags (`captain_pin_enabled`, `captain_vehicle_enabled`,
`captain_stats_enabled`, `captain_withdraw_enabled`) defaulting to `false`, and
the real backend wiring is deferred to Phase 12 (``docs/PROMPTS.md`` prompt 6).

**Why this order:**

- the schema risk was the urgent one (RLS over children's data, grocery orders,
shipments) and it is now closed by measurement, not argument;
- building captain screens needs no backend decision — every screen already has a
repository interface with a demo implementation, the same pattern Steps 6–9 used;
- the remaining backend work needs things that do not exist yet: test accounts
(DEBT-010), three deployed Edge Functions (DEBT-007), and a realtime channel that
has actually been opened (DEBT-013). None of those are unblocked by waiting.

**What this decision must not be read as:** that the captain flow works against
the project. It does not. A screen built in Step 10 proves its UI, its states and
its navigation — not the insert, the RLS policy, the PIN RPC or the realtime
subscription behind it. Those stay in DEBT-011/012/015/018/019/020 and the new
Step 10 items (DEBT-021…024).

**What closes it:** Phase 12 — seed the test accounts, deploy the three
functions, enable one flag at a time on the real project, and walk each flow with
two accounts to prove the policies isolate them.

---

## DEBT-029 — The integration suites are written but never executed

**What:** Phase 12 Part D added `test/integration/ride_repository_integration_test.dart`,
`test/integration/safety_repository_integration_test.dart` and
`test/integration/grocery_repository_integration_test.dart`, all tagged
`@Tags(['integration'])` and skipped by `dart_test.yaml`. They sign in the seeded
accounts (`rider-test@tawsila.local`, password: whatever you set in `app.seed_password`), exercise the real
repositories and assert what comes back. They have never run against the
project: there is no staging build and no live session.

**Status 2026-11-26 (measured):** a Flutter SDK was found at `/tmp/fl/flutter`
(3.50.1 / Dart 3.14.0 — a scratch download, **not** a project dependency), so the
suites are no longer uncompiled. `flutter pub get` succeeded, `flutter analyze`
reported **0 issues** (three Part D compile errors were found and fixed: two
`const` widgets over the non-const `AppColors.primary` / `AppColors.danger`
getters, and a missing `ride_repository.dart` import for `RideBookingDraft`), and
`flutter test` ran **840 passed / 3 skipped** — the three skips are exactly these
integration suites, skipped by `dart_test.yaml` as intended. Running them still
needs `--dart-define=ENV=staging` plus the project URL and anon key, which this
environment does not have, and the owner's rule for Part D is "write them, do not
execute them against a live project".

**Why:** the owner asked for the tests to be written in Part D and for Flutter to
be deferred to Part G.

**Cost today:** the repository contracts (`requestRide`, `createShipment`,
`placeOrder`, `load/save` of safety settings) are still code-reviewed only; a
column or policy mismatch would surface the first time the suites run, not here.

**Closes with:** Part G — `flutter pub get`, then
`flutter test --tags integration --dart-define=ENV=staging --dart-define=SUPABASE_URL=...
--dart-define=SUPABASE_ANON_KEY=...` against the project, plus the manual walk in
§4/§6 of `supabase/VERIFICATION_CHECKLIST.md`.

Note: the grocery suite leaves one order on the rider-test account, because
`grocery_orders` deletes are admin-only in RLS.

---

## DEBT-030 — The E2E scenarios are documented, not executed

**What:** Phase 12 Part E wrote `supabase/E2E_SCENARIOS.md` — seven end-to-end
walks (ride, shipping, grocery tracking, parent school, captain school trip, SOS,
admin services CRUD), each with preconditions, 9–13 steps, the expected row
deltas, the expected screen transitions and the known failure modes. None of them
has been executed: there is no staging build of the Flutter app and no live
session, so every "expected DB changes" table in that file is a prediction from
reading the code and the SQL, not a measurement.

**Why:** Part E is documentation-only by instruction; Part G owns execution.

**Cost today:** an E2E break — a flag that gates the wrong route, a column the app
writes under a different name, an RPC argument mismatch — surfaces the first time
somebody walks the path, not here. The unexercised parts are named inside each
scenario rather than hidden (e.g. S3 in `RLS_TEST_RESULTS.md` cannot exercise the
"linked captain" policy arms until scenario 1 creates an offer/trip).

**Also inside this item:** the performance plans in
`supabase/PERFORMANCE_REPORT.md` were measured on a nearly empty project
(`requests`, `trips`, `shipments`, `messages`, `absence_reports`,
`emergency_alerts` all at 0 rows). The index *selection* is real; the *timings*
are not representative of volume, and the synthetic-volume re-run (≈10k requests,
≈5k trips, `EXPLAIN (ANALYZE, BUFFERS)`) is deferred here.

**Closes with:** Part G — run the seven scenarios on a staging build, fill the
result column in `E2E_SCENARIOS.md`, and re-run the ten plans with volume.

---

## DEBT-031 — SOS never reached the admin emergency queue

**What:** `SupabaseRideRepository.triggerSos` wrote `requests.sos_triggered_at` and
nothing else. The admin panel's `/emergency` page reads `emergency_alerts`
(joined to `trips` and `users`), and no code path anywhere inserted into that
table — not the app, not an RPC, not a trigger. Result: a rider could press SOS,
the column moved, and the queue stayed empty. Nothing in the app even reads
`sos_triggered_at`, so the flag was write-only.

**Fix (2026-11-26, Phase 12 Part E):** `triggerSos` now also inserts one
`emergency_alerts` row (`kind='sos'`, `status='open'`, `user_id`, `request_id`)
and skips the insert when an open alert already exists for that ride. It is
best-effort: a failed insert must not undo the request flag.

**Verified:** the RLS policy accepts the owner's insert and rejects an insert in
another user's name (`RLS_TESTS.sql` S11/S12, both measured 2026-11-26). The
admin page already supports `acknowledged` / `resolved`.

**Not verified:** no live app has produced an alert, and nothing notifies
emergency contacts (`contacts_notified` stays false; there is no sender). Scenario
6 of `E2E_SCENARIOS.md` is the walk that closes this.

**Closes with:** Part G scenario 6, plus a later decision on contact notification
(which is the remaining SOS half of DEBT-020).

**Closed — 2026-11-27 (Part G):** `test/integration/sos_e2e_test.dart` (2/2,
live) triggers SOS from a real rider session and asserts exactly one
`emergency_alerts` row plus `requests.sos_triggered_at` set once (a second press
does not duplicate), then an admin session moves the alert `acknowledged →
resolved` and the rider's stream sees both. The admin step runs as an admin
session, not through `/admin/emergency`, because that screen does not exist in
this codebase.

---

## DEBT-032 — `shipments` has no `sender_id` column

**What:** the E1 brief asked for
`EXPLAIN ANALYZE … FROM shipments WHERE sender_id = …`. That column does not
exist: the table uses `rider_id` (`42703`, hint "Perhaps you meant
shipments.rider_id"). The measurement was taken on `rider_id`, which is served by
`shipments_rider_idx` (`supabase/PERFORMANCE_REPORT.md` Q3).

**Why it matters:** any future query, report or admin filter written against a
`sender_id` name — the concept exists in the domain language («المرسل») — will fail
at runtime. Names in docs and tickets should use `rider_id`.

**Cost today:** none in the app; the only cost is a doc/query trap.

**Closes with:** either adding a generated alias `sender_id` in a migration or
settling the naming in the data dictionary. No migration was added in Part E
because nothing is broken at runtime.

**Closed 2026-11-26 (Phase 12 Part F, migration 0042):** the rename was rejected —
`shipments` is read by the Flutter repository, the admin pages, the realtime
publication and two indexes — so 0042 adds `public.shipments_v` instead:
`select *, rider_id as sender_id from public.shipments`, read-only, with
`security_invoker = true` so the existing `shipments` policies still decide what a
caller sees. Measured on the project after applying it:

| check | result |
|---|---|
| catalog | `shipments_v`, `relkind='v'`, `reloptions = {security_invoker=true}`, owner `postgres` |
| grants | `authenticated: SELECT` only; `anon: none`; `postgres`/`service_role` full |
| rider-test reads a fixture | 1 row, `bool_and(sender_id = rider_id) = true` |
| captain-test reads the same row | 0 rows (RLS through the view works) |
| anon reads | `ERROR 42501 permission denied for view shipments_v` |
| rider inserts through the view | `ERROR 42501` (read-only surface) |
| re-running 0042 | all 5 statements succeed, grant matrix unchanged |

Two traps this migration documents, both caught by measurement rather than
assumption: a view without `security_invoker` would have leaked every shipment
(it runs as `postgres`, which bypasses RLS), and Supabase's default privileges
gave `authenticated` INSERT/UPDATE/DELETE/TRUNCATE on the new view until the
explicit `revoke all` was added. `verify_migrations.sql` now checks that the view
exists and that it carries `security_invoker`.

Still open by design: nothing in the app writes through the view, and the view
freezes its column list at creation time — a column added to `shipments` later
needs this view redefined to appear.

---

> **Id note:** the brief for Part F called the Supabase upgrade "DEBT-030". That
> id is already the E2E-scenarios item, and this file never reuses an id, so the
> upgrade is **DEBT-040**. Every other id in the brief was free.

---

## DEBT-033 — `female_driver_only` is enforced (closed 2026-11-26)

0043 replaces `captain_accept_request` with the same `(uuid, numeric) → trips`
contract and adds one check after the request row is locked:

```
select female_driver_only into v_female_only
  from user_safety_settings where user_id = v_request.rider_id;
if coalesce(v_female_only,false) and not coalesce(v_captain_is_female,false) then
  raise exception 'female_driver_required';
end if;
```

An exception, not a jsonb error: the Flutter client parses the success value with
`Trip.fromMap`, so a second return shape would break every caller. The message is
the code the UI looks for, with the Arabic copy in `hint`.

Measured on the project (rolled-back transaction, 2026-11-26):

| case | result |
|---|---|
| rider `female_driver_only = true`, captain `is_female_verified = false` | `female_driver_required` (P0001), no trip |
| same rider, captain `is_female_verified = true` | accepted, trip created, price 50.00 |
| rider `female_driver_only = false`, male captain | accepted |
| captain `docs_verified = false` | still `DOCS_NOT_APPROVED` first |

**Drift found while testing:** the live project carried a one-argument
`captain_accept_request(uuid) returns jsonb` that no migration creates — the F0.2
sketch, with no RETURN on the happy path. Both overloads accepted
`p_request_id`, so every RPC call failed with `42725 function is not unique`:
ride acceptance was broken. 0043 drops that stub idempotently and documents it.
`verify_0043.sql` now asserts there is exactly one overload.

## DEBT-034 — h3 replaced by PostGIS (closed 2026-11-26)

0044 adds `current_lat`, `current_lng`, `is_online`, a **stored generated**
`current_location geography(Point,4326)`, a GiST index, `nearby_captains()` and
`captain_set_location()`. The three columns did **not** exist on the project, so
the migration adds them rather than assuming the brief's schema.

Measured: 1 captain at Tahrir returned `distance = 72.5 m` at 72 m; 0 rows for a
far point; 0 rows when offline; the spatial predicate uses
`Index Scan using idx_captains_location_gist` (`current_location && _st_expand(…)`,
0.311 ms) with seqscan disabled. See ADR-004.

## DEBT-035 — load test

`scripts/load-test.js` (k6) ramps 100 → 1,000 VUs with p95 < 500 ms and error
rate < 1%. It is read-only and has never been executed: no staging project in
Part F. Running it needs a staging URL + token (see `docs/LOAD_TESTING.md`).

## DEBT-036 — Upstash

`_shared/rate_limit.ts` and `_shared/rate_guard.ts` implement the five policies.
With no Upstash secrets the store is null and the limiter fails open, so the
functions keep working — but nothing is limited. Create the database, set
`UPSTASH_REDIS_URL` and `UPSTASH_REDIS_TOKEN` as function secrets, deploy, then
verify a 4th `validate-pin` in a minute returns 429.

## DEBT-037 — Sentry

`SentryConfig` reads `--dart-define=SENTRY_DSN`, sets 0.1/1.0 sample rates, keeps
screenshots off and scrubs events. Without a DSN `initSentry()` returns a no-op
transport; errors reach `AppLogger` only. Adding the SDK later is an adapter
implementing `SentryTransport`, not a call-site change.

## DEBT-038 — full translation — CLOSED 2026-11-27

Part H finished the system the structure only sketched: 211 keys per locale
(AR + EN), `context.l10n.t/plural/money/number`, a language switcher that
persists, Arabic-numeral opt-in, `AppErrors.message` with ARB keys, and 17 i18n
tests plus a hard-coded-string guard. Twelve screens are migrated end to end
(auth ×3, rider home, ride booking/tracking, cart, grocery home/product/order
tracking, `more`).

What is **not** claimed: the rest of `lib/` still holds 2,662 Arabic literals in
161 files. The guard (`test/i18n_hardcoded_baseline.json`) fails on any increase
and allows a decrease, so the remaining work is tracked as DEBT-052 rather than
presented as done.

## DEBT-039 — h3 in the app

Only if PostGIS matching shows up in `pg_stat_statements` or the GiST index stops
being selected at real cardinality. Low priority.

## DEBT-040 — Supabase upgrade (user)

Pro + 8 vCPU/32 GB and a raised Realtime connection limit are launch blockers for
5,000 drivers. Checklist in `docs/ADR/001-scale-5000-drivers.md`.

## DEBT-041 — 2FA UI and sessions — **Closed 2026-11-27**

Closed by `supabase/migrations/0047_admin_2fa_enforce.sql`, `admin/app/security/page.tsx`
and the 2FA gate in `admin/components/AdminShell.tsx`.

What shipped: TOTP generated and verified in Postgres (pgcrypto HMAC-SHA1, base32,
±1 step), `admin_2fa_begin/confirm/verify/disable`, ten hashed one-time recovery
codes, a 15-minute lockout after five failures and `last_step` replay rejection.
`is_admin()` now also requires a factor verified in the last 12 hours **once one
is confirmed**, so all 155 admin RLS call sites inherit the gate while an admin
who has not enrolled keeps working. `is_admin_role()` keeps enrolment and
recovery reachable for an expired window.

Measured on `mypttgscewojxsisulwt` → `myptlgscewojxsisulwt` (2026-11-27):
`verify_0047.sql` **19/19 OK** (two RFC 6238 vectors included), plus a
rolled-back behavioural run: enrol → 10 codes → `true/true/true`, replay
rejected, stale window → `is_admin()` false, recovery code accepted once and
rejected on reuse, five failures → locked, disable wrong false / valid true,
rider → `not_admin`. Details in `docs/SECURITY.md` §2.1.

The active-sessions list is still service-role only and session issuance is still
password-only: **DEBT-046**.

## DEBT-042 — implicit `select('*')` — **Closed 2026-11-27**

38 pre-existing `select()` call sites (ADR-006) were out of Part F's scope. The
per-file reconciliation raised the real count to **42** (two write-returning
`insert/upsert … select().single()` paths and two join embeds were not caught by
the bare-select grep). All 42 are converted, in seven batches (A: grocery, market,
safety, auth, support, news, shipping — 12; B: captain, docs — 6; C: wallet — 6;
D: rides — 3; E: school — 12; F: orders — 3).

Mechanism: one `static const String _<table>Columns` per table in the owning
repository, reused by every read and by the write-returning `select(...)`. Join
embeds keep only the named columns (`service_type:service_types(name)`,
`schools(name)`, `market_categories(name)`, `market_order_items(cols)`,
`students(name)`). A column a model does not read is deliberately absent, so
adding one later is a deliberate edit rather than an accidental `*`.

Verified 2026-11-27:

```
grep -rn "select()" lib/        → 0
grep -rn "select(.*\*" lib/     → 0   (excluding select('value'))
flutter analyze                 → No issues found
flutter test                    → 893 passed, 0 failed
```

**Schema check (live, `myptlgscewojxsisulwt`):** every new list was sent to
PostgREST with `limit=0` so a wrong name would return 400 instead of surfacing at
runtime. Four columns the models read do not exist on their tables and were left
out of the lists: `topup_requests.user_name`, `withdrawal_requests.user_name`,
`transactions.distance_km`, `school_invoices.student_name` / `school_name`. All
other 31 lists return 200, including the join embeds.

**Bug found by that check:** `CaptainRepository.profile()` embedded `vehicles`
from `captain_profiles`, but `vehicles.captain_id` references `users`, so
PostgREST answered `PGRST200` and the profile always threw in real mode. The
vehicle is now read with its own query and injected as the `vehicles` list the
model already parses.

**Integration suites (live):** `flutter test test/integration --tags integration
--run-skipped` → 6/6 passed (ride create→read→watch→cancel via the new
`_requestColumns`, safety load→save→reload, grocery list→order→read + own-orders
RLS).

No schema change, no RLS change, no admin change. Postgres views as the stronger
DB-level privacy boundary remain DEBT-049.

## DEBT-043 — GDPR deletion — **Closed 2026-11-27**

Closed by `supabase/migrations/0048_account_deletion.sql` plus
`deleteAccount()` in `lib/features/auth/data/auth_repository.dart` and the
«حذف الحساب» entry in `lib/features/profile/presentation/account_screen.dart`.

- `delete_my_account(p_reason)` takes no user id, marks the row, cancels live
  rides, drops the 2FA factor, deletes `auth.sessions` and sets
  `banned_until = 'infinity'`.
- `admin_restore_account(uuid)` restores during the 30-day grace window.
- `purge_deleted_accounts(30)` deletes the auth user after the window; a row
  pinned by `trips.captain_id … on delete restrict` is anonymised and left as a
tombstone (`deletion_reason = 'purged_tombstone'`).

Measured 2026-11-27: `verify_0048.sql` **13/13 OK**; the rolled-back run showed
`active → deleted`, 0 sessions, banned, admin self-delete refused, restore →
active + unban, purge `{purged: 1, tombstoned: 1}`, second purge `{0, 0}`.
See `docs/SECURITY.md` §3. Storage objects and self-service restore: **DEBT-047**.

## DEBT-046 — 2FA gates data, not session issuance

Supabase Auth hands out an access token for the password alone. 0047 makes every
admin RLS path require a recent TOTP, so a stolen password reads nothing — but
the token still exists, enrolment is opt-in, and the active-sessions list lives in
`auth.sessions` (service-role only). Closing it needs a small `admin-login` Edge
Function that signs in server-side, verifies the code and only then returns the
session, plus a product decision to make enrolment mandatory.

## DEBT-047 — Deletion leftovers

`delete_my_account` erases rows and sessions, not Storage objects (avatar, vehicle
photos, KYC documents), which live in public buckets (DEBT-026). Tombstoned
accounts keep a `deleted-<uuid>` phone because the column is `NOT NULL UNIQUE`.
Restore is support-only: a banned account cannot sign in to request it.

## DEBT-048 — The 2FA and deletion UIs were not clicked through

The admin `/security` page compiles (`tsc --noEmit`) and the Flutter dialog is
analyzed and unit-covered at the SQL contract level, but no live admin session was
available here to enrol a real authenticator or press the delete button on a
device. That walk belongs with the Part G E2E scenarios.

## DEBT-044 — restore drill

No backup has been restored. The procedure is in `docs/BACKUP_DR.md`; the monthly
drill is the only way RTO/RPO stop being targets.

## DEBT-045 — accessibility audit

New widgets carry Semantics and 48 dp targets; a full VoiceOver/TalkBack pass and
a contrast audit of every existing screen were not run (no device in this
environment).

## DEBT-049 — no DB-level column boundary (views)

DEBT-042 removed every implicit `select()` from `lib/`, but the rule is enforced
in Dart: a shared `const` column list per table. A Postgres view with
`security_invoker = on` (PG 15) would be the stronger boundary — a new sensitive
column on `requests`, `school_subscriptions`, `trips` or `students` could not leak
through a forgotten explicit select. Deferred because it needs a migration per
column change and a privacy review of those four tables; the client-side
conversion made the risk small enough to schedule rather than block on.

## DEBT-050 — admin dashboard still reads `select('*')`

**Closed 2026-11-27.** DEBT-042 converted every implicit `select()` in `lib/`. The
Next.js dashboard was outside that scope and still had 21 `select('*')` sites
(measured with `grep -rn "select('\*'" admin/app admin/components admin/lib`). It
runs as a `role = 'admin'` session under RLS, so the exposure was smaller than the
app's, but the same two arguments applied: the payload carried columns the page
never renders, and a future sensitive column would ship to the browser without a
code change.

Each site now names the columns its own `type` block reads, in 15 files
(`complaints`, `coupons`, `documents`, `emergency`, `levels`, `locations` ×3,
`market` ×2, `news` ×2, `pricing` ×2, `schools`, `schools/edit`,
`schools/subscriptions` ×2, `services`, `services/edit`, `settings-advanced`).
`admin/app/settings-advanced` keeps the flat `app_settings` columns
(`font_family`, `font_scale`, the three `tier_color_*`, `admin_accent_color`)
because that row *is* the theme — trimming it to `key, value` would have blanked
the font and tier-colour fields; the live schema check caught that before it
shipped.

Verified: `npx tsc --noEmit` → clean, `npm test` → **82/82**, `npm run build` →
compiled, and a live `admin-test@tawsila.local` session rendered all 21 converted
pages against `myptlgscewojxsisulwt` with real rows (15 products, 4 services, 7
schools, 9 governorates, 5 levels, theme font loaded) and no console error.
**Closed — 2026-11-27 (Part G):** the enforcement half (0043) is joined by the
UI half. 0052 adds `count_eligible_captains(lat, lng, female_only)` as
`SECURITY DEFINER` (an invoker-rights version measured 0 for a rider, because
`captain_profiles` is unreadable through RLS — the count leaks nothing but an
integer). Flutter: `countEligibleCaptains`, `captainAvailabilityProvider`, and
`FemaleCaptainBanner` with the count, a zero-captains warning and a
«إلغاء التفضيل» action; the rejected captain now reads
`female_driver_required` from `AppErrors` instead of raw server text. Measured
live: female 1, all 1, Alexandria 0 while `captain-test` was online in Cairo.


---

## DEBT-051 — UI click-through is not automated

**What:** Part G added 11 golden baselines (`test/golden/baselines/`, 360 × 800,
the app's own Tajawal cuts loaded through `FontLoader`) for the rider home (five
states), ride booking (three) and grocery home/cart (three), plus an RTL mirroring
suite and a semantics suite. None of that is a person tapping a screen on a
device: an emulator/device is not available in this environment, so hover, scroll
physics, keyboard insets, real network latency and platform permissions are
unexercised, and `docs/MANUAL_UI_TEST.md` exists for a human to walk.

**Why:** no Android emulator or physical device in the build environment; golden
tests need no device but also cannot press a button for real.

**Cost:** a broken tap target that still lays out correctly passes every test.

**Closes with:** running the manual checklist on a device once per release, then
replacing it with `integration_test` on an emulator in CI.

**Note:** the goldens already earned their keep — the first grocery render
overflowed by exactly 42 pt on a 360 × 800 surface because `LoadingSkeleton` was
a fixed-height `Column` (fixed in `lib/core/widgets/state_views.dart`).

## DEBT-052 — remaining hard-coded strings

`test/i18n_hardcoded_guard_test.dart` scans `lib/` for Arabic literals and
compares the total with `test/i18n_hardcoded_baseline.json` (161 files, 2,662
literals). Any increase fails; the baseline is regenerated only downward. The
migration order is: screens a user hits before the first ride (shipping, docs,
wallet, support) then the captain side.

## DEBT-053 — offline banner

`offlineBanner` exists in both ARB files, and repositories already turn a dead
socket into `AppException(code: 'network')`. What is missing is one widget above
the router that watches connectivity and shows it. Until then a lost connection
surfaces as an inline `ErrorState` on the screen that needed data.

## DEBT-054 — contrast

Touch targets and semantics are asserted (`test/accessibility_semantics_test.dart`,
48dp minimum). Colours are not: `AppColors` pairs were chosen by eye, so
`4.5:1`/`3:1` are intentions, not measurements. A device-side contrast pass is
part of the same work as DEBT-045.

## DEBT-055 — old rider home kept for the ride booking body

Part I moved `/home` to `HomeScreen` (four cards + school) and kept
`RiderHomeScreen` untouched, because its service grid, route planner and trip
review sheet are still the richest booking flow in the app and its goldens are
the baseline for that layout.

Part J removed the six-tab shell, so the class is now unreachable from the
router: `/home` is `HomeScreen` and `/rider/home` (the `use_new_shells` alias)
opens the same screen. It stays in the tree for one release because its five
goldens and the RTL mirroring assertion in `test/rtl_test.dart` are the only
coverage of that layout; deleting it is a 6-test deletion that should ride with
the release that proves the split screens in production, exactly as the original
exit condition said.

## DEBT-056 — courses and handyman are placeholders

`/courses` and `/handyman` ship as honest placeholders (`ComingSoonBody`) with a
local «إشعارني عند الإطلاق» acknowledgement. No table, RPC or notification
records that interest, so nothing reaches the user when either service opens.
The drawer rows, routes, keys and i18n are done; only the backend and the real
screens remain.

## DEBT-057 — CaptainHomeScreen is no longer routable

Part J moved captain navigation to `/captain/dashboard` (the drawer's لوحة
التحكم) and deleted the six-tab captain shell that used to host
`CaptainHomeScreen`. The class is still the richest live feed (promo strip,
availability card, accept/bid cards) and its widget tests still pass, but no
route opens it. Either fold its promo strip into `CaptainDashboardScreen` and
delete it, or bring it back as `/captain/feed`; doing neither leaves dead UI in
the tree.

## DEBT-058 — captains have no shipment feed — **closed (Part K)**

Closed by migration 0054 and `SupabaseShipmentRepository.watchAvailableShipments`:
`/captain/ship-requests` now lists `pending` parcels with no carrier, a captain
read policy exposes exactly those rows, and `captain_accept_shipment` locks the
row (`for update skip locked`) so only the first tap wins.

## DEBT-059 — `trips` carries no `service_type_id`

`/captain/trips-history` filters by date because a `trips` row joins the request
for its addresses and price but not for its service type, so ride / ship /
school cannot be told apart without matching a display name. Add
`service_type_id` (or `kind`) to `trips` and the three chips become a real
filter.

## DEBT-060 — notifications cannot be marked read

`AppNotification` has `readAt`, the captain screen honours it, but no RPC writes
it: `/captain/notifications` marks rows read in local state only, so the badge
comes back on the next load. A one-line `mark_notification_read(p_id)`
(SECURITY DEFINER, `user_id = auth.uid()`) closes this for both roles.

## DEBT-061 — Parent and Admin shells keep a bottom bar

Part J removed the bottom bar from Rider and Captain only (the two roles alpha
ships). `ParentShell` and `AdminShell` in `lib/core/router/shells.dart` are still
`StatefulShellRoute.indexedStack` with an `AppNavigationBar` over placeholder
screens, behind `use_new_shells`. When Parent and Admin get real screens they
should adopt the drawer, and `AppNavigationBar`/`ShellTab` can then be deleted.

## DEBT-063 — the auction still has three operational gaps

The auction itself works end to end in code (0054 + repository + captain screen +
tracking banner), but three pieces of operations are missing:

1. **No «شحناتي» tab.** `assigned` / `in_progress` on the captain screen still
   explain where the parcel went instead of listing it. The captain reaches the
   parcel through the accept flow and through that shipment's tracking link, not
   from a list.
2. ~~**No admin screen for the two settings.**~~ **Resolved (Alpha audit).**
   `shipment_payment_grace_minutes`, `shipment_platform_fee_percent` **and**
   `shipment_auto_assign_deadline_minutes` now have an «إعدادات الشحن» card in
   `/settings` (`admin/app/settings/page.tsx`, tested by
   `admin/tests/admin_shipment_settings.test.tsx`).
3. **Deadlines need pg_cron.** `check_shipment_payment_deadlines()` is scheduled
   only when the extension exists. A project without pg_cron keeps `pending`
   assignments forever (the captain can still pay; the parcel is just never
   returned to the auction automatically).

## DEBT-064 — COD settlement books the commission before the cash is banked

`captain_collect_cod` marks the parcel delivered, records `cod_collected` and
debits the platform commission from the captain's wallet immediately. That
matches the «captain holds the cash» model, but it has two consequences nobody
has designed yet:

* the wallet may go **negative** (a debt the next top-up clears) — intentional,
  so a delivery is never blocked, but the wallet screen does not explain it;
* there is no refund, dispute or `cod_collected → refunded` path, and no proof of
  the cash handover beyond the delivered checkpoint.

## DEBT-065 — the audit's live-DB scenarios have never run

`supabase/FULL_AUDIT.sql` and the RPC scenarios in
`docs/COMPREHENSIVE_TEST_PLAN.md` were written during the Alpha audit but could not
be executed: the `SUPABASE_ACCESS_TOKEN` in that environment returned
`401 {"message":"Invalid access token"}`, and no `DATABASE_URL` / DB password was
available. Every schema number in `supabase/FULL_AUDIT_RESULTS.md` is derived from the
54 migration files, not from production. The payment scenarios in particular are ready
but unexecuted: `supabase/verify_0056.sql` (read-only) and
`supabase/test_0056_payment_rpc.sql` (each block rolled back). Unblock: set a fresh token
under Settings → Project settings → Secrets, then run the audit script.

## DEBT-066 — migrations 0055 + 0056 are written but not applied

`supabase/migrations/0055_alpha_audit_fixes.sql` fixes two critical findings
(`otp_requests` had RLS off; the backend accepted only 2–4 of the 15 admin-enabled
payment methods), and `0056_payment_methods_unify.sql` closes the last three writers
(`grocery_orders`, `shipments`, `school_invoices` / `pay_school_invoice`). Both are
idempotent and `verify_0055.sql` / `verify_0056.sql` prove each change, but neither has
been run against `myptlgscewojxsisulwt`. Until they are, anon clients can read every
pending OTP hash and 11 of 15 payment methods stay unstorable.

## DEBT-067 — no `ride-recordings` bucket

The acceptance checklist names `service-images`, `vehicle-images`, `school-logos` and
`ride-recordings`. The first three exist (plus `service-art`, `market`,
`payment-proofs`, `avatars`, `documents` = 8). `ride-recordings` is created by **no**
migration, and nothing in `lib/` uploads a recording yet.

## DEBT-068 — grace deadlines need pg_cron

Restates the third point of DEBT-063 with the audit's evidence: `pg_cron` is not
installed on the project, so `check_shipment_payment_deadlines()` never fires on its
own. A captain can hold a parcel forever with an unpaid balance; the parcel is only
returned to the auction if an operator calls the function by hand. There is now a demo
counterpart (`DemoShipmentRepository.expireUnpaid`) and a dashboard control for the
grace value, so the only missing piece is the schedule.

## DEBT-069 — Market (طازة) has no feature flag

`FeatureFlags` has `grocery_enabled` (the grocery chain) but no `market_enabled`. The
dashboard cannot hide the طازة market. Adding it needs a route guard as well as a flag,
which is why it was documented rather than implemented in a test-only pass.

## DEBT-070 — Market delivery price and minimum order are hardcoded

`AppConfig.marketDeliveryFee = 15` and `AppConfig.marketMinOrder = 50`. Every other
money value is admin-editable; these two are not.

## DEBT-071 — tax, cancellation fee and waiting fee are editable but never applied

`PricingRules` parses `tax_pct`, `cancellation_fee` and `waiting_fee` from
`app_settings.pricing_rules`, and `/pricing` lets an admin set them — but no checkout
or receipt adds a tax line, and no screen charges the two fees. An admin who sets 14 %
VAT sees no change, which is worse than not offering the field.

## DEBT-072 — `pricing_rules` is never seeded

No migration inserts the `pricing_rules` row. The app falls back to
`PricingRules.defaults` (1 / 1.4 / 2.8, 10 % commission, 0 % tax), so behaviour is
correct — but the first admin save is also the first insert, and a dashboard that has
never been saved looks like it has no pricing at all.

## DEBT-073 — nineteen dashboard flag toggles are inert

22 toggles are rendered; only `use_new_shells`, `safety_panel_enabled` and
`realtime_enabled` are read from the database. This is deliberate (a stale `false` row
used to replace shipped screens with «قيد التطوير»). The panel copy now says so
instead of claiming every row is read. Open question for the product owner: hide the
other nineteen, or keep them as a staging area.

## DEBT-074 — no payment gateway for any method

All fifteen methods are selectable and storable; none charges anything. Visa,
Mastercard, Meeza, Apple Pay, Google Pay, ValU and the four cash wallets have no
provider integration, so an Alpha that enables them is promising a flow it cannot
complete. Either restrict the enabled set to `cash` + `wallet` for Alpha, or label the
rest «قريباً».

## DEBT-075 — index naming is split

25 of 84 explicit indexes use the `idx_` prefix; the rest end in `_idx` or have no
convention. The audit target of «138 `idx_*`» cannot be reached by counting alone — it
was almost certainly counting primary-key and unique indexes too (~140 total).

## DEBT-076 — طازة orders store no payment method

`market_orders` (`0001_schema.sql:278`) has `subtotal`, `delivery_fee`,
`discount_amount`, `total`, `promo_code` and `status` — and **no `payment_method`**. The
method exists only on the `requests` row the order points at (`request_id`, and
`requests.market_order_id` back), which `0055` constrains to the fifteen codes. An earlier
draft of `0055` assumed the column existed, added a `NOT VALID` check on it and aborted
the whole migration with `42703 column "payment_method" does not exist`; that statement is
removed and `verify_0056.sql` §1c now asserts the stale constraint is gone.

**Why it matters:** «كيف دفع هذا الطلب؟» cannot be answered from the market order alone —
it needs a join, and if the order was created without a ride request there is no method
at all.

**Closes with:** `alter table public.market_orders add column payment_method text` +
the fifteen-code check + writing it from the طازة checkout, or an explicit decision that
طازة always settles through the linked request.

## DEBT-077 — demo mode has no UI for the grace flow

`DemoShipmentRepository` now exposes `walletBalance`, `platformFeePercent`,
`graceMinutes` and `expireUnpaid()`, so the insufficient-balance and deadline cases are
testable and behave like `0054`. No screen drives them: a sales demo still cannot show
«قبضت الشحنة بلا رصيد» without editing a test.

## Deliberately not queued: 20270336_refusal_cases

The file `20270336_refusal_cases.sql` exists in a task agent's tree and is **not** in this repo, on purpose. Its three tables answer 404 in production, nothing in main reads them, and nothing in any branch reads them either: it is a migration that never ran for a feature that does not exist yet. Recorded here so that a later reader who finds it missing does not assume an oversight and apply it.
