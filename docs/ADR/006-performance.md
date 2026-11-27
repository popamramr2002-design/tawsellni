# ADR-006 — Connection pooling and query shape

- **Status:** Accepted (2026-11-26)
- **Context:** 5,000 captains + riders on one project; every screen talks to
  PostgREST.

## Decisions

1. **Transaction-mode pooling (port 6543)** for the app and Edge Functions on
   staging/production. Session mode (5432) only for migrations and `psql`.
   Transaction mode forbids session state (`SET`, advisory locks held across
   statements, prepared statements in some clients) — the repositories neither
   need nor use it.
2. **No `select('*')` in new code.** A `*` read transfers columns the model does
   not use (and would ship a future secret column to the client). This part adds
   no `*`; the existing ones are tracked below.
3. **`pg_stat_statements` is the source of truth** for slow queries; the budget
   is p95 < 100 ms per statement, checked in `docs/PERFORMANCE_BUDGETS.md`.

## Existing `select()` (implicit `*`) sites

Measured with `grep -rn "select()" lib/` (2026-11-26): 38 occurrences across
auth, captain, docs, grocery, market, news, orders, rides, safety, school,
shipping, support and wallet repositories. They are pre-existing and each is
backed by a model that reads the whole row; rewriting them all was out of scope
for Part F and is recorded as DEBT-042 rather than half-done here. Two were
touched in this part and left as-is on purpose:

- `SupabaseRideRepository.requestRide` — `.select().single()` returns the created
  row; the model reads all of it.
- `SupabaseGroceryRepository._productSelect` — `*, grocery_categories(name_ar)`
  is a join, not a bare `*`; the product model uses the whole row.

## Pooling checklist (user action, staging)

- [ ] Confirm the app's `SUPABASE_URL` uses the pooler host for the API?
      (PostgREST is HTTP and does not use the Postgres port; the pooler matters
      for direct SQL clients and Edge Functions that open `pg` connections.)
- [ ] If a direct Postgres client is added, use port 6543 and no session state.
- [ ] Enable `pg_stat_statements` and review the top 20 by total time weekly.

## Consequences

- HTTP/PostgREST traffic is unaffected by the pooler; the connection ceiling in
  ADR-001 is what protects Realtime and direct connections.
- Explicit column lists make a schema change visible at compile time instead of
  silently shipping a new column.
