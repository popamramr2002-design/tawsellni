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
   not use (and would ship a future secret column to the client). The pre-existing
   sites were converted on 2026-11-27 (DEBT-042, below); `lib/` now has none.
3. **`pg_stat_statements` is the source of truth** for slow queries; the budget
   is p95 < 100 ms per statement, checked in `docs/PERFORMANCE_BUDGETS.md`.

## Existing `select()` (implicit `*`) sites — **Closed (DEBT-042, 2026-11-27)**

Measured 2026-11-26: 38 occurrences of `select()` across auth, captain, docs,
grocery, market, news, orders, rides, safety, school, shipping, support and
wallet repositories. They were pre-existing and each was backed by a model that
reads the whole row; rewriting them all was out of scope for Part F, so they
were recorded as DEBT-042.

**Closed 2026-11-27:** all 42 sites (the per-file reconciliation found four the
earlier count missed — two returning writes and two join embeds) now list their
columns through a shared `static const` per table in the owning repository, and
the join embeds keep only their named columns. Verified with:

```
grep -rn "select()" lib/          → 0
grep -rn "select(.*\*" lib/       → 0   (excluding select('value'))
flutter analyze                    → No issues found
flutter test                       → 893 passed
```

Every write-returning path (`insert(...).select(cols).single()`) lists the same
columns as its read path. Postgres views as a DB-level privacy boundary remain a
separate item (DEBT-049); no schema change was made here.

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
