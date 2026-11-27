# Phase A.5 — Verification checkpoint (blocks Step 6)

The app has 32 migrations and 5 Edge Functions that have **never touched a real
Postgres**. Steps 1–5 were verified structurally (`flutter test` reads the SQL
text). Step 6 builds booking, tracking, chat and rating on top of those tables,
so the schema must be proven first.

Work top to bottom. Every item has the command, the expected result and what to
do when it is not. Do not start Step 6 until the last box is ticked and the
sign-off at the end is filled.

> **Status 2026-11-22 — Step 6 started on demo data, not on this sign-off.** The
> author could not create the SQL test users (uuid placeholders, `instance_id`),
> so the manual scenarios were deferred (DEBT-010) and Steps 6's four screens
> were built against `DemoRideRepository` with every flag off. This checklist is
> still the gate for the *Supabase* half: it stays Open, and DEBT-001/DEBT-011
> stay Open with it.

---

## 0. Preconditions

| | check | how |
|---|---|---|
| [ ] | Supabase CLI installed | `supabase --version` (≥ 2.x) |
| [ ] | Docker running (local path) *or* a hosted project (remote path) | `docker info` / dashboard |
| [ ] | `supabase/config.toml` present | already in the repo, `project_id = "tawsellni"` |

`config.toml` is committed: it carries the local ports, the storage limit and the
`verify_jwt = false` entries for `request-otp` / `verify-otp` (they run before a
session exists). Change `project_id` only if you rename the project; the CLI
writes it on `supabase link`.

---

## 1. The staging project exists

- [ ] Project created — name: `________________` region: `________________`
- [ ] Its database password is in the password manager (never in the repo)
- [ ] `AppConfig`/CI secrets hold the **staging** URL + anon key, not production

Local alternative: `supabase start` (prints the same URL/keys).

---

## 2. `supabase link` succeeds

```bash
supabase link --project-ref <STAGING_REF>
```

- [ ] prints `Finished supabase link.`
- [ ] `supabase projects list` shows the project as linked

The app itself can be pointed at the project without a terminal: **`/connect`**
(link at the bottom of the login screen) stores the URL + anon key on the device
and shows `schemaMissing` until this checklist reaches step 3. Linking the client
is not linking the database — both are listed here on purpose.

**Client linked 2026-11-21:** `/connect` took
`https://myptlgscewojxsisulwt.supabase.co` + the publishable key; the probe
answered `ok` and the save reported «تم ربط المشروع myptlgscewojxsisulwt», so the
app now reads the real schema instead of demo data. Found on the way: release
builds strip the `assert` inside `Supabase.instance`, so the “is the SDK started?”
probe answered *true* on an SDK that was never started and `dispose()` threw
(«تعذّر تشغيل الاتصال»). `backend_connector.dart` now probes the `late client`
field, which throws in every build mode.

**No terminal at all:** paste `supabase/APPLY_ALL.sql` into the dashboard SQL
Editor once and press Run. That single file holds migrations 0001…0032 in order,
their `supabase_migrations.schema_migrations` entries and `verify_migrations.sql`,
so it covers steps 3–4 and skips step 2 (`link`). Regenerate it after adding a
migration with `bash scripts/build_apply_all.sh`.

Faster: `bash scripts/supabase_link.sh` does steps 2–5 in one go (it reads
`SUPABASE_ACCESS_TOKEN`, `SUPABASE_PROJECT_REF`, `SUPABASE_DB_PASSWORD` from the
environment, writes nothing but a public `.env`). `--check` validates without
any network call.

**No account token? Use a connection string.** The script migrates the project
without `link` and without a token when `SUPABASE_DB_URL` (or `DATABASE_URL`) is
set — keep it in the project secrets, never in the chat or a tracked file:

```bash
# Dashboard → Settings → Database → Connection string → Session pooler (port 5432)
bash scripts/supabase_link.sh --check   # validates; prints the URL without the password
bash scripts/supabase_link.sh           # dry-run → db push → verify → .env
```

Session pooler (5432) or direct connection only: port 6543 is the transaction
pooler and cannot run every migration statement, so the script refuses it. The
direct host `db.<ref>.supabase.co` is IPv6-only. Edge Functions still need a
Management API token (or deploy the five from the dashboard editor).

