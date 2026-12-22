-- ═══════════════════════════════════════════════════════════════════════════
-- 20270108_kitchen_dispatch.sql — a kitchen order enters the captain auction
-- ═══════════════════════════════════════════════════════════════════════════
-- Until now a kitchen order stopped at the kitchen: nothing created a delivery,
-- nothing paid a captain, and the delivery fee on the receipt had nobody to go
-- to. This migration closes that by handing the order to the auction the ride
-- flow already runs, instead of building a second dispatch system.
--
-- Who presses the button: the cook, from her own screen, once she has marked
-- the order ready (20270110 adds the role and the scoping). The operator button
-- stays on the panel as the fallback for a kitchen that is not online, and both
-- paths call the same `dispatch_kitchen_order`; nothing here is thrown away.
--
-- The pickup point is the blocker `kitchen_pickup` already flagged: `requests`
-- requires pickup_lat/pickup_lng, and the table has carried nullable lat/lng
-- since 20270107 with no way to fill them. The panel now accepts a Google Maps
-- link or a "lat,lng" pair and stores the pair.
--
-- Escalation is A + C from the review, and C is a display, never the safety net:
--   A  pg_cron every minute calls `escalate_stale_kitchen_dispatches()`, which
--      queues an alert row; a trigger on that table posts the row to the edge
--      function that pushes to every admin device. `pg_net` is installed on this
--      project (docs/PUSH_NOTIFICATIONS.md — the OTP push path uses it), so the
--      trigger calls the function directly and there is no dashboard webhook to
--      create by hand.
--   C  the orders page shows the age of each dispatch and the last check time.
--      It only fires when someone is already looking, which is why it is not
--      the escalation.
-- The timeout lives in `app_settings` so the operator changes it without a
-- release, and every run of the job writes a heartbeat row so a dead job is
-- visible on the orders page instead of silently doing nothing.
-- ═══════════════════════════════════════════════════════════════════════════
-- Depends on 20270107 (kitchens, kitchen_pickup, kitchen_orders and the
-- `kitchens` row in public.services). It does NOT create `kitchen_members` —
-- that table arrives in 20270110, on the cook branch. Everything in this file
-- is reachable by the operator from the admin panel without it.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── The order learns that it was dispatched ────────────────────────────────

alter table public.kitchen_orders
  add column if not exists request_id uuid references public.requests(id) on delete set null;
alter table public.kitchen_orders
  add column if not exists dispatched_at timestamptz;
alter table public.kitchen_orders
  add column if not exists escalated_at timestamptz;

-- Two new states: `dispatching` (in the auction) and `dispatch_stalled` (the
-- escalation fired; the food is still real, so the order is not cancelled).
alter table public.kitchen_orders drop constraint if exists kitchen_orders_status_check;
alter table public.kitchen_orders add constraint kitchen_orders_status_check
  check (status in (
    'pending', 'accepted', 'preparing', 'dispatching', 'dispatch_stalled',
    'on_the_way', 'delivered', 'cancelled', 'rejected'
  ));

create index if not exists idx_kitchen_orders_dispatching
  on public.kitchen_orders (dispatched_at)
  where status = 'dispatching';

-- ── The service type a kitchen delivery rides under ────────────────────────
-- Zero fares on purpose: the price is the kitchen's delivery fee, copied onto
-- the request, not a distance calculation.

-- `service_id` became NOT NULL in 0032 and has no default, so it is resolved
-- here from the `kitchens` service 20270107 seeded. Same class of failure as the
-- missing `name_en` above, found by checking the live table instead of assuming.
--
-- Resolved inside a block that RAISES when the row is missing. Written as a
-- plain `insert ... select ... from services where code = 'kitchens'` it would
-- insert nothing and say nothing, and the failure would surface days later as
-- `dispatch_kitchen_order` returning missing_service_type with a real order
-- waiting on it. A migration that cannot do its job should stop here.
--
-- `do update ... where service_id is null` because the row can already exist
-- unlinked: an environment that ran an earlier draft has kitchen_delivery with
-- a null service_id, and `do nothing` would leave it that way forever.
do $$
declare
  v_service_id uuid;
