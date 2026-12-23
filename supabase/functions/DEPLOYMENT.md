# Edge Functions — deployment & smoke tests

Five functions live in `supabase/functions/`. This is the operational half:
what each one needs, how to deploy it, and the exact calls that prove it is
alive.

> **State 2026-11-26, project `myptlgscewojxsisulwt`:** 5/5 deployed and
> `ACTIVE` (`supabase functions list`). `validate-pin`, `trigger-sos` and
> `share-ride` are version 3: the live smoke test below found a 500 and it was
> fixed, then a second deploy removed the phone number and message body from the
> placeholder log line. Messaging is still a placeholder — see §7 and DEBT-007.

---

## 1. Prerequisites

| | what | check |
|---|---|---|
| [ ] | Supabase CLI ≥ 2.x | `npx --yes supabase@2 --version` (or `supabase --version`) |
| [ ] | an authenticated CLI | `SUPABASE_ACCESS_TOKEN` in the environment **or** `supabase login` |
| [ ] | the project linked | `supabase/.temp/linked-project.json` → `.ref`, or pass `--project-ref` on every command |
| [ ] | Docker **not** required | the CLI bundles Deno sources itself |

Foundational secrets are injected by the platform and must never be set by hand:
`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`,
`SUPABASE_DB_URL`.

---

## 2. Secrets — what each function actually reads

Set them with:

```bash
supabase secrets set WHATSAPP_TOKEN=... WHATSAPP_PHONE_ID=... OTP_PEPPER=...
supabase secrets list        # names only, values are never printed
supabase secrets unset KEY   # remove one
```

| function | secrets read by today's code | notes |
|---|---|---|
| `request-otp` | `WHATSAPP_TOKEN`, `WHATSAPP_PHONE_ID`, `WHATSAPP_TEMPLATE`, `SMS_PROVIDER_URL`, `SMS_PROVIDER_TOKEN`, `SMS_SENDER`, `OTP_PEPPER` | `OTP_DEBUG=true` skips delivery and returns `debug_code` — **development projects only** |
| `verify-otp` | `OTP_PEPPER`, `OTP_PASSWORD_SECRET` | the deterministic account password; change it only with a plan, existing accounts keep the old one |
| `validate-pin` | **none** | reads `requests` with the injected service role; no provider call |
| `trigger-sos` | **none today** | messaging is `console.log` only (DEBT-007). When real delivery lands it will read `TWILIO_ACCOUNT_SID` / `TWILIO_AUTH_TOKEN` / `TWILIO_PHONE` |
| `share-ride` | `PUBLIC_TRACK_BASE_URL` *(optional)* | defaults to `https://tawsellni.app`; same Twilio plan as `trigger-sos` for delivery |
| `forager-company-lookup` | `FORAGER_API_KEY`, `FORAGER_ACCOUNT_ID` | server-side only; the key goes in the `X-API-KEY` header and the account ID in the path. Each successful lookup spends 1 Forager credit. Copy the account ID from the Forager Profile page (`https://app.forager.ai/profile`). |

Never commit a secret, never put one in `config.toml`, and never print one in a
terminal that is being recorded. Rotating `OTP_PEPPER` invalidates every code in
flight; rotating `OTP_PASSWORD_SECRET` locks existing OTP accounts out until the
next `verify-otp` mints a new password.

---

## 3. Deployment commands

```bash
# everything (skips folders without an index.ts)
supabase functions deploy --project-ref <REF>

# one function
supabase functions deploy validate-pin --project-ref <REF>
supabase functions deploy trigger-sos  --project-ref <REF>
supabase functions deploy share-ride   --project-ref <REF>
supabase functions deploy request-otp  --project-ref <REF>
supabase functions deploy verify-otp   --project-ref <REF>
supabase functions deploy forager-company-lookup --project-ref <REF>

# what is live
supabase functions list --project-ref <REF>
```

JWT verification follows `supabase/config.toml`:

