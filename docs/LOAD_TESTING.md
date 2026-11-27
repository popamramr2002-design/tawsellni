# Load testing (k6) — staging only

`scripts/load-test.js` ramps 100 → 1,000 virtual users, sustains, then ramps to
zero. Thresholds: **p95 < 500 ms**, **error rate < 1%**.

## Do not run against production

The script writes requests. Run it only against a staging project seeded with
test users, and stop if the Realtime connection alert fires (ADR-001).

## Run

```bash
# k6 is not a dependency of this repository
k6 run \
  -e BASE_URL="https://<staging-ref>.supabase.co" \
  -e ANON_KEY="<staging anon key>" \
  -e ACCESS_TOKEN="<test rider access token>" \
  scripts/load-test.js
```

## What it exercises

| scenario | weight | endpoint |
|---|---|---|
| browse governorates | 1 | `GET /rest/v1/governorates?select=id,code,name_ar` |
| read open requests | 1 | `GET /rest/v1/requests?status=eq.searching&select=id` |
| health | 1 (every 10th iteration) | `GET /functions/v1/health` |

It deliberately does **not** create rides, accept trips or trigger SOS: those
mutate data and need coordinated fixtures. Those paths are covered by the E2E
scenarios in `supabase/E2E_SCENARIOS.md` (Part G).

## Result recording

Append a row to this file after each run:

| date | staging ref | max VUs | p95 | error rate | notes |
|---|---|---|---|---|---|
| — | — | — | — | — | not run yet (DEBT-035: no staging) |

## Known limits of this test

- HTTP load is not the same as 5,000 realtime sockets; the connection ceiling is
  validated by the platform alert in ADR-001, not by k6.
- The dataset is small, so query plans may differ from production; pair this with
  `pg_stat_statements`.