begin
  select id into v_service_id from public.services where code = 'kitchens';

  if v_service_id is null then
    raise exception using
      errcode = 'P0001',
      message = '20270108: public.services has no row with code = ''kitchens''. 20270107 seeds it and service_types.service_id has no default, so kitchen_delivery cannot be created. Run 20270107 first.';
  end if;

  insert into public.service_types
    (code, name, icon, base_fare, per_km, per_min, min_fare, scope, sort_order, service_id)
  values
    ('kitchen_delivery', 'توصيل أكل بيتي', 'restaurant', 0, 0, 0, 0, 'parcel', 7, v_service_id)
  on conflict (code) do update
    set service_id = excluded.service_id
    where public.service_types.service_id is null;
end $$;

-- ── The operator's timeout ─────────────────────────────────────────────────

insert into public.app_settings (key, value)
values ('kitchen_dispatch_timeout_minutes', jsonb_build_object('minutes', 5))
on conflict (key) do nothing;

create or replace function public.kitchen_dispatch_timeout_minutes() returns int
language sql stable
as $$
  select greatest(
    1,
    coalesce(
      (select (value->>'minutes')::int from public.app_settings
        where key = 'kitchen_dispatch_timeout_minutes'),
      5
    )
  );
$$;

-- ── Escalation queue + heartbeat ───────────────────────────────────────────