```toml
[functions.request-otp]
verify_jwt = false      # called before a session exists
[functions.verify-otp]
verify_jwt = false
```

`validate-pin`, `trigger-sos`, `share-ride` and `forager-company-lookup` keep the
default (`verify_jwt = true`), so every call must carry a real user access token
— the anon key alone is not enough for a signed-out client.

Deploying is idempotent: the CLI uploads `index.ts` (+ `deno.json`) and bumps
`VERSION`. A deploy does **not** restart the database and does not touch data.

### Local run before deploying

```bash
supabase functions serve validate-pin --env-file supabase/.env.local
# then POST to http://localhost:54321/functions/v1/validate-pin
```

---

## 4. curl tests (measured 2026-11-26)

Common prefix:

```bash
BASE="$SUPABASE_URL/functions/v1"
TOKEN=$(curl -s -X POST "$SUPABASE_URL/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d '{"email":"rider-test@tawsila.local","password":"<SEED_PASSWORD>"}' | jq -r .access_token)
RIDE=<a real requests.id owned by that rider>
```

### 4.1 `validate-pin`

```bash
curl -s -X POST "$BASE/validate-pin" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d "{\"ride_id\":\"$RIDE\",\"pin\":\"0000\"}"
# 200 {"valid":false,"locked":false,"locked_until":null,"reason":"mismatch","attempts_left":2}

curl -s -X POST "$BASE/validate-pin" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d "{\"ride_id\":\"$RIDE\",\"pin\":\"1234\"}"
# 200 {"valid":true,"locked":false,"locked_until":null,"reason":"match",...}
```

Three wrong PINs in a row return `"locked":true` and a `locked_until` 60 s ahead;
the counter lives in the database, so restarting the function does not reset it.

### 4.2 `share-ride`

```bash
curl -s -X POST "$BASE/share-ride" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d "{\"ride_id\":\"$RIDE\",\"contact_phone\":\"01012345678\"}"
# 201 {"ok":true,"token":"0c08ac5b-…","link":"https://tawsellni.app/track/<ride>?t=0c08ac5b-…",
#      "shared_count":1,"delivery":"placeholder_only"}
```

The token is appended to `requests.shared_with`. The 11th share for one ride
returns `429 {"error":"share_limit_reached","limit":10}`.

### 4.3 `trigger-sos`

```bash
curl -s -X POST "$BASE/trigger-sos" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d "{\"ride_id\":\"$RIDE\",\"lat\":30.0444,\"lng\":31.2357,\"note\":\"smoke test\"}"
# 201 {"ok":true,"alert_id":"2014cd18-…","contacts_notified":0,"sms_queued":false,
#      "admins_notified":2,"delivery":"placeholder_only"}
```

`contacts_notified` counts the trusted contacts on the rider's safety row (0 for
`rider-test`); `admins_notified` counts `users.role = 'admin'` rows that received
a `notifications` entry.

### 4.4 `forager-company-lookup` (mocked test only so far)

The function calls the public company lookup on the official Forager host,
`POST https://api-v2.forager.ai/api/{account_id}/datastorage/website_detail_lookup/`,
with the `X-API-KEY` header. Both settings come from the server-side environment
only:

```ts
const accountId = Deno.env.get('FORAGER_ACCOUNT_ID'); // Forager Profile page
const apiKey = Deno.env.get('FORAGER_API_KEY');        // secret, never logged
headers: { 'X-API-KEY': apiKey ?? '', 'Content-Type': 'application/json' }
```

The Forager Website Details Lookup spends **1 credit** per successful call (no
credits when no website matches). The local test mocks the Forager response and
makes no network call:

```bash
cd supabase/functions/forager-company-lookup && deno task test
```

```bash
# live call — run only after the owner approves this exact domain
curl -s -X POST "$BASE/forager-company-lookup" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"domain":"example.com"}'
# 200 {"ok":true,"company":{"id":…,"domain":"example.com","tranco_rank":…,
#      "similarweb_rank":…,"similarweb_traffic":…,"technologies":[…]}}
```

