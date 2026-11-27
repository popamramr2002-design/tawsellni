-- Phase 12 Part F — F9.2: two-factor authentication for admins.
--
-- Deviation from the F9 sketch, for security: the sketch put
-- `two_factor_secret` on `public.users`. The `users` row is readable by its
-- owner (and by admins), so a TOTP secret there would be readable by the very
-- client that is supposed to prove possession of the second factor — and any
-- `select *` in the app would ship it. The secret therefore lives in its own
-- table with RLS enabled and **no policies**, which makes it unreachable from
-- anon/authenticated keys; only SECURITY DEFINER code and service_role can read
-- it.
--
-- `users.two_factor_enabled` is a plain boolean: the login screen needs to know
-- whether to ask for a code, and a boolean leaks nothing.

alter table public.users
  add column if not exists two_factor_enabled boolean not null default false;

create table if not exists public.user_two_factor (
  user_id uuid primary key references public.users(id) on delete cascade,
  secret text not null,
  -- Hashed recovery codes; the plaintext list is shown once at enrolment.
  recovery_codes text[] not null default '{}'::text[],
  confirmed_at timestamptz,
  last_used_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.user_two_factor enable row level security;
-- Deliberately no policies.
revoke all on public.user_two_factor from anon, authenticated;

drop trigger if exists user_two_factor_updated_at on public.user_two_factor;
create trigger user_two_factor_updated_at
  before update on public.user_two_factor
  for each row execute function public.set_updated_at();

comment on table public.user_two_factor is
  'TOTP secret + hashed recovery codes. No RLS policies: service_role only. See docs/SECURITY.md.';

-- The admin panel is the only place that enrols or verifies a second factor.
-- These helpers run as the caller but gate on is_admin() and never return the
-- secret to the client: verify takes a code and answers yes/no.
create or replace function public.admin_2fa_status()
returns table (enabled boolean, confirmed boolean)
language sql stable security definer set search_path = public as $$
  select
    coalesce(u.two_factor_enabled, false),
    (t.confirmed_at is not null)
  from public.users u
  left join public.user_two_factor t on t.user_id = u.id
  where u.id = auth.uid() and public.is_admin()
$$;

revoke all on function public.admin_2fa_status() from public, anon;
grant execute on function public.admin_2fa_status() to authenticated;
