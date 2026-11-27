-- Phase 12 Part F — F8 idempotency + F9 audit logs + F10 retention, in one
-- migration because they share one concern: state that must survive a retry and
-- disappear on schedule.
--
-- Measured before writing this file (project myptlgscewojxsisulwt, 2026-11-26):
--   trip_locations columns = trip_id, lat, lng, heading, updated_at
--   -> there is **no created_at**, so the retention delete the plan sketched
--      would have failed. The delete below uses updated_at (the row is one row
--      per trip_id, updated in place).
--   pg_cron available = true (not necessarily installed: the schedule block
--   checks pg_extension and skips cleanly when it is absent).

-- ---------- 1. idempotency ----------
create table if not exists public.idempotency_keys (
  key text primary key,
  user_id uuid not null references public.users(id) on delete cascade,
  operation text not null,
  response jsonb,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '24 hours'
);
create index if not exists idx_idempotency_expires
  on public.idempotency_keys (expires_at);

alter table public.idempotency_keys enable row level security;
-- No policies on purpose: rows are written only by SECURITY DEFINER helpers and
-- read by service_role. A client that could insert here could poison another
-- user's cached response.
revoke all on public.idempotency_keys from anon, authenticated;

-- Ride creation is a plain INSERT from the app, not an RPC, so request
-- idempotency is enforced by a column + unique index instead of a wrapper.
alter table public.requests
  add column if not exists idempotency_key text;
create unique index if not exists requests_rider_idempotency_key
  on public.requests (rider_id, idempotency_key)
  where idempotency_key is not null;

comment on column public.requests.idempotency_key is
  'Client-generated key for a booking attempt. Unique per rider so a double tap or a retried POST cannot create two rides.';

-- Generic claim/store pair for Edge Functions and future RPCs. `claimed` is
-- false when a live row already exists, in which case `cached_response` is the
-- reply to return instead of doing the work twice.
create or replace function public.idempotency_claim(
  p_key text,
  p_operation text
) returns table (claimed boolean, cached_response jsonb)
language plpgsql security definer set search_path = public as $$
declare
  v_row public.idempotency_keys;
  v_inserted int;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;

  insert into public.idempotency_keys (key, user_id, operation)
  values (p_key, auth.uid(), p_operation)
  on conflict (key) do nothing;
  get diagnostics v_inserted = row_count;

  -- First caller wins and does the work.
  if v_inserted = 1 then
    return query select true, null::jsonb;
    return;
  end if;

  select * into v_row from public.idempotency_keys where key = p_key for update;

  if v_row.user_id <> auth.uid() then
    raise exception 'idempotency_key_taken';
  end if;

  if v_row.expires_at < now() then
    update public.idempotency_keys
       set created_at = now(),
           expires_at = now() + interval '24 hours',
           response = null,
           operation = p_operation
     where key = p_key;
    return query select true, null::jsonb;
    return;
  end if;

  -- Third state: claimed=false with cached_response=null means "another caller
  -- is still running". The caller must retry, not repeat the side effect.
  return query select false, v_row.response;
end $$;

create or replace function public.idempotency_store(
  p_key text,
  p_response jsonb
) returns void
language sql security definer set search_path = public as $$
  update public.idempotency_keys
     set response = p_response
   where key = p_key and user_id = auth.uid();
$$;

revoke all on function public.idempotency_claim(text, text) from public, anon;
revoke all on function public.idempotency_store(text, jsonb) from public, anon;
grant execute on function public.idempotency_claim(text, text) to authenticated;
grant execute on function public.idempotency_store(text, jsonb) to authenticated;

-- ---------- 2. audit logs ----------
create table if not exists public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  -- Nullable on purpose: service_role work and SQL-console fixes have no
  -- auth.uid(), and a NOT NULL column would make the audited write itself fail.
  user_id uuid references public.users(id) on delete set null,
  action text not null,
  entity_type text not null,
  entity_id uuid,
  old_data jsonb,
  new_data jsonb,
  ip_address inet,
  user_agent text,
  created_at timestamptz not null default now()
);
create index if not exists idx_audit_logs_user
  on public.audit_logs (user_id, created_at desc);
create index if not exists idx_audit_logs_entity
  on public.audit_logs (entity_type, entity_id);

