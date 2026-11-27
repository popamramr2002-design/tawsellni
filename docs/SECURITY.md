# Security hardening — Phase 12 Part F

Scope: audit logs, admin 2FA storage, account deletion, session management,
retention, and the decisions that keep secrets out of client-readable rows.

## 1. Audit log (`public.audit_logs`, 0045)

- Writes happen only through the `log_audit()` trigger on `services` and
  `promo_codes`. The function is `SECURITY DEFINER` because a trigger runs as the
  invoking user and no client has INSERT on `audit_logs`; with invoker rights the
  audited write itself would fail.
- `user_id` is nullable: service-role jobs and SQL-console fixes have no
  `auth.uid()`, and `NOT NULL` would make those writes fail.
- RLS: admins read everything (`audit_admin_all`), a user reads their own rows
  (`audit_user_own`). No UPDATE/DELETE policy: the log is append-only from the
  client's point of view.
- Measured 2026-11-26: an insert + update + two deletes on `promo_codes`
  produced 5 rows, and both DELETE rows carry `old_data` with `new_data = null`.

## 2. Admin 2FA (`public.user_two_factor`, 0046 + 0047)

**Deviation from the brief, for security:** the TOTP secret is **not** a column
on `users`. That row is readable by its owner; putting the secret there would let
the client read the second factor it is supposed to prove, and any `select *`
would ship it. Instead:

- `users.two_factor_enabled boolean` — safe to expose; tells the login screen
  whether to ask for a code.
- `user_two_factor(user_id, secret, recovery_codes[], confirmed_at, last_used_at)`
  — RLS enabled with **no policies**, `REVOKE ALL` from `anon` and
  `authenticated`. Only `service_role` and `SECURITY DEFINER` code can read it.
- `admin_2fa_status()` — `SECURITY DEFINER`, returns `(enabled, confirmed)` for
  `auth.uid()` and only when `is_admin()`; never returns the secret.

Measured: `has_table_privilege('authenticated','user_two_factor','SELECT')` is
false; the rider account calling `admin_2fa_status()` gets 0 rows.

### 2.1 Verification and enforcement (0047)

0046 could store a secret but could not enrol, check or enforce one. 0047 closes
that without adding an Edge Function or a service key:

- **TOTP is computed in Postgres.** `_base32`/`_base32_decode`/`_totp_at`
  implement RFC 4648 + RFC 4226 with pgcrypto's HMAC-SHA1; `_totp_match` accepts
  one 30-second step of drift each way. The secret never leaves the database, so
  a compromised browser cannot mint a code.
- **Recovery codes** — ten per enrolment, stored as SHA-256 of the normalised
  code (uppercase, dashes removed), consumed with `array_remove` so each works
  once. The plaintext list is returned exactly once, by `admin_2fa_confirm`.
- **Lockout and replay** — five wrong codes lock the factor for 15 minutes, and
  `last_step` rejects a code that was already accepted inside the same window.
- **`is_admin()` is the gate.** It now means *role = admin AND (no confirmed
  factor OR a factor verified in the last 12 hours)*. Every admin RLS policy
  (155 `is_admin()` call sites) inherits it, so a stolen password without the
  second factor can read no admin table and write none. An admin who never
  enrolled keeps working exactly as before — enrolment is opt-in, and cannot
  brick the dashboard.
- **`is_admin_role()`** is the role-only helper used by the 2FA RPCs, so an
  admin whose 12-hour window expired can still verify a code, use a recovery
  code, or disable the factor.
- **Panel** — `/security` enrols (secret + `otpauth://` URI, no QR dependency),
  confirms, shows the recovery codes once, verifies and disables. `AdminShell`
  asks for a code before rendering when `admin_2fa_status().verified` is false.

Measured on `myptlgscewojxsisulwt` (2026-11-27, rolled-back transactions):
`verify_0047.sql` **19/19 OK** including two RFC 6238 vectors
(`…GEZDGNBVGY3TQOJQ` @ step 1 → `287082`, @ step 37037036 → `081804`); the flow
measured `false/false/false → 10 codes → true/true/true`, replay rejected, stale
window → `is_admin()` false while `admin_2fa_status()` still answers, recovery
code accepted once (9 left) and rejected on reuse, 5 failures → locked, disable
with a wrong code false and with a valid one true, rider → `not_admin`.