Error replies: `422 invalid_domain`, `400 invalid_json`, `503 not_configured`
(`FORAGER_API_KEY` or `FORAGER_ACCOUNT_ID` missing), `404 not_found`,
`502 auth_failed` (401), `502 account_forbidden` (403), `402 no_credits`,
`429 rate_limited`, `504 timeout`. The key is never echoed in a reply or log.

### 4.5 Error paths (no ride needed)

```bash
curl -s -o /dev/null -w '%{http_code}\n' -X POST "$BASE/validate-pin" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' -d '{}'          # 401

curl -s -X GET "$BASE/validate-pin" -H "apikey: $ANON_KEY" \
  -H "Authorization: Bearer $TOKEN"                                          # 405 method_not_allowed

curl -s -X POST "$BASE/validate-pin" -H "apikey: $ANON_KEY" \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"ride_id":"","pin":"12"}'                                             # 422 ride_id_required
```

Measured matrix on the deployed functions:

| call | status | body |
|---|---|---|
| `POST validate-pin` without `Authorization` | **401** | `UNAUTHORIZED_NO_AUTH_HEADER` (gateway) |
| `GET validate-pin` | **405** | `{"error":"method_not_allowed"}` |
| `POST validate-pin {}` | **422** | `{"error":"ride_id_required"}` |
| `POST validate-pin` with `pin:"12"` | **422** | `{"error":"pin_invalid"}` |
| `POST validate-pin` unknown ride | **404** | `{"error":"ride_not_found"}` |
| `POST trigger-sos` with `lat:500` | **422** | `{"error":"invalid_lat"}` |
| `POST trigger-sos` unknown ride | **404** | `{"error":"ride_not_found"}` |
| `POST share-ride` with `contact_phone:"12345"` | **422** | `{"error":"invalid_phone"}` |
| `POST share-ride` unknown ride | **404** | `{"error":"ride_not_found"}` |
| `OPTIONS validate-pin` (preflight) | **200** | CORS headers |