alter table public.audit_logs enable row level security;

drop policy if exists audit_admin_all on public.audit_logs;
create policy audit_admin_all on public.audit_logs
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists audit_user_own on public.audit_logs;
create policy audit_user_own on public.audit_logs
  for select to authenticated
  using (user_id = auth.uid());

-- SECURITY DEFINER is required, not optional: a trigger function runs as the
-- invoking user, and no client has (or should have) INSERT on audit_logs. With
-- SECURITY INVOKER the audited write would fail with a policy violation.
create or replace function public.log_audit()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.audit_logs (user_id, action, entity_type, entity_id, old_data, new_data)
  values (
    auth.uid(),
    tg_op,
    tg_table_name,
    case when tg_op = 'DELETE' then old.id else new.id end,
    case when tg_op = 'INSERT' then null else to_jsonb(old) end,
    case when tg_op = 'DELETE' then null else to_jsonb(new) end
  );
  return case when tg_op = 'DELETE' then old else new end;
end $$;

drop trigger if exists trg_audit_services on public.services;
create trigger trg_audit_services
  after insert or update or delete on public.services
  for each row execute function public.log_audit();

drop trigger if exists trg_audit_promo on public.promo_codes;
create trigger trg_audit_promo
  after insert or update or delete on public.promo_codes
  for each row execute function public.log_audit();

-- ---------- 3. retention ----------
create or replace function public.cleanup_old_data()
returns table (
  trip_locations_deleted bigint,
  notifications_deleted bigint,
  otp_requests_deleted bigint,
  idempotency_deleted bigint,
  audit_logs_deleted bigint
)
language plpgsql security definer set search_path = public as $$
declare
  v_locations bigint;
  v_notifications bigint;
  v_otp bigint;
  v_idempotency bigint;
  v_audit bigint;
begin
  delete from public.trip_locations where updated_at < now() - interval '90 days';
  get diagnostics v_locations = row_count;

  delete from public.notifications where created_at < now() - interval '30 days';
  get diagnostics v_notifications = row_count;

  delete from public.otp_requests where created_at < now() - interval '7 days';
  get diagnostics v_otp = row_count;

  delete from public.idempotency_keys where expires_at < now() - interval '24 hours';
  get diagnostics v_idempotency = row_count;

  -- Audit rows outlive every other table here: two years, then remove.
  delete from public.audit_logs where created_at < now() - interval '2 years';
  get diagnostics v_audit = row_count;

  return query select v_locations, v_notifications, v_otp, v_idempotency, v_audit;
end $$;

revoke all on function public.cleanup_old_data() from public, anon, authenticated;

-- pg_cron is available but may not be installed. `cron.schedule` with the same
-- name is idempotent in pg_cron 1.4+, so a re-run does not add a second job.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'cleanup-daily',
      '0 3 * * *',
      'select public.cleanup_old_data()'
    );
  end if;
end $$;

comment on function public.cleanup_old_data() is
  'Deletes expired operational data (trip locations 90d, notifications 30d, OTP 7d, idempotency keys, audit logs 2y). Scheduled daily at 03:00 when pg_cron is installed.';

-- ---------- 4. fraud alerts (F13) ----------
-- The fraud-check Edge Function runs with service_role and writes here; the
-- admin dashboard reads it. Riders and captains have no path to this table.
create table if not exists public.fraud_alerts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete set null,
  rule text not null,
  severity text not null default 'info' check (severity in ('info', 'warning', 'critical')),
  details jsonb not null default '{}'::jsonb,
  status text not null default 'open' check (status in ('open', 'reviewed', 'dismissed')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.users(id) on delete set null
);
create index if not exists idx_fraud_alerts_status
  on public.fraud_alerts (status, created_at desc);
create index if not exists idx_fraud_alerts_user
  on public.fraud_alerts (user_id, created_at desc);
-- One open alert per (user, rule): a repeated check must not flood the queue.
create unique index if not exists fraud_alerts_open_key
  on public.fraud_alerts (user_id, rule)
  where status = 'open';

alter table public.fraud_alerts enable row level security;

drop policy if exists fraud_admin_all on public.fraud_alerts;
create policy fraud_admin_all on public.fraud_alerts
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

revoke all on public.fraud_alerts from anon;
