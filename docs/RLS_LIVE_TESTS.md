# RLS live verification — three real sessions

Part E proved the policies with SQL-level claim injection. This is the other
half: **real sign-in** (`POST /auth/v1/token?grant_type=password`), a real JWT,
and the same request through PostgREST that the app sends. RLS that only holds
for a hand-crafted `request.jwt.claims` is RLS that has never met a token.

Run on **2026-11-27** against `myptlgscewojxsisulwt`.

## Sessions

| session | account | user id |
|---|---|---|
| rider | `rider-test@tawsila.local` | `95f920d7-e480-0873-46c5-64920fe5a4cb` |
| captain | `captain-test@tawsila.local` | `827840aa-385d-aed3-0954-7e095687ca8e` |
| admin | `admin-test@tawsila.local` | (seeded admin) |

Tokens are deliberately **not** recorded here: they are 1-hour credentials and a
document is forever. Reproduce with:

```bash
URL=$(jq -r .SUPABASE_URL ../defines.json); KEY=$(jq -r .SUPABASE_ANON_KEY ../defines.json)

login() {
  curl -s -X POST "$URL/auth/v1/token?grant_type=password" \
    -H "apikey: $KEY" -H "Content-Type: application/json" \
    -d "{\"email\":\"$1\",\"password\":\"$2\"}" | jq -r .access_token
}

# export SEED_PASSWORD to the password you set when you ran SEED_TEST_USERS.sql
R=$(login rider-test@tawsila.local "$SEED_PASSWORD")
C=$(login captain-test@tawsila.local "$SEED_PASSWORD")
A=$(login admin-test@tawsila.local "$SEED_PASSWORD")

curl -s "$URL/rest/v1/users?id=eq.$RIDER_ID&select=id,name" \
  -H "apikey: $KEY" -H "Authorization: Bearer $R"
```

## Results — 11 scenarios

| # | actor | request | expected | measured | verdict |
|---|---|---|---|---|---|
| S1 | rider | `GET users?id=eq.<rider>` | own row only | `200` — `[{"id":"95f9…","name":"Test Rider"}]` | ✅ |
| S2 | rider | `GET users?id=eq.<captain>` | nothing | `200` — `[]` | ✅ |
| S3 | anon (anon key) | `GET users?select=id&limit=3` | nothing | `200` — `[]` | ✅ |
| S4 | rider | `PATCH users?id=eq.<captain>` `{name:"hijacked"}` | no rows, no change | `200` — `[]`; captain name still `Test Captain` | ✅ |
| S5 | rider | `GET captain_profiles?select=user_id,is_female_verified` | nothing (verification flags are private) | `200` — `[]` | ✅ |
| S6 | rider | `GET idempotency_keys` | denied | `403` `42501 permission denied for table idempotency_keys` | ✅ |
| S7 | captain | `POST emergency_alerts` (own `user_id`) | created | `201` with the inserted row | ✅ |
| S8 | rider | `GET emergency_alerts?user_id=eq.<captain>` | nothing | `200` — `[]` | ✅ |
| S9 | admin | `GET emergency_alerts?user_id=eq.<captain>` | the row | `200` — the S7 row | ✅ |
| S10 | rider | `POST emergency_alerts` with `user_id=<captain>` | rejected | `403` `42501 new row violates row-level security policy` | ✅ |
| S11 | rider | `GET grocery_orders?select=user_id` | only own orders | `200` — 11 rows, one distinct `user_id` (the rider) | ✅ |

Also measured earlier in the same session: an anonymous `POST
/rest/v1/rpc/place_grocery_order` answers `401 42501 permission denied for
function place_grocery_order`, which is the revocation in migration 0050 doing
its job (PUBLIC used to grant `anon` EXECUTE).

Teardown: the S7/S9 alert (`note = "rls-live-probe"`) was deleted by the admin
session afterwards (`DELETE … → 204`) and the captain's name was re-read to
confirm S4 changed nothing. No test rows remain.

## What this does not cover

- **Storage policies** (`storage.objects`) — no object was uploaded under any of
  the three sessions.
- **Realtime authorization** — a subscription is authorized by the same JWT, but
  the channel filter is separate; part G's realtime proof covered `offers`, not
  per-user RLS on every published table.
- **Service-role traffic** — the admin dashboard uses a service key that bypasses
  RLS by design; only the admin *session* path is exercised here.
- `DELETE` on tables other than `emergency_alerts` was not attempted.

## Reproducing the whole file

`test/integration/rls_live_test.dart` re-runs ten of these eleven scenarios from
Dart, each with its own password session (S1–S6, S7, S8, S9, S10; the captain
insert in S7 is curl-only because the Dart suite does not write). Measured:
10/10 passed on 2026-11-27. `sos_e2e_test.dart` covers the admin transition path.
This table records one run; the suite records the next.