create table if not exists public.kitchen_dispatch_alerts (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.kitchen_orders(id) on delete cascade,
  kitchen_id uuid not null references public.kitchens(id) on delete cascade,
  minutes_waiting int not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists idx_kitchen_dispatch_alerts_created
  on public.kitchen_dispatch_alerts (created_at desc);

-- One row per run of the job: `max(ran_at)` is the heartbeat the panel shows.
create table if not exists public.kitchen_dispatch_checks (
  id uuid primary key default gen_random_uuid(),
  ran_at timestamptz not null default now(),
  stalled_found int not null default 0
);

-- The retention delete below runs once a minute; this keeps it a range scan.
create index if not exists idx_kitchen_dispatch_checks_ran
  on public.kitchen_dispatch_checks (ran_at);

alter table public.kitchen_dispatch_alerts enable row level security;
alter table public.kitchen_dispatch_checks enable row level security;

drop policy if exists "admin reads kitchen dispatch alerts" on public.kitchen_dispatch_alerts;
create policy "admin reads kitchen dispatch alerts" on public.kitchen_dispatch_alerts
  for select using (is_admin());
drop policy if exists "admin reads kitchen dispatch checks" on public.kitchen_dispatch_checks;
create policy "admin reads kitchen dispatch checks" on public.kitchen_dispatch_checks
  for select using (is_admin());

-- ── The button ─────────────────────────────────────────────────────────────

create or replace function public.dispatch_kitchen_order(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.kitchen_orders%rowtype;
  v_pickup public.kitchen_pickup%rowtype;
  v_service_type uuid;
  v_request_id uuid;
begin
  if not is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_order from public.kitchen_orders where id = p_order_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;
  if v_order.request_id is not null then
    return jsonb_build_object('error', 'already_dispatched', 'request_id', v_order.request_id);
  end if;
  if v_order.status not in ('pending', 'accepted', 'preparing') then
    return jsonb_build_object('error', 'not_dispatchable', 'status', v_order.status);
  end if;

  select * into v_pickup from public.kitchen_pickup where kitchen_id = v_order.kitchen_id;
  if not found or v_pickup.lat is null or v_pickup.lng is null then
    -- The one thing that actually blocks dispatch: a kitchen with no point.
    return jsonb_build_object('error', 'missing_pickup_point');
  end if;

  select id into v_service_type from public.service_types where code = 'kitchen_delivery';
  if v_service_type is null then
    return jsonb_build_object('error', 'missing_service_type');
  end if;

  insert into public.requests (
    rider_id, service_type_id, variant,
    pickup_lat, pickup_lng, pickup_address,
    drop_address, notes,
    suggested_price, rider_price, status
  ) values (
    v_order.user_id, v_service_type, 'kitchen',
    v_pickup.lat, v_pickup.lng, v_pickup.street_address,
    coalesce(v_order.address->>'details', ''), v_order.notes,
    v_order.delivery_fee, v_order.delivery_fee, 'searching'
  ) returning id into v_request_id;

  update public.kitchen_orders
    set request_id = v_request_id,
        status = 'dispatching',
        dispatched_at = now(),
        escalated_at = null
    where id = p_order_id;

  return jsonb_build_object(
    'request_id', v_request_id,
    'status', 'dispatching',
    'price', v_order.delivery_fee,
    'timeout_minutes', public.kitchen_dispatch_timeout_minutes()
  );
end $$;

grant execute on function public.dispatch_kitchen_order(uuid) to authenticated;
revoke execute on function public.dispatch_kitchen_order(uuid) from public, anon;

-- ── The clock ──────────────────────────────────────────────────────────────
-- Writes one alert per stalled dispatch, marks the order, and always writes a
-- heartbeat row — even when nothing was found, because "the job ran and found
-- nothing" and "the job never ran" must not look the same on the panel.

create or replace function public.escalate_stale_kitchen_dispatches()
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_timeout int := public.kitchen_dispatch_timeout_minutes();
  v_found int := 0;
  v_row record;
begin
  for v_row in
    select id, kitchen_id, dispatched_at
      from public.kitchen_orders
      where status = 'dispatching'
        and escalated_at is null
        and dispatched_at is not null
        and dispatched_at < now() - make_interval(mins => v_timeout)
  loop
    insert into public.kitchen_dispatch_alerts (order_id, kitchen_id, minutes_waiting)
    values (
      v_row.id,
      v_row.kitchen_id,
      greatest(0, floor(extract(epoch from (now() - v_row.dispatched_at)) / 60)::int)
    );

    update public.kitchen_orders
      set escalated_at = now(), status = 'dispatch_stalled'
      where id = v_row.id;

    v_found := v_found + 1;
  end loop;

  -- The heartbeat is one row a minute, so it is the one table here that grows
  -- without anyone noticing: 1,440 rows a day, half a million a year, for a
  -- panel that only ever reads max(ran_at). Keep a week — far more than enough
  -- to answer "did the job die", and it holds the table under ~10,100 rows.
  delete from public.kitchen_dispatch_checks
   where ran_at < now() - interval '7 days';

  insert into public.kitchen_dispatch_checks (ran_at, stalled_found) values (now(), v_found);
  return v_found;
end $$;

revoke all on function public.escalate_stale_kitchen_dispatches() from public, anon, authenticated;

-- ── Schedule it ────────────────────────────────────────────────────────────
-- Same guarded, idempotent shape as `cleanup-daily` in APPLY_ALL.sql: a project
-- without pg_cron keeps working, it simply has no escalation until the
-- extension is enabled.

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'kitchen-dispatch-escalation',
      '* * * * *',
      'select public.escalate_stale_kitchen_dispatches()'
    );
  end if;
end $$;

comment on function public.escalate_stale_kitchen_dispatches() is
  'Marks kitchen dispatches older than app_settings.kitchen_dispatch_timeout_minutes as stalled, queues one alert each and writes a heartbeat. Scheduled every minute when pg_cron is installed; a trigger on kitchen_dispatch_alerts posts each row to notify-dispatch-stalled through pg_net, which pushes to admin devices.';

-- ── The push, without a dashboard step ─────────────────────────────────────
-- A Supabase database webhook is a trigger calling `net.http_post`, so writing
-- the trigger here does the same job the panel's form would do, and leaves the
-- operator one fewer thing to click. Two things the trigger needs are settings,
-- not code:
--
--   * the function URL, because a project ref does not belong in a migration;
--   * `PUSH_WEBHOOK_SECRET`, which stays in the locked `admin_push_secrets`
--     table and is read here by a definer function. It is never returned to a
--     client and never written in this file.
--
-- The URL row is seeded with the development project's ref and is editable from
-- the panel like every other setting. When `pg_net` is missing the trigger is
-- not created: the alert row is still written and the stall is still visible on
-- the orders page, only the push waits for a webhook someone adds by hand.

insert into public.app_settings (key, value)
values (
  'kitchen_dispatch_hook_url',
  to_jsonb('https://myptlgscewojxsisulwt.supabase.co/functions/v1/notify-dispatch-stalled'::text)
)
on conflict (key) do nothing;

create or replace function public.kitchen_dispatch_alert_push()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_url text;
  v_secret text;
begin
  select value #>> '{}' into v_url
    from public.app_settings
   where key = 'kitchen_dispatch_hook_url';

  -- No URL means no push, not a failed insert: the alert row is the durable
  -- record and the panel reads it either way.
  if v_url is null or btrim(v_url) = '' then
    return new;
  end if;

  select value into v_secret
    from public.admin_push_secrets
   where key = 'PUSH_WEBHOOK_SECRET';

  -- The function fails closed on a missing secret, so calling it without one
  -- would only spend a round trip to be refused.
  if v_secret is null or v_secret = '' then
    return new;
  end if;

  perform net.http_post(
    url := v_url,
    body := jsonb_build_object(
      'type', 'INSERT',
      'table', 'kitchen_dispatch_alerts',
      'schema', 'public',
      'record', to_jsonb(new)
    ),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-webhook-secret', v_secret
    ),
    timeout_milliseconds := 5000
  );

  return new;
