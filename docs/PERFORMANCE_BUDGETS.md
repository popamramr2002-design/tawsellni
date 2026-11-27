# Performance budgets

Targets are per request unless stated. "Measured" means on project
`myptlgscewojxsisulwt` with the fixture described; "budget" means the line we do
not cross without a decision.

| path | budget | measured | status |
|---|---|---|---|
| App cold start → first frame (demo) | < 2.5 s | not measured on device | ⏳ |
| Any PostgREST read (p95) | < 300 ms | not measured at scale | ⏳ |
| Any SQL statement (p95, `pg_stat_statements`) | < 100 ms | 0.15–0.3 ms on ~1 row fixtures | ✅ at fixture size |
| `nearby_captains` (50 rows, 5 km) | < 50 ms | 0.311 ms execution (spatial index plan) | ✅ at fixture size |
| Ride tracking update → map move (broadcast) | < 1 s | not measured (no staging) | ⏳ |
| Pricing quote (local calculation) | < 5 ms | covered by `pricing_engine_test` | ✅ |
| Second catalogue read (cache hit) | < 5 ms | unit test asserts no loader call, not wall clock | ✅ logic only |
| `verify_migrations.sql` (157 checks) | < 2 s | not timed | ⏳ |
| Edge `health` | < 500 ms | 3 probes, unit test only | ⏳ |

## Rules

- A PR that adds a query without an index must say why in its description.
- `select('*')` is not allowed in new code (ADR-006, DEBT-042 for old sites).
- Re-measure after the staging dataset exists; the numbers above at ~1 row are a
  floor, not proof.