**No database password either? Use the Management API.** With only
`SUPABASE_ACCESS_TOKEN` + `SUPABASE_PROJECT_REF` the script posts each migration
to `POST /v1/projects/<ref>/database/query` — the endpoint behind the dashboard
SQL editor — so no Postgres connection is opened at all (no pooler, no IPv6
concern). It prints one HTTP status per file, stops at the first failure, then
records all 32 versions in `supabase_migrations.schema_migrations` so a later
`supabase db push` does not re-apply them. The endpoint is Beta: the token needs
Database → Read-write (otherwise 403), and 429 means wait a minute.

```bash
# Account → Access Tokens → Generate new token (sbp_…), then project secrets
# supabase.com/dashboard/project/<ref> → the 20-char id
bash scripts/supabase_link.sh --check   # no network call
bash scripts/supabase_link.sh           # probe → 32 migrations → verify → .env
```

`project-ref` is the 20-char id in the dashboard URL, not the project name.

---

## 3. All migrations applied (0001 → 0032)

```bash
# local
supabase db reset

# hosted
supabase db push
```

- [x] 32 files applied in filename order (0001 … 0032), no error
      **Done 2026-11-21 through the dashboard SQL Editor with
      `supabase/APPLY_ALL.sql` — 32/32, no red error, 32 rows recorded in
      `supabase_migrations.schema_migrations`. Project ref
      `myptlgscewojxsisulwt` — confirmed live: the host resolves and
      `GET /rest/v1/` answers `401 No API key found` (correct: no key sent).**
- [ ] `supabase migration list` shows local and remote in sync — n/a for the
      SQL Editor path (no local Docker project); the 32 recorded versions are
      exactly what a later `supabase db push` compares against, so it will not
      re-apply them
- [ ] second run is clean (idempotency):

```bash
for f in supabase/migrations/*.sql; do
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -q -f "$f" || echo "FAILED $f"
done
```

Expected: no `FAILED` line.

> Phase A added ten of the 32 (0023–0032). The earlier 22 must run first — 0032
> reads `users`, `captain_profiles`, `requests`, `services`, `school_invoices`.

---

## 4. `verify_migrations.sql`: every row `OK`

```bash
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/verify_migrations.sql
```

- [ ] result set 1: every row has `status = OK` (0 `MISSING`)
- [ ] result set 2: `schema_ready = 1`
- [ ] output saved next to the PR (or pasted in the sign-off below)

**2026-11-22:** the paste ran and 32/32 migrations were recorded, but the final
`result` grid was not saved, and `verify_migrations.sql` has not been re-run on
its own since. Until it prints `OK — المخطط جاهز`, treat the schema checks below
as unconfirmed.

`APPLY_ALL.sql` already ends with this file, so the paste that applied the
migrations also printed the result: the final grid has one row with `result`,
`public_tables`, `rls_tables` and `migrations_recorded`. `migrations_recorded =
32` confirms the record step; `result = OK — المخطط جاهز` confirms every check.
If the grid is gone, re-run only this file (it is read-only).

At minimum these four rows must be `OK` — they are the Step 5 additions:

```
column    | users.gender                              | OK
column    | user_safety_settings.female_driver_only   | OK
column    | captain_profiles.is_female_verified       | OK
function  | eligible_captains_for_ride(uuid,uuid)     | OK
```

---

## 5. Edge Functions deployed (5 total, 3 new in Step 4)

```bash
supabase functions deploy validate-pin
supabase functions deploy trigger-sos
supabase functions deploy share-ride
supabase functions deploy request-otp
supabase functions deploy verify-otp
```

- [x] `request-otp` deployed 2026-11-22 (`Deployed Functions on project myptlgscewojxsisulwt`)
- [x] `verify-otp` deployed 2026-11-22
- [ ] `validate-pin`, `trigger-sos`, `share-ride` not deployed yet
- [ ] `supabase functions list` shows five `ACTIVE`

**First deployment — 2026-11-22** (from the workspace, `npx supabase@latest` 3.2.0,
after `SUPABASE_ACCESS_TOKEN` was added to the project secrets — never pasted in
chat, never written to the repo):