end $$;

revoke all on function public.kitchen_dispatch_alert_push() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_net') then
    drop trigger if exists kitchen_dispatch_alerts_push on public.kitchen_dispatch_alerts;
    create trigger kitchen_dispatch_alerts_push
      after insert on public.kitchen_dispatch_alerts
      for each row execute function public.kitchen_dispatch_alert_push();
  end if;
end $$;

-- ── The pickup point, on the same dialog that approves the kitchen ─────────
-- `approve_kitchen_application` grows two coordinates. The panel parses a
-- Google Maps link or a "lat,lng" pair; the database only accepts numbers. A
-- kitchen approved without a point can still be dispatched once the operator
-- adds it from the kitchens table, which writes `kitchen_pickup` directly.

drop function if exists public.approve_kitchen_application(uuid, text, numeric, numeric, text, text);

create or replace function public.approve_kitchen_application(
  p_application_id uuid,
  p_name text default null,
  p_commission_pct numeric default 0,
  p_delivery_fee numeric default 15,
  p_street_address text default null,
  p_description text default null,
  p_lat double precision default null,
  p_lng double precision default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_app public.kitchen_applications%rowtype;
  v_kitchen_id uuid;
begin
  if not is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_app from public.kitchen_applications where id = p_application_id;
  if not found then
    return jsonb_build_object('error', 'application_not_found');
  end if;
  if v_app.status = 'approved' then
    return jsonb_build_object('error', 'already_approved');
  end if;

  insert into public.kitchens (
    application_id, name, cook_name, phone, area, city, description,
    photo_urls, cover_url, commission_pct, delivery_fee
  ) values (
    v_app.id,
    coalesce(nullif(trim(p_name), ''), v_app.full_name),
    v_app.full_name,
    v_app.phone,
    v_app.area,
    v_app.city,
    -- Silent truncation: a storefront blurb is a sentence or two, and an
    -- approver pasting a page should publish 500 characters, not the page.
    left(coalesce(nullif(trim(p_description), ''), v_app.cooks), 500),
    v_app.photo_urls,
    case when array_length(v_app.photo_urls, 1) > 0 then v_app.photo_urls[1] else null end,
    coalesce(p_commission_pct, 0),
    coalesce(p_delivery_fee, 15)
  ) returning id into v_kitchen_id;

  if p_street_address is not null and length(trim(p_street_address)) > 0 then
    insert into public.kitchen_pickup (kitchen_id, street_address, lat, lng)
    values (v_kitchen_id, trim(p_street_address), p_lat, p_lng)
    on conflict (kitchen_id) do update
      set street_address = excluded.street_address,
          lat = coalesce(excluded.lat, public.kitchen_pickup.lat),
          lng = coalesce(excluded.lng, public.kitchen_pickup.lng),
          updated_at = now();
  end if;

  update public.kitchen_applications
    set status = 'approved', reviewed_at = now(), reviewed_by = auth.uid()
    where id = p_application_id;

  return jsonb_build_object(
    'kitchen_id', v_kitchen_id,
    'status', 'approved',
    'has_pickup_point', p_lat is not null and p_lng is not null
  );
end $$;

grant execute on function public.approve_kitchen_application(
  uuid, text, numeric, numeric, text, text, double precision, double precision
) to authenticated;
revoke execute on function public.approve_kitchen_application(
  uuid, text, numeric, numeric, text, text, double precision, double precision
) from public, anon;
