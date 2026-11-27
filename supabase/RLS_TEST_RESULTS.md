# RLS deep test — results (Phase 12 Part E, E2)

> **Measured run — 2026-11-26, project `myptlgscewojxsisulwt`.**
> Method: each block from `supabase/RLS_TESTS.sql` was executed through the
> Supabase Management API (`POST /v1/projects/{ref}/database/query`) inside
> `begin … rollback`, with `set local role authenticated` and
> `set_config('request.jwt.claims', '{"sub":…,"role":"authenticated"}', true)`,
> which is the identity PostgREST builds per request. Every block rolled back, so
> no row was written and no policy was changed. The script itself is the manual,
> re-runnable copy of the same ten scenarios.

**Result: 10/10 as expected**, plus two extra write checks (S11/S12) on the SOS
path.

---

## 1. The ten scenarios

| # | actor | reads | expected | **actual** | verdict |
|---|---|---|---|---|---|
| S1 | rider-test | own `users` row | 1 | **1** | PASS |
| S2 | rider-test | captain-test's `users` row | 0 | **0** | PASS |
| S3 | rider-test | `captain_profiles` | 0 | **0** | PASS (see §3) |
| S4 | captain-test | rider-test's `users` row | 0 | **0** | PASS |
| S5 | captain-test | own `captain_profiles` row | 1 | **1** | PASS |
| S6 | admin-test | `users` | 5 | **5** | PASS |
| S7 | parent-test | own children | 2 | **2** | PASS |
| S8 | parent-test | another guardian's children | 0 | **0** | PASS |
| S9 | captain-test | `absence_reports` of a guardian's students | 0 | **0** with 1 row present | PASS |
| S10 | rider-test | `absence_reports` | 0 | **0** with 1 row present | PASS |

Accounts: rider-test `95f920d7-e480-0873-46c5-64920fe5a4cb`, captain-test
`827840aa-385d-aed3-0954-7e095687ca8e`, parent-test
`ca808d49-ada1-7583-af72-5535ea9cc6fa`, admin-test
`0bb28d5f-04e0-f378-f7e2-9ca81483af4e`.

The `users` count of 5 in S6 is the whole population of the project (admin,
captain, rider, parent, matron) — the denial in S2/S4 is not an empty database,
it is a policy filtering one row out of five.

---

## 2. Why S9 and S10 needed a fixture

`absence_reports` had **0 rows**. A "0 rows visible" answer on an empty table is
indistinguishable from a broken policy, so S9/S10 insert one report **as the
parent** inside the transaction and then count as the captain / rider:

| check | actor | rows visible | verdict |
|---|---|---|---|
| S9 (fixture present) | captain-test | **0** | PASS — not this captain's line |
| S9b (control) | parent-test | **1** | PASS — the fixture really exists |
| S10 (fixture present) | rider-test | **0** | PASS |

S9b is what turns S9 from "nothing there" into evidence: the same transaction sees
1 row as the guardian and 0 as the captain.

---

## 3. S3 — the honest caveat

S3 returns 0, which is the expected answer, but the reason matters. The three
`captain_profiles` SELECT policies are:

1. `user_id = auth.uid()` — false for a rider;
2. `is_admin()` — false for a rider;
3. "a captain who made me an open offer" — no `offers` row exists;
4. "a captain I rode with" (`trips` join `requests`) — no `trips` row exists.

So S3 proves the *first two* arms deny correctly; the two "linked captain" arms
cannot be exercised until an offer or a trip exists. That is Part G work (a real
ride), not an RLS defect — and it is exactly the case scenario 1 of
`E2E_SCENARIOS.md` will create. Until then S3 is "deny by absence", not "deny by
link".

The same shape applies to `users."trip counterpart user"` and
`users."rider sees captains who offered"` in S2/S4: they are false because the
link does not exist yet.

---

## 4. Extra checks — the SOS write path

Part E found that `triggerSos` only set `requests.sos_triggered_at` and never
inserted into `emergency_alerts`, so the admin `/emergency` queue could never show
an app-triggered SOS. The repository now inserts one `open` alert per ride; these
two checks prove the policy accepts it and nothing else:

| # | actor | action | expected | **actual** |
|---|---|---|---|---|
| S11 | rider-test | insert alert for self, `kind='sos'`, `status='open'` | allowed | **inserted, `status=open`** |
| S12 | rider-test | insert alert for captain-test | denied | **ERROR 42501 — row-level security policy for "emergency_alerts"** |

`admins handle alerts` (`for all using is_admin()`) is what lets the admin panel
`update status → resolved`; it is unchanged and was already covered by the
`admin-test` reads in S6.

---

## 5. What this run does not prove

- **No JWTs were minted.** The claims were injected with `set_config`, which is
  what PostgREST does internally, but the full path `password sign-in → JWT →
  PostgREST → policy` was last exercised in the DEBT-001 run (two scenarios:
  cross-account `users` / `captain_profiles` denial). Repeating that path for all
  ten scenarios is Part G.
- **No write policy beyond `absence_reports` insert and `emergency_alerts
  insert`** was exercised here. Request/offer/trip writes have their own policies
  and will be covered by the E2E scenarios.
- Service-role calls bypass RLS by design; every check above used the
  `authenticated` role.
