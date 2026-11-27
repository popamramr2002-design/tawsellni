# Troubleshooting — migrations, RLS and Edge Functions

Eleven failures this project can hit, with the symptom, the cause and the fix.
Every SQL block is read-only unless it says otherwise. Run them on staging.

---

## 1. A migration fails on existing data (old `ride_pin` values)

**Symptom:** `ERROR: check constraint "requests_ride_pin_format_check" of
relation "requests" is violated by some row` while applying 0032.

**Cause:** the constraint is added to a table that already holds rows, and the
app used to allow shorter/longer PINs. A new constraint validates **all** rows.

**Diagnose:**

```sql
select id, ride_pin, created_at
  from requests
 where ride_pin is not null
   and ride_pin !~ '^[0-9]{4}$';
```

**Fix:** repair the rows first (a 4-digit value is safe because the PIN is
re-issued per ride and only the rider sees it), then re-run the migration:

```sql
update requests set ride_pin = lpad((floor(random() * 10000))::int::text, 4, '0')
 where ride_pin is not null and ride_pin !~ '^[0-9]{4}$';
```

Same pattern for the other 0032 constraints: inspect first
(`select * from user_safety_settings where jsonb_array_length(emergency_contacts) > 3`,
`select * from school_invoices where discount > amount or total > amount`),
repair, then re-apply. Never delete the constraint to "get past" it.

---

## 2. `constraint … already exists` / a duplicate-object error escapes the guard

**Symptom:** `ERROR: constraint "users_gender_check" for relation "users"
already exists`, or a `do $$ … exception when duplicate_object` block fails on a
*differently named* legacy object.

**Cause:** the migration is being re-run (fine — the guards catch it) but an
older manual fix created the same rule under another name, or the column was
added by hand.

**Diagnose:**

```sql
select conname, pg_get_constraintdef(oid)
  from pg_constraint
 where conrelid = 'public.users'::regclass;
```

**Fix:** if the rule is already enforced under another name, keep it and make the
migration's guard tolerant — a `create … if not exists`-style block is not
available for constraints, so wrap it:

```sql
do $$ begin
  if not exists (
    select 1 from pg_constraint
     where conrelid = 'public.users'::regclass and conname = 'users_gender_check'
  ) then
    alter table public.users
      add constraint users_gender_check
      check (gender is null or gender in ('male','female'));
  end if;
end $$;
```

Do this in a **new** migration (0033), never by editing 0032 after it ran.

---

## 3. An RLS policy references a table or function that does not exist yet

**Symptom:** `ERROR: relation "public.messages" does not exist` or
`function is_parent() does not exist` while a policy is created.

**Cause:** files applied out of order (a policy file before the table file), or a
single file applied by hand while skipping earlier ones.

**Diagnose:**

```sql
select tablename, policyname, qual
  from pg_policies
 where schemaname = 'public'
 order by tablename;
```

**Fix:** apply the whole chain in filename order (`supabase db reset` locally,
`supabase db push` hosted). If one table is genuinely missing, find its file:

```bash
grep -rn "create table if not exists messages" supabase/migrations
```

then apply that file (and everything before it) rather than patching the policy.

---

## 4. `service_types.service_id` cannot become `NOT NULL`

**Symptom:** the 0032 block is skipped silently (by design) and later queries
return rows with `service_id = null`.

**Cause:** the 0031 backfill matched no `services` row because the `scope` /
`code` values in your database differ from the seed.

**Diagnose:**

```sql
select id, scope, service_id from service_types where service_id is null;
select id, code, active from services order by sort_order;
```

**Fix:** map the leftovers explicitly, then re-run the 0032 block (or a 0033):

```sql
update service_types st
   set service_id = s.id
  from services s
 where st.service_id is null
   and s.code = st.scope;          -- adjust the mapping to your data

-- only when the count is zero:
alter table service_types alter column service_id set not null;
```

