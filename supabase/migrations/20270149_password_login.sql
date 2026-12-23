-- Password sign-in next to the code, one switch for the code, and a durable
-- lockout for both ways in.
--
-- What this migration adds:
--   1. `users.password_set_at` — has this account chosen a password yet? NULL
--      means "no password": the login screen answers that case instead of
--      failing like a wrong password, and the app offers to set one.
--   2. `app_settings.otp_login_enabled` — the owner's switch for the code path.
--      Public (the login screen reads it before any session exists) and on by
--      default, so nothing changes for anyone until he flips it.
--   3. `login_guard` — a per-subject failure counter with a lockout, shared by
--      both sign-in paths. It lives in the database because the Edge Functions
--      are stateless: a counter in function memory resets on every cold start,
--      which is exactly how eight wrong codes in a row were accepted.
--   4. The two admin-facing helpers the dashboard needs for the switch: how many
--      accounts have no password yet, and the lockouts currently in force.
--
-- Idempotent: safe to run more than once.

-- ---------- 1. has this account a password? ----------
alter table public.users
  add column if not exists password_set_at timestamptz;

comment on column public.users.password_set_at is
  'When the account chose its own password. NULL = never set: the account signs '
  'in with a code only, and the app asks it to choose one. The password itself is '
  'never stored here — it is the Supabase Auth password of the account (bcrypt in '
  'auth.users.encrypted_password).';

-- The admin switch panel counts the accounts still without one; keep it cheap.
create index if not exists users_without_password_idx
  on public.users (created_at desc)
  where password_set_at is null;

-- ---------- 2. the switch for the code path ----------
insert into public.app_settings (key, value, value_type, category, label_ar, description_ar, is_public)
values (
  'otp_login_enabled',
  'true'::jsonb,
  'boolean',
  'security',
  'الدخول بكود تحقق من التطبيق',
  'مفتوح = شاشة الدخول بتعرض «الدخول بكود» والطلبات بتوصل وتتحقق. مقفول = الكود مش معروض ومش مقبول، والدخول بكلمة المرور بس.',
  true
)
on conflict (key) do nothing;

-- ---------- 3. one lockout table for both paths ----------
-- `subject` is 'phone:2010…' or 'ip:1.2.3.4'; `kind` keeps the two paths apart so
-- a burst of wrong passwords cannot lock a code sent to the same number (and the
-- other way round).
create table if not exists public.login_guard (
  kind text not null,
  subject text not null,
  failures int not null default 0,
  window_started_at timestamptz not null default now(),
  locked_until timestamptz,
  updated_at timestamptz not null default now(),
  primary key (kind, subject)
);

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'login_guard_kind_check') then
    alter table public.login_guard
      add constraint login_guard_kind_check check (kind in ('password', 'otp'));
  end if;
end $$;

create index if not exists login_guard_updated_idx on public.login_guard (updated_at);

-- Nobody but the service role touches this table: it is a security counter, and a
-- client that can read or edit it can erase its own lockout. The two Edge
-- Functions reach it through the RPCs below, which are SECURITY DEFINER.
alter table public.login_guard enable row level security;
revoke all on table public.login_guard from public, anon, authenticated;
grant all on table public.login_guard to service_role;

comment on table public.login_guard is
  'Sign-in failure counters and lockouts, per phone number and per IP, for the '
  'password path and the code path. Rows are pruned after a day.';

-- ---------- 4. RPCs: is this subject locked out? ----------
create or replace function public.login_guard_block(p_kind text, p_subject text)
returns table (locked_until timestamptz, retry_after_seconds int)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_locked timestamptz;
begin
  select g.locked_until into v_locked
    from public.login_guard g
   where g.kind = p_kind and g.subject = p_subject;

  if v_locked is null or v_locked <= now() then
    return query select null::timestamptz, 0;
    return;
  end if;

  return query
    select v_locked,
           greatest(1, ceil(extract(epoch from (v_locked - now())))::int);
end $$;

comment on function public.login_guard_block(text, text) is
  'The lockout in force for one subject, or zero. Read before checking a password '
  'or a code so a locked subject is refused without spending a lookup.';