```bash
npx supabase functions deploy request-otp --project-ref <ref> --no-verify-jwt --yes
npx supabase functions deploy verify-otp  --project-ref <ref> --no-verify-jwt --yes
npx supabase secrets set OTP_DEBUG=true OTP_PEPPER=<random> OTP_PASSWORD_SECRET=<random> \
  --project-ref <ref> --yes
```

`OTP_PEPPER` and `OTP_PASSWORD_SECRET` were generated in-place with
`openssl rand -hex 24` so the value never appeared in a command line, a log or
the repo. `OTP_PASSWORD_SECRET` **must not stay empty**: `verify-otp` derives the
account password as `sha256(phone + ':' + secret)`, so an empty secret lets
anyone compute any user's password from their phone number.

Live checks, over plain HTTP with no apikey and no session (they would answer
`401` if Verify JWT were still on, `404` if the slug were wrong):

```text
POST /functions/v1/request-otp {"phone":"01000000001","channel":"whatsapp"}
  → 200 {"ok":true,"channel":"whatsapp","expires_in":300,"resend_after":45,"debug_code":"5787"}
POST /functions/v1/verify-otp  {"phone":"01000000001","code":"0000"}
  → 401 {"error":"invalid_code","attempts_left":4}
POST /functions/v1/verify-otp  {"phone":"01000000001","code":"5787"}
  → 200 {ok, session{access_token,refresh_token,expires_in}, user{id,phone}, is_new}
```

The third call created one synthetic user for `01000000001` (`+201000000001`) in
the project; delete it from Authentication → Users when it is no longer useful.

Before the deployment the same two POSTs answered
`404 {"code":"NOT_FOUND","message":"Requested function was not found"}`, and the
CORS preflight answered `404` with `access-control-allow-origin: *` but no
`access-control-allow-methods` — which is why the app reported «لم يصل الطلب إلى
الخادم» (the SDK records status `0`) rather than a server error.

- [x] secrets set (values never in the repo):

```bash
supabase secrets set SUPABASE_SERVICE_ROLE_KEY=… SMS_PROVIDER_KEY=…
```

- [ ] `deno test --no-check supabase/functions/validate-pin/index.test.ts` → 7 passed
- [ ] `… trigger-sos/index.test.ts` → 5 passed
- [ ] `… share-ride/index.test.ts` → 7 passed

For a project with **no messaging account yet**, set `OTP_DEBUG=true` (dashboard:
Edge Functions → Secrets, or `supabase secrets set OTP_DEBUG=true`). `request-otp`
then skips the WhatsApp/SMS call entirely and returns the code, which the app
shows as «كود التطوير: NNNN» on the OTP screen. It is a development switch: with
it unset nothing is skipped and a missing provider still answers `delivery_failed`.
The same toggle in the dashboard must also leave **Verify JWT off** for
`request-otp` and `verify-otp` (they run before a session exists, and a
`sb_publishable_…` key is not a JWT).

`validate-pin`, `trigger-sos` and `share-ride` keep JWT verification **on**: they
must know who is calling. Setting `verify_jwt = false` on them would let anyone
trigger an SOS for any ride.

---

## 6. Three manual scenarios work

Run each as a real signed-in user (staging only). Reset afterwards.

### 6.1 `female_driver_only` excludes male captains

Setup: rider A (users.gender = `female`), captain F (`is_female_verified = true`,
`docs_verified = true`, `active = true`), captain M (same, `is_female_verified =
false`).

```sql
-- preference ON
update user_safety_settings set female_driver_only = true where user_id = '<A>';
select * from eligible_captains_for_ride('<A>', null);
-- expect: exactly captain F

-- preference OFF
update user_safety_settings set female_driver_only = false where user_id = '<A>';
select * from eligible_captains_for_ride('<A>', null);
-- expect: F and M, and no captain with docs_verified = false
```

- [ ] ON → only the verified female captain
- [ ] OFF → every verified captain (male included)
- [ ] a captain with `docs_verified = false` appears in **neither** list
- [ ] in the app: the switch is visible for the female rider, absent for a male
      rider, present-with-note for an account whose gender is null

### 6.2 `ride_pin` accepts four digits only