The migration deliberately leaves the column nullable instead of failing: a
half-linked catalogue is better than a blocked deploy.

---

## 5. `eligible_captains_for_ride` returns no rows

**Symptom:** the RPC runs but returns 0 rows even though captains exist.

**Cause (in order of likelihood):**

1. no captain has `docs_verified = true and active = true`;
2. the rider's `female_driver_only` is `true` and no captain has
   `is_female_verified = true`;
3. the `captain_profiles` row exists but the captain never uploaded documents;
4. **the columns the index uses are named differently in your database**
   (`docs_verified` vs `documents_verified`) — check first, this is the one that
   breaks silently.

**Diagnose:**

```sql
select user_id, docs_verified, active, is_female_verified from captain_profiles;

select female_driver_only from user_safety_settings where user_id = '<rider>';

-- what the function sees, without calling it:
select cp.user_id
  from captain_profiles cp
 where cp.docs_verified and cp.active
   and (not (select coalesce(female_driver_only,false)
               from user_safety_settings where user_id = '<rider>')
        or cp.is_female_verified);
```

**Fix:** verify the documents (`refresh_docs_verified('<captain>')` from 0003),
or turn the preference off to confirm the non-female branch. If the rider has no
`user_safety_settings` row at all, `select into` leaves `v_female_only` null and
`coalesce(..., false)` handles it — that is intended, not a bug.

---

## 6. Edge Function returns 401 / 403

**Symptom:** `{"code":"UNAUTHORIZED_INVALID_JWT_FORMAT"}` or a plain `401` from
`supabase.functions.invoke(...)`.

**Cause:** one of —

- the call is made before the session exists (`request-otp`, `verify-otp` must
  have `verify_jwt = false` in `config.toml`, and the deployed function must
  match it);
- the `Authorization: Bearer <access_token>` header is missing (invoking with
  only the anon key);
- the token is expired (default `jwt_expiry = 3600`);
- the function checks a role the caller does not have (403 from the function's
  own guard, not from the gateway).

**Diagnose:**

```bash
supabase functions logs validate-pin --tail 50
```

and in the app print `supabase.auth.currentSession?.expiresAt`.

**Fix:** re-deploy with the right JWT policy and refresh the session before the
call:

```bash
supabase functions deploy validate-pin            # verify_jwt on (default)
supabase functions deploy request-otp --no-verify-jwt
```

Never disable JWT verification on `validate-pin`, `trigger-sos` or `share-ride`:
they act on a specific ride and rely on `auth.uid()`.

---

## 7. Storage upload: `permission denied` / `new row violates row-level security`

**Symptom:** uploading a captain document or an avatar fails with
`StorageApiError: new row violates row-level security policy`.

**Cause:** the bucket exists but `storage.objects` has no policy for that path,
or the path does not start with the user id the policy expects. The buckets are
`documents` (private, 5 MiB — captain documents), `avatars` and `market` (public,
2 MiB) and `service-art` (public, 2 MiB); see 0005 and 0013.

**Diagnose:**

```sql
select id, name, public, file_size_limit from storage.buckets;
select policyname, cmd, qual from pg_policies
 where schemaname = 'storage' and tablename = 'objects';
```

**Fix:** upload to the path the policy checks, and add the missing policy in a
new migration:

```sql
create policy "captains upload their documents"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'documents'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
```

Check the bucket's `file_size_limit` too — `config.toml` sets 5 MiB locally, so a
larger file fails with a size error that looks like a permission problem.

---

## 8. Auth OTP never arrives

**Symptom:** `request-otp` returns 200 but no WhatsApp/SMS message is delivered.

**Cause:** in this build the provider is a **placeholder** (DEBT-007):
`request-otp` writes `otp_requests` and returns `sms_queued: false`. Without a
provider key nothing leaves the server. In demo mode the code is shown in the
app instead.

**Diagnose:**

```sql
select phone, channel, created_at, consumed_at from otp_requests
 order by created_at desc limit 10;
```

