-- Phase A — Step 3: safety settings and emergency (SOS) alerts.
--
-- One row per user with the eleven safety toggles shown in the Safety panel
-- (Step 4 builds that UI) plus the trusted contacts list. Alerts are written by
-- the rider (or the captain on a route deviation) and reviewed by an admin.

-- ---------- per-user safety preferences ----------
create table if not exists public.user_safety_settings (
  user_id uuid primary key references public.users (id) on delete cascade,
  share_trip_link boolean not null default true,
  share_live_location boolean not null default true,
  notify_trusted_contacts boolean not null default true,
  auto_call_emergency boolean not null default false,
  hide_phone_number boolean not null default false,
  require_ride_pin boolean not null default true,
  record_audio boolean not null default false,
  night_safety_checks boolean not null default true,
  verified_captains_only boolean not null default false,
  share_eta boolean not null default true,
  sos_on_route_deviation boolean not null default true,
  -- [{ "name": "...", "phone": "...", "relation": "..." }]
  emergency_contacts jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

drop trigger if exists user_safety_settings_updated_at on public.user_safety_settings;
create trigger user_safety_settings_updated_at
  before update on public.user_safety_settings
  for each row execute function set_updated_at();

-- ---------- emergency alerts ----------
do $$ begin
  create type emergency_alert_status as enum ('open', 'acknowledged', 'resolved', 'false_alarm');
exception when duplicate_object then null; end $$;

create table if not exists public.emergency_alerts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  request_id uuid references public.requests (id) on delete set null,
  trip_id uuid references public.trips (id) on delete set null,
  kind text not null default 'sos'
    check (kind in ('sos', 'route_deviation', 'night_check', 'panic_shake')),
  status emergency_alert_status not null default 'open',
  lat double precision,
  lng double precision,
  note text,
  contacts_notified boolean not null default false,
  recording_url text,
  acknowledged_by uuid references public.users (id) on delete set null,
  acknowledged_at timestamptz,
  resolved_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists emergency_alerts_status_idx
  on public.emergency_alerts (status, created_at desc);
create index if not exists emergency_alerts_user_idx
  on public.emergency_alerts (user_id, created_at desc);

alter table public.user_safety_settings enable row level security;
alter table public.emergency_alerts enable row level security;

-- ---------- safety settings: owner only ----------
drop policy if exists "owners read their safety settings" on public.user_safety_settings;
create policy "owners read their safety settings" on public.user_safety_settings
  for select to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "owners create their safety settings" on public.user_safety_settings;
create policy "owners create their safety settings" on public.user_safety_settings
  for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "owners update their safety settings" on public.user_safety_settings;
create policy "owners update their safety settings" on public.user_safety_settings
  for update to authenticated
  using (user_id = auth.uid() or is_admin())
  with check (user_id = auth.uid() or is_admin());

-- ---------- alerts: owner raises, admin resolves ----------
drop policy if exists "owners read their alerts" on public.emergency_alerts;
create policy "owners read their alerts" on public.emergency_alerts
  for select to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "users raise their own alerts" on public.emergency_alerts;
create policy "users raise their own alerts" on public.emergency_alerts
  for insert to authenticated
  with check (user_id = auth.uid() and status = 'open');

drop policy if exists "admins handle alerts" on public.emergency_alerts;
create policy "admins handle alerts" on public.emergency_alerts
  for all using (is_admin()) with check (is_admin());