-- ---------- 5. RPC: record one failure, lock when the budget is spent ----------
-- The whole transition is one function so two parallel requests cannot both read
-- "4 failures" and both write "5": the row is locked with SELECT … FOR UPDATE.
create or replace function public.login_guard_fail(
  p_kind text,
  p_subject text,
  p_max_failures int,
  p_lock_seconds int,
  p_window_seconds int
)
returns table (
  failures int,
  locked_until timestamptz,
  retry_after_seconds int,
  attempts_left int
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now timestamptz := now();
  v_row public.login_guard;
  v_failures int;
  v_locked timestamptz;
begin
  -- Prune the day-old rows a little at a time; nobody is waiting on this table.
  if random() < 0.02 then
    delete from public.login_guard where updated_at < v_now - interval '1 day';
  end if;

  insert into public.login_guard (kind, subject, failures, window_started_at, updated_at)
  values (p_kind, p_subject, 0, v_now, v_now)
  on conflict (kind, subject) do nothing;

  select * into v_row
    from public.login_guard
   where kind = p_kind and subject = p_subject
   for update;

  v_locked := v_row.locked_until;

  if v_locked is not null and v_locked <= v_now then
    -- The lockout has run out. The person waited it, so the next failure starts a
    -- fresh budget: keeping the old count would lock them again on their first
    -- try, and one try per fifteen minutes is not a way back into an account.
    v_locked := null;
    v_row.failures := 0;
    v_row.window_started_at := v_now;
  elsif v_locked is null and v_row.window_started_at < v_now - make_interval(secs => p_window_seconds) then
    -- The counting window ran out with no lockout: start over.
    v_row.failures := 0;
    v_row.window_started_at := v_now;
  end if;

  v_failures := v_row.failures + 1;

  if v_locked is null and v_failures >= p_max_failures then
    v_locked := v_now + make_interval(secs => p_lock_seconds);
  end if;

  update public.login_guard
     set failures = v_failures,
         window_started_at = v_row.window_started_at,
         locked_until = v_locked,
         updated_at = v_now
   where kind = p_kind and subject = p_subject;

  return query
    select v_failures,
           v_locked,
           case
             when v_locked is null then 0
             else greatest(1, ceil(extract(epoch from (v_locked - v_now)))::int)
           end,
           greatest(0, p_max_failures - v_failures);
end $$;

comment on function public.login_guard_fail(text, text, int, int, int) is
  'Counts one wrong password or code for a subject and locks it when the budget '
  'is spent. Returns how long to wait and how many tries are left.';

-- ---------- 6. RPC: a correct secret clears the counter ----------
create or replace function public.login_guard_clear(p_kind text, p_subject text)
returns void
language sql
security definer
set search_path = public
as $$
  delete from public.login_guard where kind = p_kind and subject = p_subject;
$$;

comment on function public.login_guard_clear(text, text) is
  'Drops the failure counter after a successful sign-in, so a person who remembers '
  'their password is not left half-locked.';

-- ---------- 7. dashboard: how many accounts still have no password ----------
-- The switch that hides the code path is only safe once everybody can get in
-- without it, so the panel that carries the switch shows this number beside it.
create or replace function public.admin_password_coverage()
returns table (total bigint, without_password bigint)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    -- An empty answer rather than an error: a non-admin sees nothing, not a
    -- message that tells them what this function counts.
    return;
  end if;

  return query
    select count(*)::bigint,
           count(*) filter (where u.password_set_at is null)::bigint
      from public.users u;
end $$;

comment on function public.admin_password_coverage() is
  'Accounts in total, and how many have never chosen a password. Admin only: the '
  'OTP switch page uses it to warn before hiding the code path.';

-- ---------- 8. dashboard: who is locked out right now ----------
create or replace function public.admin_login_lockouts()
returns table (kind text, subject text, failures int, locked_until timestamptz, minutes_left int)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return;
  end if;

  return query
    select g.kind,
           g.subject,
           g.failures,
           g.locked_until,
           greatest(0, ceil(extract(epoch from (g.locked_until - now())) / 60)::int)
      from public.login_guard g
     where g.locked_until is not null
       and g.locked_until > now()
     order by g.locked_until desc
     limit 50;
end $$;

comment on function public.admin_login_lockouts() is
  'Lockouts in force, newest first, with the minutes left. Admin only.';

-- ---------- 9. grants ----------
-- The guard RPCs are called by the Edge Functions with the service role key.
-- Nobody signed in needs them, and anon must never reach them.
revoke all on function public.login_guard_block(text, text) from public, anon, authenticated;
revoke all on function public.login_guard_fail(text, text, int, int, int) from public, anon, authenticated;
revoke all on function public.login_guard_clear(text, text) from public, anon, authenticated;
grant execute on function public.login_guard_block(text, text) to service_role;
grant execute on function public.login_guard_fail(text, text, int, int, int) to service_role;
grant execute on function public.login_guard_clear(text, text) to service_role;

revoke all on function public.admin_password_coverage() from public, anon;
revoke all on function public.admin_login_lockouts() from public, anon;
grant execute on function public.admin_password_coverage() to authenticated;
grant execute on function public.admin_login_lockouts() to authenticated;

-- ---------- 10. the manual code is six digits now ----------
comment on column public.otp_requests.manual_code is
  'Plain 6-digit code, set only on manual rows so the owner can read it in the '
  'dashboard. otp_requests stays revoked from anon/authenticated (0055) and RLS '
  'stays on with no policy, so this column is reachable only through the service '
  'role and the admin RPCs in 20270104. The row dies with the 10-minute expiry and '
  '0045 prunes the table after 7 days.';