> **Bug this matrix caught (2026-11-26):** `trigger-sos` answered **500** for an
> unknown ride. `loadRide()` used a PostgREST embed
> `user_safety_settings(emergency_contacts)` on `requests`, but those tables have
> no foreign key between them (both reference `users`), so PostgREST could not
> resolve the relation and the request threw before the 404 branch. It is now
> two queries (ride, then the rider's safety row) and each dependency call is
> wrapped in `try/catch` that answers `500 {"error":"server_error"}`. Unit tests
> cover that branch; the deploy was repeated (version 2).

---

## 5. Verify a deployment

```bash
supabase functions list --project-ref <REF>
```

Measured 2026-11-26:

```
   NAME         | SLUG         | STATUS | VERSION | UPDATED_AT (UTC)
   share-ride   | share-ride   | ACTIVE | 3       | 2026-11-26
   trigger-sos  | trigger-sos  | ACTIVE | 3       | 2026-11-26
   verify-otp   | verify-otp   | ACTIVE | 2       | 2026-11-22
   request-otp  | request-otp  | ACTIVE | 2       | 2026-11-22
   validate-pin | validate-pin | ACTIVE | 2       | 2026-11-26
```

Runtime logs (per function, follows the stream):

```bash
supabase functions logs validate-pin --project-ref <REF>
```

`console.error` lines are the only failures worth paging on: they are named
`<function> load failed`, `… save failed`, `… alert insert failed`,
`… delivery failed`.

---

## 6. Troubleshooting

| symptom | cause | fix |
|---|---|---|
| `401 UNAUTHORIZED_NO_AUTH_HEADER` | the function has `verify_jwt = true` and the call has no `Authorization` | send a real user token; `apikey` alone is not a session |
| `401 UNAUTHORIZED_INVALID_JWT_FORMAT` | stale/rotated token | sign in again |
| `500` from a function that used to work | a query error inside the deps (embed, missing column) | `supabase functions logs <name>` → the `… failed` line names the step |
| `502 {"error":"delivery_failed"}` from `request-otp` | WhatsApp/SMS provider rejected the send | check `WHATSAPP_*` / `SMS_*`, or use `channel:"sms"` |
| `429 {"error":"rate_limited"}` | one code per 45 s per number | wait, or `OTP_DEBUG=true` on a dev project |
| `404 {"error":"ride_not_found"}` | the id is not a `requests` row (or not visible to the service role) | create the ride first |
| browser preflight fails | missing CORS headers | every handler answers `OPTIONS` with the `cors` object; keep it in new code |

---

## 7. Current state and what is still placeholder

| function | deno.json | index.ts | unit tests | deployed |
|---|---|---|---|---|
| `request-otp` | — | ✅ | — (no `index.test.ts`) | ✅ v2 |
| `verify-otp` | — | ✅ | — (no `index.test.ts`) | ✅ v2 |
| `validate-pin` | ✅ | ✅ | ✅ 8 tests | ✅ v2 |
| `trigger-sos` | ✅ | ✅ | ✅ 6 tests | ✅ v3 |
| `share-ride` | ✅ | ✅ | ✅ 8 tests | ✅ v3 |
| `forager-company-lookup` | ✅ | ✅ | ✅ 11 tests (mocked) | not deployed |

`deno test` in each of the three folders: **22 passed, 0 failed** (2026-11-26).

The placeholder log line no longer includes the phone number or the message
body: both are personal data and platform logs are retained, so it only records
that no provider is configured.

Still open (DEBT-007): `trigger-sos` and `share-ride` do **not** send anything —
`sendMessage()` logs a single line without the phone number or the body and
returns `false`, so both reply `"delivery":"placeholder_only"`. Wiring a real
provider is one function each; the request/validation/storage around it is done
and measured.

`request-otp` / `verify-otp` have no unit tests because they are written as a
single `Deno.serve` handler with the client created inline; extracting the
decision logic the way the other three do it is the prerequisite before adding
tests.

## Phase 12 Part F additions

| function | purpose | secrets |
|---|---|---|
| `health` | `GET` → 200 healthy / 503 degraded; probes REST, Realtime, Storage | platform `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` |
| `fraud-check` | `POST` → evaluates the five rules and writes `fraud_alerts` | platform keys + the caller's JWT |

Rate limiting is shared: `_shared/rate_guard.ts` wraps `validate-pin` (3/min),
`trigger-sos` (1/min), `share-ride` (10/h) and `request-otp` (1/45 s) at the
`Deno.serve` boundary. It needs `UPSTASH_REDIS_URL` and `UPSTASH_REDIS_TOKEN`
on **every** function that imports it; without them the limiter fails open
(DEBT-036).

```bash
# run the function tests locally (Deno ≥ 2, no Docker, no project needed)
deno test --no-check --allow-env --allow-net supabase/functions

# deploy after the secrets above exist
npx --yes supabase@2 functions deploy health --project-ref <ref>
npx --yes supabase@2 functions deploy fraud-check --project-ref <ref>
```

`health` and `fraud-check` have **not** been deployed in Part F (no deploy
authorisation in this chat); the 31 Deno tests pass locally.

### Follow-up migrations (no new function, nothing to deploy)

`0047_admin_2fa_enforce.sql` and `0048_account_deletion.sql` are pure SQL and
were applied to `myptlgscewojxsisulwt` on 2026-11-27 (`schema_migrations` = 48
rows). Order matters for the dashboard: apply **0046 → 0047**, because 0047
drops and recreates `admin_2fa_status()` with the third (`verified`) column the
panel reads. After 0047 an admin who has confirmed a factor must verify a code
before the panel loads any admin row (`is_admin()`), and after 0048 an account
deleted from the app is banned and its sessions are gone; restore needs
`admin_restore_account(uuid)` from support within 30 days. Verification scripts:
`supabase/verify_0047.sql` (19 checks) and `supabase/verify_0048.sql` (13).
