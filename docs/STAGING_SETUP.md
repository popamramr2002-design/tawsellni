# Staging environment & load test

**User action.** Staging is a second Supabase project; creating it, linking it
and pushing migrations needs your credentials. Nothing here is run by the agent,
and nothing here touches production.

## 1. Create the project

Supabase dashboard → **New project** → name it `tawsellni-staging`, same region
as production. Keep it on the same Postgres major version, otherwise a restore
from production will not import.

Record the two URLs you will need (Project settings → API):

- `STAGING_URL` — `https://<ref>.supabase.co`
- `STAGING_ANON_KEY`

The **service role key stays out of the app and out of this repo**; only the
Edge Functions and the SQL editor need it.

## 2. Push the migrations

```bash
supabase link --project-ref <staging-ref>
supabase db push
```

Then prove the schema is the one the app expects:

```bash
psql "$STAGING_DB_URL" -f supabase/verify_migrations.sql
```

Every row must be `OK` and `schema_ready = 1`. If a migration fails, fix forward
in a new file — never edit an applied migration, production has the same history.

## 3. Seed test data

```bash
psql "$STAGING_DB_URL" -f supabase/SEED_TEST_USERS.sql
```

The seed creates a rider, a captain, a school and an admin. Read the header of
the file for the demo PIN and the phone numbers: they are **staging-only**.

## 4. Deploy the Edge Functions

```bash
supabase functions deploy --project-ref <staging-ref>
```

Set the same secrets the functions read in production (SMS provider keys, etc.):

```bash
supabase secrets set --project-ref <staging-ref> SMS_API_KEY=…
```

## 5. Point a build at staging

```bash
flutter build apk --release \
  --dart-define=SUPABASE_URL=$STAGING_URL \
  --dart-define=SUPABASE_ANON_KEY=$STAGING_ANON_KEY
```

Never ship a staging build to a tester without saying so: seed data and fake
prices are indistinguishable from real ones in the UI.

## 6. Load test

```bash
k6 run scripts/load-test.js \
  -e BASE_URL=$STAGING_URL \
  -e ANON_KEY=$STAGING_ANON_KEY
```

Start at 100 VUs, then 500, then 5000 — not straight to 5000. Budgets are in
[`PERFORMANCE_BUDGETS.md`](PERFORMANCE_BUDGETS.md):

| metric | budget | where to look when it fails |
|---|---|---|
| p95 latency | < 500 ms | `pg_stat_statements`, missing index |
| error rate | < 1 % | Postgres logs, pool exhaustion |
| 5xx count | 0 | Edge Function logs |

When p95 fails, add the index the query needs rather than raising the budget,
and re-run the same test unchanged so the two runs are comparable.

## 7. Tear down

Drop the staging project when the test is done, or keep it and re-run
`supabase db reset` before the next round. A staging project that drifts from
production is worse than none.
