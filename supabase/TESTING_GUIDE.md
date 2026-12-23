# Testing the migrations on a real Postgres

The app's automated suite (`test/migrations_test.dart`, `test/migration_0031_test.dart`,
`test/migration_0032_test.dart`, …) checks the **SQL text**: it proves every
table, column, index, policy and seed is written the way the contract says, and
that the statements are idempotent. It cannot prove Postgres accepts them.

This guide is the missing half: one path from an empty project to a verified
schema, test accounts, realtime and a measured RLS check.

> **Last measured run — 2026-11-26, project `myptlgscewojxsisulwt`.**
> `verify_all.sql` → **95 checks, 90 OK / 3 WARN / 0 MISSING, VERIFICATION RESULT: PASS**.
> `verify_test_users.sql` → **16/16 OK**. See §3 and §6 for the exact rows.

---

## 1. Prerequisites

| | what | how to check |
|---|---|---|
| [ ] | Supabase CLI **or** dashboard access | `supabase --version` (≥ 2.x) / log in to the dashboard |
| [ ] | a client for SQL | `psql "$DATABASE_URL"` (the project's connection string) **or** Dashboard → SQL Editor |
| [ ] | the repo checked out | `supabase/migrations/` holds `0001…0040` |
| [ ] | `supabase/config.toml` unchanged | it pins the local ports and the two `verify_jwt = false` functions |
| [ ] | project ref at hand | `supabase/.temp/linked-project.json` → `.ref` (this repo: `myptlgscewojxsisulwt`) |

No `service_role` key is needed anywhere in this guide: the SQL Editor runs as
`postgres`, and every query below is either read-only or an idempotent insert
you are meant to run.

Docker is only needed for the *local* path (`supabase start`). On the hosted
path nothing runs locally.

---

## 2. Fresh staging setup from zero

Use a **dedicated staging project** — never production: the seed rows and the
test users stay there.

```bash
supabase init                     # writes supabase/config.toml (already committed here)
supabase link --project-ref <REF>
supabase db push                  # applies supabase/migrations/*.sql in filename order
```

`supabase db push` records each file in `supabase_migrations.schema_migrations`,
so a later push will not re-apply them.

### Alternative — one paste, no CLI

When the database password is unknown (link/push impossible), apply the single
generated file instead:

```bash
bash scripts/build_apply_all.sh   # regenerates supabase/APPLY_ALL.sql from the 40 files
```

then paste `supabase/APPLY_ALL.sql` into Dashboard → SQL Editor → Run. It
contains, in order: every migration, the `schema_migrations` rows, and the
verification block. This is how 0001–0040 were applied to `myptlgscewojxsisulwt`
(40 rows in `schema_migrations`).

### Idempotency

Every statement is guarded (`if not exists`, `on conflict do nothing`,
`exception when duplicate_object`, `not exists` before seeding). Running the
whole set a second time must also succeed:

```bash
for f in supabase/migrations/*.sql; do
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$f" >/dev/null || echo "FAILED $f"
done
```

No line may print `FAILED`.

---

## 3. Running the verification

```bash
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/verify_all.sql
# or: Dashboard → SQL Editor → paste supabase/verify_all.sql
```

`verify_all.sql` is **read-only** (SELECTs and catalog reads only) and returns
one row per check with five columns:

```
category | item | expected | actual | status
```

`status` is `OK`, `WARN` or `MISSING`:

- **MISSING** — the documented state is really absent. Fix it and re-run.
- **WARN** — a deliberate deviation explained in the `actual` column (a naming
  convention, a spec number that does not match the designed schema, or a table
  that is intentionally unreachable through RLS).
- the two last rows are the summary (`rows OK / WARN / MISSING` and
  `VERIFICATION RESULT: PASS|FAIL`). **PASS means zero MISSING rows.**

The ten sections, and what the last run reported:

| # | section | expected | measured 2026-11-26 |
|---|---------|----------|---------------------|
| 1 | tables | ≥ 50 public base tables + the full list | **50** |
| 2 | columns | users ≥ 18, students ≥ 21, captain_profiles ≥ 13, shipments ≥ 30, grocery_orders ≥ 16, absence_reports ≥ 10 | 18 / 21 / 13 / **25 (WARN)** / 16 / 10 |
| 3 | indexes | ≥ 71 in schema `public` + last 10 names | **138** (`idx_*` prefix: 16, WARN) |
| 4 | RLS | every table `relrowsecurity = true` with ≥ 1 policy | **50 / 50 tables**, one WARN (`otp_requests`, 0 policies by design) |
| 5 | RPCs | `is_admin`, `is_parent`, `verify_ride_pin`, `eligible_captains_for_ride`, `validate_promo`, `pay_school_invoice` | **6 / 6** |
| 6 | triggers | ≥ 3 `*_updated_at` triggers + `set_updated_at()` | **23** |
| 7 | seed | services 4, payment_methods 15, governorates 9, neighborhoods ≥ 5, grocery_categories 6, grocery_products 20, schools ≥ 2 | 4 / 15 / **9** / **6** / 6 / 20 / 7 |
| 8 | realtime | 8 tables in `supabase_realtime` | **8 / 8** |
| 9 | storage | buckets `service-images`, `vehicle-images`, `school-logos` | **3 / 3** (8 buckets in total) |
| 10 | summary | all OK | **90 OK / 3 WARN / 0 MISSING → PASS** |

### Why the three WARNs are WARNs, not MISSING

- **`shipments` has 25 columns, not 30+.** That is the whole designed table
  (0033); the row above it prints every column name so nothing is hidden.
- **16 indexes match `idx_*`, not 71+.** The project names indexes
  `<table>_<column>_idx` / `<table>_pkey`; the real total (138) is the count
  that matters.
- **`otp_requests` has RLS on and zero policies.** Intentional: only the
  `service_role` (the `request-otp` / `verify-otp` functions) touches it, and no
  policy means no `anon`/`authenticated` access at all.

### If a row is MISSING

1. Read the `item` and `expected` columns — they name the object.
2. Find the migration that should have created it:
   ```bash
   grep -n "<object_name>" supabase/migrations/*.sql
   ```
3. Re-apply **that** file (they are all idempotent), then re-run
   `verify_all.sql`.
4. If the object genuinely was never written, add a **new** migration — never
   edit a file that has already run.

The last run found seven MISSING rows (0 governorates, 0 neighborhoods, five
tables absent from the publication). They were closed by
`supabase/migrations/0040_governorates_and_realtime.sql`, which is exactly the
"add a new migration" path:

```sql
-- 0040 in one line each: seed the lookup tables, publish the streamed tables
insert into public.governorates … where not exists (…);
alter publication supabase_realtime add table public.requests;  -- guarded
```

---

## 4. Seed the test users

```bash
psql "$DATABASE_URL" -f supabase/SEED_TEST_USERS.sql
psql "$DATABASE_URL" -f supabase/verify_test_users.sql
```

`SEED_TEST_USERS.sql` creates three confirmed accounts (one password for all of
them, the one you set at seed time; the admin account is opt-in) plus the rows
each role needs, and prints their UUIDs. It
is idempotent: the id is `md5(email)::uuid`, every insert is guarded, and a
second run leaves the counts unchanged.

| account | phone | role | uuid |
|---------|-------|------|------|
| `rider-test@tawsila.local` | `+201000000010` | `rider` | `95f920d7-e480-0873-46c5-64920fe5a4cb` |
| `captain-test@tawsila.local` | `+201000000011` | `captain` | `827840aa-385d-aed3-0954-7e095687ca8e` |
| `parent-test@tawsila.local` | `+201000000012` | `rider` (guardian of 2 students) | `ca808d49-ada1-7583-af72-5535ea9cc6fa` |
| `admin-test@tawsila.local` | `+201000000013` | `admin` | `0bb28d5f-04e0-f378-f7e2-9ca81483af4e` |

`captain-test` also gets `captain_profiles(active, docs_verified,
is_female_verified = true)`; `parent-test` gets two `public.students` rows under
its own test school. **Save these UUIDs** — every scenario below and the Flutter
smoke test use them.

`verify_test_users.sql` returns 16 rows (`OK` / `MISSING`): both tables per
account, the captain profile, the two students, four `user_safety_settings`
rows, four e-mail identities, `role_selected`, and
`eligible_captains_for_ride()` returning `captain-test`.

A password sign-in proves the accounts are usable:

```bash
curl -s -X POST "$SUPABASE_URL/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d '{"email":"rider-test@tawsila.local","password":"<SEED_PASSWORD>"}' | jq .user.id
# expect: 95f920d7-e480-0873-46c5-64920fe5a4cb
```

---

## 5. Realtime setup

Realtime needs two things: the table in the `supabase_realtime` publication,
and — for filtered UPDATE/DELETE streams — `REPLICA IDENTITY FULL`.

Current state (measured 2026-11-26): **8/8 tables published** —
`requests`, `trips`, `messages`, `notifications`, `emergency_alerts`
(migration `0040`) plus `shipments`, `shipment_checkpoints` (0033) and
`grocery_orders` (0035).

```sql
-- what is published right now
select tablename
  from pg_publication_tables
 where pubname = 'supabase_realtime' and schemaname = 'public'
 order by tablename;

-- add a table (idempotent: this is what 0040 does, guarded)
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public'
       and tablename = 'ride_events'
  ) then
    alter publication supabase_realtime add table public.ride_events;
  end if;
end $$;

-- old row values in UPDATE/DELETE payloads (needed by filtered subscriptions)
alter table public.requests        replica identity full;
alter table public.trips           replica identity full;
alter table public.messages        replica identity full;
```

`REPLICA IDENTITY FULL` makes the WAL write the whole previous row; use it only
on the tables whose subscriptions filter on columns (it costs WAL volume).

Then prove a channel actually delivers, from two clients — the app plus a
`supabase-js` snippet, or two browser tabs: subscribe to
`postgres_changes` on `requests`, insert a row as `rider-test`, and confirm the
second client receives it within a second.

---

## 6. RLS testing — two measured scenarios

Two ways to impersonate a user in SQL. Pick per situation:

**A. SQL Editor / psql** — no tokens involved:

```sql
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"<USER_UUID>","role":"authenticated"}', true);
  -- … queries here: auth.uid() now returns <USER_UUID> and RLS applies …
rollback;
```

**B. PostgREST** — the real client path (this is what the app does):

```bash
TOKEN=$(curl -s -X POST "$SUPABASE_URL/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d '{"email":"rider-test@tawsila.local","password":"<SEED_PASSWORD>"}' \
  | jq -r .access_token)

curl -s "$SUPABASE_URL/rest/v1/users?select=id,role&id=eq.<OTHER_UUID>" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $TOKEN"
```

### Scenario A — `rider-test` tries to read `captain-test`

Policies involved: `users."read own user"` (`id = auth.uid() or is_admin()`),
`captain_profiles."read captain profile"` (own row, admin, or the captain of a
trip the rider owns), `"rider sees offering captain profiles"` (only a captain
that made an offer on this rider's request).

```bash
RIDER=95f920d7-e480-0873-46c5-64920fe5a4cb
CAPTAIN=827840aa-385d-aed3-0954-7e095687ca8e
# as rider-test, with the token from above:
curl -s "$SUPABASE_URL/rest/v1/users?select=id,role&id=eq.$CAPTAIN"            # expect []
curl -s "$SUPABASE_URL/rest/v1/captain_profiles?select=user_id&user_id=eq.$CAPTAIN"  # expect []
curl -s "$SUPABASE_URL/rest/v1/users?select=id&id=eq.$RIDER"                    # expect 1 row (own)
```

Measured 2026-11-26: `0` rows for the captain, `0` rows for the captain
profile, `1` row for the rider's own account — the rider cannot enumerate
captains.

### Scenario B — `captain-test` tries to read `rider-test`'s wallet

Policies involved: `users."read own user"`, `wallets."own wallet"`
(`user_id = auth.uid() or is_admin()`).

```bash
curl -s "$SUPABASE_URL/rest/v1/users?select=id,role&id=eq.$RIDER"    # expect []
curl -s "$SUPABASE_URL/rest/v1/wallets?select=user_id&user_id=eq.$RIDER"  # expect []
# and as admin-test (admin path must still work):
curl -s "$SUPABASE_URL/rest/v1/users?select=id,role" -H "…admin token…"   # expect 5 rows
```

Measured 2026-11-26: `0` rows for the rider's account, `0` rows for his wallet,
and `5` rows (`roles: admin, captain, rider`) for `admin-test` — denial is real,
not "everything returns nothing".

### Scenario C — the matching rule (DEBT-005)

```sql
-- rider-test has female_driver_only = false → every active, docs-verified captain
select * from public.eligible_captains_for_ride(
  '95f920d7-e480-0873-46c5-64920fe5a4cb', gen_random_uuid());

-- flip it on and captain-test must be the only row
update public.user_safety_settings set female_driver_only = true
 where user_id = '95f920d7-e480-0873-46c5-64920fe5a4cb';
```

`verify_test_users.sql` already asserts the first form (row 16).

---

## 7. Write-path checks

Constraints matter as much as policies — a green SELECT proves nothing about a
bad INSERT.

```sql
-- A fourth contact must be rejected by the check constraint (0032)
update user_safety_settings
   set emergency_contacts = '[{"name":"a","phone":"01000000000"},
                              {"name":"b","phone":"01000000001"},
                              {"name":"c","phone":"01000000002"},
                              {"name":"d","phone":"01000000003"}]'::jsonb
 where user_id = '<rider>';   -- expect: violates user_safety_settings_contacts_check

-- A malformed PIN must be rejected (0031 + 0032)
update requests set ride_pin = '12' where id = '<ride>';
-- expect: violates requests_ride_pin_format_check

-- A malformed service code must be rejected
insert into services (code, name_ar, name_en) values ('Bad Code', 'x', 'x');
-- expect: violates services_code_format_check

-- A discount larger than the amount must be rejected
insert into school_invoices (student_id, guardian_id, school_id, amount, discount, total)
values ('<student>', '<guardian>', '<school>', 100, 150, 0);
-- expect: violates school_invoices_discount_check
```

---

## 8. Rollback

Migrations are forward-only; there are no `down` files.

1. **Staging:** `supabase db reset` is the fastest rollback — drop, recreate,
   reapply 0001 → 0040.
2. **Production (only if a migration must be undone):** write a new migration
   that reverses it. Safe patterns:
   - `alter table public.x drop constraint if exists <name>;`
   - `alter table public.x drop column if exists <column>;` **after** exporting
     the affected rows (`\copy (select …) to 'backup.csv' csv header`);
   - `alter table public.service_types alter column service_id drop not null;`
   - `drop policy if exists "<name>" on public.<table>;`
   - `alter publication supabase_realtime drop table public.<table>;` (0040 is
     fully reversible this way; the seeded lookup rows can be deleted by `code`).
3. **Never** drop a table that holds user data without a verified backup. The
   tables added in 0024–0029 hold rows the app writes (safety settings, alerts,
   messages, invoices); export them first.
4. After any rollback, re-run `verify_all.sql` — it turns red for exactly the
   objects you removed.

---

## 9. What is still not covered

- **Realtime delivery:** the 8 tables are published (0040) and `REPLICA IDENTITY
  FULL` is documented, but no channel has been opened from the app yet —
  DEBT-013.
- **Edge Functions:** `request-otp` and `verify-otp` are live;
  `validate-pin`, `trigger-sos` and `share-ride` are still undeployed (DEBT-007).
- **Performance:** the indexes exist, but no `EXPLAIN ANALYZE` has been run on
  data of realistic size (DEBT-014).
- **The app against the project:** the four ride flags are still `false`
  (DEBT-011), so the smoke test of the Flutter screens with the accounts from §4
  is the next step, not something this guide proves.
