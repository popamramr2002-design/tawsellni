-- Admin push subscriptions — one row per admin device that wants the OTP alert.
--
-- The panel is a PWA the owner keeps installed on his Android phone. This table
-- holds the browser's own PushSubscription (endpoint + the two keys the payload
-- is encrypted to), so the `notify-otp-request` Edge Function can wake that phone
-- when a driver asks for a login code, with the panel closed.
--
-- Read/write rules:
--   * `authenticated` may see and change only its own rows, and only while it is
--     an admin (`is_admin()`, which also enforces the 0047 second-factor window).
--   * `anon` gets nothing: a push endpoint is a bearer capability, so the anon
--     key must never be able to list one.
--   * The sender uses the service role, which bypasses RLS as everywhere else.
--
-- The keys are not secrets of the project — they are the browser's public key
-- and the auth secret that only the push service and that browser share. They
-- are still not readable by anyone but their owner.
--
-- Idempotent: safe to run more than once.

begin;

-- ---------- 1. the table ----------
create table if not exists public.admin_push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  -- The admin who enabled alerts on this device. Cascade: deleting the account
  -- removes its push targets instead of leaving an endpoint that can still be
  -- pushed to.
  user_id uuid not null references public.users (id) on delete cascade,
  -- The push service URL for this browser profile. One device, one endpoint;
  -- re-subscribing the same device updates the same row instead of adding one.
  endpoint text not null,
  -- P-256 public key (65 bytes, base64url) the payload is encrypted to.
  p256dh text not null,
  -- 16-byte auth secret (base64url) mixed into the payload key.
  auth text not null,
  user_agent text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- Last time the panel confirmed this device still wants alerts.
  last_seen_at timestamptz not null default now(),
  -- Last successful send, and what went wrong on the last failure (diagnostics
  -- only: the panel shows nothing of this, the sender writes it).
  last_success_at timestamptz,
  last_error text,
  failure_count int not null default 0,
  constraint admin_push_subscriptions_endpoint_key unique (endpoint),
  constraint admin_push_subscriptions_endpoint_is_https check (endpoint like 'https://%'),
  constraint admin_push_subscriptions_p256dh_len check (char_length(p256dh) between 40 and 200),
  constraint admin_push_subscriptions_auth_len check (char_length(auth) between 16 and 100)
);

comment on table public.admin_push_subscriptions is
  'One Web Push subscription per admin device. Written by the admin panel (own row only), read by the notify-otp-request Edge Function (service role).';

comment on column public.admin_push_subscriptions.endpoint is
  'Push service URL from PushSubscription.endpoint. Treat as a bearer capability: never log it, never expose it to anon.';

comment on column public.admin_push_subscriptions.last_error is
  'HTTP status and message of the last failed send. 404/410 rows are deleted by the sender instead of being kept.';

create index if not exists admin_push_subscriptions_user_idx
  on public.admin_push_subscriptions (user_id, created_at desc);

drop trigger if exists admin_push_subscriptions_updated_at on public.admin_push_subscriptions;
create trigger admin_push_subscriptions_updated_at
  before update on public.admin_push_subscriptions
  for each row execute function set_updated_at();

-- ---------- 2. RLS + grants ----------
alter table public.admin_push_subscriptions enable row level security;

-- Closed by default for everyone but the owner. The `revoke` first, then the
-- grants, so a project where `alter default privileges` handed the table to
-- anon still ends up closed.
revoke all on table public.admin_push_subscriptions from public, anon, authenticated;

grant select, insert, update, delete on table public.admin_push_subscriptions to authenticated;
-- The sender (service role) reads every row and deletes dead endpoints.
grant select, insert, update, delete on table public.admin_push_subscriptions to service_role;

drop policy if exists "admin reads own push subscriptions" on public.admin_push_subscriptions;
create policy "admin reads own push subscriptions" on public.admin_push_subscriptions
  for select to authenticated
  using (user_id = auth.uid() and public.is_admin());

drop policy if exists "admin inserts own push subscription" on public.admin_push_subscriptions;
create policy "admin inserts own push subscription" on public.admin_push_subscriptions
  for insert to authenticated
  with check (user_id = auth.uid() and public.is_admin());

-- The panel re-saves an endpoint it already has (same device, new keys), which
-- PostgREST does as an upsert: an UPDATE of the row it can already see.
drop policy if exists "admin updates own push subscription" on public.admin_push_subscriptions;
create policy "admin updates own push subscription" on public.admin_push_subscriptions
  for update to authenticated
  using (user_id = auth.uid() and public.is_admin())
  with check (user_id = auth.uid() and public.is_admin());

drop policy if exists "admin deletes own push subscription" on public.admin_push_subscriptions;
create policy "admin deletes own push subscription" on public.admin_push_subscriptions
  for delete to authenticated
  using (user_id = auth.uid() and public.is_admin());

commit;

-- ---------- 3. verify ----------
-- Expect: rowsecurity = true, and one policy per command above.
--   select relrowsecurity from pg_class where relname = 'admin_push_subscriptions';
--   select policyname, cmd from pg_policies where tablename = 'admin_push_subscriptions';
-- Expect: anon cannot read it (empty result, no error).
--   set role anon; select count(*) from public.admin_push_subscriptions; reset role;
