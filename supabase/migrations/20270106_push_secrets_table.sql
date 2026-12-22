-- Push secrets for the OTP alert, held in the database.
--
-- Why this table exists: Supabase's Management API needs the separate
-- `edge_functions_secrets_write` permission to set function secrets, and the
-- token this project is deployed with does not have it. Rather than block the
-- feature, the four values live here, where only the service role can read them.
--
-- The fallback order in `notify-otp-request` is deliberate: **Deno.env first,
-- this table second**. The day proper function secrets are set, they win with no
-- code change, and this table can be emptied.
--
-- Locked down the same way `otp_requests` is (0055) and for the same reason:
-- RLS is enabled with NO policy at all, so every request that carries a user's
-- JWT — anon or authenticated — reads zero rows. There is no view, no RPC and no
-- function that exposes it; the only reader is the `notify-otp-request` Edge
-- Function using the service role, which bypasses RLS.
--
-- Idempotent: safe to run more than once.

begin;

create table if not exists public.admin_push_secrets (
  key text primary key,
  value text not null,
  note text,
  updated_at timestamptz not null default now(),
  constraint admin_push_secrets_key_check check (key in (
    'VAPID_PUBLIC_KEY', 'VAPID_PRIVATE_KEY', 'VAPID_SUBJECT', 'PUSH_WEBHOOK_SECRET'
  ))
);

comment on table public.admin_push_secrets is
  'SENSITIVE: Web Push credentials (VAPID private key, webhook shared secret). Service role only — no RLS policy, no grants to anon/authenticated. Read by the notify-otp-request Edge Function as a fallback when the same name is not set as a function secret.';

comment on column public.admin_push_secrets.value is
  'The secret itself. Never expose it through an RPC, a view, or any function that takes a caller JWT.';

alter table public.admin_push_secrets enable row level security;

-- No policy is created on purpose: that is what makes the table unreadable to
-- every request carrying anon or authenticated credentials.
revoke all on table public.admin_push_secrets from public, anon, authenticated;
grant select, insert, update, delete on table public.admin_push_secrets to service_role;

drop trigger if exists admin_push_secrets_updated_at on public.admin_push_secrets;
create trigger admin_push_secrets_updated_at
  before update on public.admin_push_secrets
  for each row execute function set_updated_at();

commit;

-- Verify afterwards. Expect relrowsecurity = true and policies = 0:
--   select c.relrowsecurity,
--          (select count(*) from pg_policies p where p.tablename = c.relname) as policies
--     from pg_class c where c.relname = 'admin_push_secrets';
-- Expect zero rows and no error for a signed-in non-service caller:
--   set local role authenticated; select count(*) from public.admin_push_secrets; reset role;