**Fix:** set the provider secret and re-deploy, or read the code from the table
in staging (never in production):

```bash
supabase secrets set SMS_PROVIDER_KEY=…
supabase functions deploy request-otp --no-verify-jwt
```

Also check `supabase functions logs request-otp` for a 429 from the provider —
rate limiting looks exactly like "no message".

---

## 9. Realtime sends nothing (`.stream()` stays silent)

**Symptom:** the chat or the ride status never updates; polling fallback works.

**Cause:** the table is not in the `supabase_realtime` publication, it has no
replica identity for updates, or RLS hides the row from the subscriber.

> Known state of this repo: **no migration adds any table to
> `supabase_realtime` yet**. Until a 0033 does, `messages` / `requests` streams
> stay silent and only the polling fallback works. Check the publication before
> blaming the client.

**Diagnose:**

```sql
select tablename from pg_publication_tables
 where pubname = 'supabase_realtime' and schemaname = 'public';
```

```sql
alter table public.messages replica identity full;   -- check current value:
select relreplident from pg_class where relname = 'messages';
```

**Fix:** add the table in a new migration and keep the client fallback (the app
polls every 10s when no event arrives):

```sql
alter publication supabase_realtime add table public.messages;
```

Remember that Realtime respects RLS: a subscriber who cannot `select` the row
gets no event. Test with the two accounts from the checklist.

---

## 10. `supabase db push` refuses to run (migration history drift)

**Symptom:** `ERROR: remote migration versions not found in local migrations
directory`, or `db push` wants to re-apply files that already ran.

**Cause:** a migration was edited/renamed after it was applied, or the database
was built by hand (`psql`) so `supabase_migrations.schema_migrations` is empty.

**Diagnose:**

```bash
supabase migration list
```

```sql
select version, name from supabase_migrations.schema_migrations order by version;
```

**Fix:** never rename an applied file. For a hand-built staging database, either
reset it (`supabase db reset`) or mark the versions as applied:

```bash
supabase migration repair --status applied 0023 0024 0025 0026 0027 0028 0029 0030 0031 0032
```

`repair` only touches the history table — it does not run SQL, so run
`verify_migrations.sql` afterwards to prove the objects really exist.

---

## 11. Connection string fails: refused, auth, SSL or a mid-file abort

**Symptom:** `failed to connect to postgres: … dial error (connect ECONNREFUSED
…)`, `password authentication failed for user "postgres"`, `no pg_hba.conf
entry for host …`, or a migration dies with `prepared statement "" already
exists` / `cannot run inside a transaction block`.

**Cause:** the wrong connection string for DDL. Supabase publishes three, and
only two can run migrations:

| host | port | usable for migrations |
|---|---|---|
| `db.<ref>.supabase.co` | 5432 | direct, **IPv6 only** |
| `aws-0-<region>.pooler.supabase.com` | 5432 | session pooler, IPv4 — use this |
| same pooler host | 6543 | transaction pooler — app traffic only, no DDL |

**Fix:** copy the *Session pooler* string, keep `?sslmode=require`, and URL-encode
the password (`@` → `%40`, `#` → `%23`, `:` → `%3A`). Put it in the project
secret `SUPABASE_DB_URL` (never in a chat or a tracked file) and run:

```bash
bash scripts/supabase_link.sh --check   # prints the URL without the password
bash scripts/supabase_link.sh           # dry-run → db push → verify
```

Still refused? The project may restrict source IPs — check Dashboard → Settings →
Database → **Network restrictions** — or the password is not the current one:
reset it there (that invalidates every other client using the old password; the
anon key is unaffected).

---

## When in doubt

1. `supabase functions logs <fn> --tail 50`
2. `psql "$DATABASE_URL" -f supabase/verify_migrations.sql` — red rows name the
   missing object.
3. `flutter test` — it catches contract drift between Dart and SQL.
4. Add a **new** migration; never edit one that has run on any shared database.
