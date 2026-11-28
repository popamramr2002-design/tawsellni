# Load testing (k6) — staging only

`scripts/load-test.js` ramps to **5,000 virtual users** (the Part G target) and
sustains them for ten minutes, then ramps to zero. It has **never been run**
(DEBT-035: there is no staging project yet). Everything below is the procedure,
not a measurement.

## Do not run against production

The script writes requests and updates captain locations. Run it only against a
staging project seeded with test users, and stop if the Realtime connection
alert fires (ADR-001).

## Run

```bash
# k6 is not a dependency of this repository
k6 run \
  -e BASE_URL="https://<staging-ref>.supabase.co" \
  -e ANON_KEY="<staging anon key>" \
  -e ACCESS_TOKEN="<test rider access token>" \
  -e CAPTAIN_TOKEN="<test captain access token>" \
  -e CAPTAIN_ID="<that captain's user id>" \
  scripts/load-test.js
```

Without `CAPTAIN_TOKEN` the `captain` scenario is not created at all: the run
degrades to read-only traffic (100 → 1,000 → 5,000 VUs of browsing).

## What it exercises

| scenario | exec | VUs | request (tag) | budget |
|---|---|---|---|---|
| browse | `browse` | up to 5,000 | `GET /rest/v1/governorates` (`governorates`) | — |
| browse | `browse` | up to 5,000 | `GET /rest/v1/requests?status=eq.searching` (`open_requests`) | p95 < 500 ms |
| browse | `browse` | up to 5,000 | `GET /functions/v1/health` (`health`, every 10th iteration) | 200 or 503 |
| captain | `captain` | up to 500 | `PATCH /rest/v1/captain_profiles` (`location_update`) | p95 < 200 ms |
| captain | `captain` | up to 500 | `GET /rest/v1/offers?status=eq.pending` (`offers_poll`) | p95 < 300 ms |

Global: **`http_req_failed` rate < 1 %**.

The captain scenario models the real 3-second ping. `current_location` is a
generated column, so the write is `current_lat` / `current_lng` — writing the
generated column is a 400 and is not what the app does either.

It deliberately does **not** create rides, accept trips or trigger SOS: a
synthetic ride would need a matched rider and captain, and half-created rows
poison the dataset the next run reads. Those paths are covered by the E2E
scenarios (`supabase/E2E_SCENARIOS.md`, `test/integration/`).

## Reading the result

```
✓ http_req_duration{name:location_update}  p(95)=142ms
✓ http_req_failed                          rate=0.31%
✗ http_req_duration{name:open_requests}    p(95)=912ms
```

- **p95, not average.** One slow request in twenty is what users notice; a mean
  hides it.
- **`http_req_failed` counts 4xx and 5xx.** A 401 from an expired token looks
  exactly like an outage here, so check the error breakdown before believing it.
- **Watch VU count, not elapsed time.** If the ramp could not hold 5,000 VUs, the
  generator ran out of sockets and the latency numbers are meaningless — the load
  generator, not the backend, is the bottleneck.

## When a threshold fails

1. Stop the run. Do not "let it finish to see" — the point of a threshold is to
   fail fast.
2. Record the row below: date, staging ref, max VUs actually reached, failing
   metric, and the value.
3. Check whether the failing endpoint's plan changed: `EXPLAIN (ANALYZE,
   BUFFERS)` the same query with `pg_stat_statements` on staging. A missing index
   is the usual answer for `open_requests`.
4. If the failure is `location_update`, look at write amplification first: the
   UPDATE touches the `captain_profiles` row every 3 s per captain, so 500
   captains is ~167 writes/s plus the generated-column recompute and any trigger.
5. Open a DEBT entry with the number attached. A load test that fails silently is
   worse than no load test.

## Result recording

Append a row to this file after each run:

| date | staging ref | max VUs | p95 (open_requests) | p95 (location_update) | error rate | notes |
|---|---|---|---|---|---|---|
| — | — | — | — | — | — | not run yet (DEBT-035: no staging) |

## Known limits of this test

- HTTP load is not the same as 5,000 realtime sockets; the connection ceiling is
  validated by the platform alert in ADR-001, not by k6. The `offers` poll here is
  read traffic, not a websocket subscription.
- The dataset is small, so query plans may differ from production; pair this with
  `pg_stat_statements`.
- One machine usually cannot generate 5,000 VUs with realistic think time; plan
  for `k6 cloud` or several generators, and say which one produced the numbers.