**Still open (DEBT-046):** Supabase Auth issues the session on the password
alone; 2FA gates the data, not the token. A login proxy that withholds the
session needs a deployed Edge Function. Enrolment is also not yet mandatory for
every admin (a policy decision), and the active-sessions list remains
service-role only.

## 3. Account deletion (GDPR) — implemented (0048)

`delete_my_account(p_reason)` takes **no user id**, so a caller can only delete
themselves:

- marks `users.status = 'deleted'`, `deleted_at`, `deletion_reason`, clears
  `push_token`, cancels live rides, deactivates the captain profile, drops the
  2FA factor;
- `delete from auth.sessions` (refresh tokens cascade) and
  `auth.users.banned_until = 'infinity'`, so every device is signed out and the
  password stops working at once;
- a 30-day grace window keeps the identifiers so support can restore with
  `admin_restore_account(uuid)`; an admin cannot self-delete (`P0001`);
- `purge_deleted_accounts(30)` deletes the auth user after the window, cascading
  through `references auth.users`. A row pinned by `trips.captain_id … on delete
  restrict` is **not** deleted: its identifiers are erased, `deleted_at` is
  cleared and it stays as an anonymised tombstone (`deletion_reason =
  'purged_tombstone'`) — the lawful-retention case, written down rather than
  swallowed.

Measured 2026-11-27 (`verify_0048.sql` 13/13 OK, plus a rolled-back run):
`active → deleted`, sessions 0, `banned_until = infinity`, live requests 0, 2FA
rows 0, admin self-delete refused, restore → `active` + unban, second restore →
`account_is_not_deleted`, purge → `{purged: 1, tombstoned: 1}`, the plain account's
auth row gone, the pinned one kept and anonymised, second purge → `{purged: 0,
0}`; a rider calling restore → `not_admin`.

**Still open (DEBT-047):** storage objects (avatars, vehicle photos, documents)
are not deleted, tombstones keep a `deleted-<uuid>` phone, and self-service
restore needs a login path that a banned account does not have.

## 4. Sessions

- **Revoke all sessions**: `POST /auth/v1/logout?scope=global` with the user's
  token (documented for the settings UI; Part G wires the button). This uses the
  platform endpoint — no new code in this repository yet.
- **Active sessions list**: `GET /auth/v1/user` does not list sessions; Supabase
  exposes them through the `auth.sessions` table for service-role/admin only. The
  app therefore shows the current device only, and the "5 logins" view is
  DEFERRED to the admin panel (DEBT-046) rather than faked.

## 5. Retention (`cleanup_old_data()`, 0045)

| data | kept | notes |
|---|---|---|
| `trip_locations` | 90 days | **`updated_at`**, not `created_at` — the table has no `created_at` (one row per trip) |
| `notifications` | 30 days | |
| `otp_requests` | 7 days | contains phone numbers |
| `idempotency_keys` | expiry + 24 h | |
| `audit_logs` | 2 years | then deleted |

The function is executable by `service_role` only (`REVOKE … FROM public, anon,
authenticated`). `pg_cron` is available on the project but not installed; the
migration schedules `cleanup-daily` at 03:00 **only if** the extension exists,
and is a no-op otherwise. Enable pg_cron, then re-run 0045 to install the job.

Measured: an old notification, an old OTP row and an expired idempotency key
were each deleted (1/1/1) with the trip-locations delete running cleanly on an
empty table.

## 6. Secrets and PII

- No `service_role` key in Dart or in the admin client; Edge Functions read it
  from the platform environment.
- `AppLogger` and `SentryConfig.beforeSend` scrub phone numbers, e-mails,
  coordinates and JWTs before anything leaves the device.
- `shipments_v` (0042) remains read-only, `security_invoker`, and unreadable by
  `anon`.
- Rate limits: see `docs/ADR/005-security.md`.