```sql
update requests set ride_pin = '12'    where id = '<ride>';  -- must fail
update requests set ride_pin = '12a4'  where id = '<ride>';  -- must fail
update requests set ride_pin = '1234'  where id = '<ride>';  -- must pass
```

- [ ] the two bad values raise `violates check constraint "requests_ride_pin_format_check"`
- [ ] the good value updates
- [ ] `select * from validate_pin` via the Edge Function accepts `1234` and
      rejects `123` / expired attempts

### 6.3 a fourth contact is rejected

```sql
update user_safety_settings
   set emergency_contacts = '[
     {"name":"a","phone":"01000000000"},
     {"name":"b","phone":"01000000001"},
     {"name":"c","phone":"01000000002"},
     {"name":"d","phone":"01000000003"}]'::jsonb
 where user_id = '<rider>';
-- expect: violates check constraint "user_safety_settings_contacts_check"
```

- [ ] four contacts rejected
- [ ] three contacts accepted
- [ ] the app's contacts editor refuses to add the fourth row (UI guard)

---

## 7. Realtime (needed by Step 6, verify now)

> **Updated 2026-11-26 (Phase 12 Part C):** eight tables are now published —
> `shipments`, `shipment_checkpoints`, `grocery_orders` (0033/0035) plus
> `requests`, `trips`, `messages`, `notifications`, `emergency_alerts` (0040) —
> and the four mutable ones are at `REPLICA IDENTITY FULL` (0041). The steps
> below are still open because **no client has subscribed yet**; see
> `supabase/REALTIME_GUIDE.md` §5 for the scripted manual test.

- [x] `messages` and `requests` are in the `supabase_realtime` publication
      (2026-11-26; all eight published tables are listed in
      `supabase/REALTIME_GUIDE.md` §4):

```sql
select tablename from pg_publication_tables
 where pubname = 'supabase_realtime' and schemaname = 'public';
```

- [ ] a second client sees a new `messages` row within ~1s (or: the polling
      fallback is documented as the accepted behaviour)
- [ ] an outsider client receives nothing (RLS applies to Realtime too)

Both lines were applied by `0040_governorates_and_realtime.sql` (guarded by
`pg_publication_tables`, so it is safe to re-run); no manual `alter publication`
is needed on a project at migration 41 or later.

---

## 8. Debt and docs updated

- [x] **DEBT-009 closed 2026-11-21** — schema applied *and* client linked
- [ ] `tech_debt.md`: **DEBT-001** marked `Closed` with the date + project ref,
      or kept `Open` with the exact step that failed
- [ ] `supabase/verify_migrations.sql` output attached
- [ ] `supabase/TESTING_GUIDE.md` followed (RLS scenarios + write-path checks)
- [ ] any migration edited → a **new** migration, never an edited file that has
      already run

---

## 9. Sign-off

```
Checkpoint:      Phase A.5
Date:            2026-11-21
Project ref:     myptlgscewojxsisulwt
Project URL:     https://myptlgscewojxsisulwt.supabase.co
Region:          ____________________
Path used:       dashboard SQL Editor — supabase/APPLY_ALL.sql (no CLI, no password)
Migrations:      32 applied / 0 failed  (32 rows in schema_migrations)
verify rows:     pending the final `result` row of the same paste
Edge Functions:  2 deployed / 5 (request-otp + verify-otp live 2026-11-22, 3 pending)
Scenarios:       6.1 [ ]  6.2 [ ]  6.3 [ ]  realtime [ ]
DEBT-001:        Partly closed 2026-11-26 — verify_all.sql 95 checks / 90 OK / 0 MISSING = PASS; Edge Functions + app smoke test pending
DEBT-010:        Closed 2026-11-26 — 4 test users seeded (SEED_TEST_USERS.sql, verify 16/16 OK)
Step 6:          started 2026-11-22 in demo mode by explicit override (four flags off)
Signed:          ____________________
```

**Step 6 may start only after** the user replies
`تم الـcheckpoint بنجاح` — or explicitly overrides it with
`تجاوز الـcheckpoint، ابدأ Step 6 في demo mode` (in that case the four Step 6
screens will be built against demo data and DEBT-001 stays Open).
