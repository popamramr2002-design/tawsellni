-- ═══════════════════════════════════════════════════════════════════════════
-- 20270302_an_order_is_not_cancelled_on_timeout.sql — a deadline tells him, it
-- does not close the order
-- ═══════════════════════════════════════════════════════════════════════════
-- His rule, twice today: «الطلب مايتوقفش خالص — المهلة بتنبه الأدمن بس، والطلب
-- بيفضل مفتوح ومتاح لأي كابتن», and then «وأيضًا لا يتم إيقاف الطلب حتى بعد تنبيه
-- الأدمن».
--
-- Two sweeps were doing the opposite, and both are on cron:
--
--   `expire_stale_requests()`  every 5 minutes, cancels a request nobody accepted
--                              after `request_expiry_minutes()` (30) with
--                              cancel_reason = 'no_captain'. It moves no money, so
--                              a deposit already taken for a kitchen order that
--                              reaches this state is stranded with no refund path.
--                              Measured in production before this file: 9 requests
--                              cancelled this way, 2 of them kitchen orders that
--                              had taken a 20 EGP deposit each.
--
--   `escalate_stale_kitchen_dispatches()`  every minute, and it moved the order to
--                              `dispatch_stalled` at the same time as it alerted.
--
-- After this file both sweeps do exactly one thing: they tell the admin, once per
-- order. The order keeps its status, stays visible to every captain, and ends for
-- two reasons only — someone accepts it, or the admin cancels it by hand.
--
-- The "once" matters: the sweeps run every minute and every five minutes, so an
-- alert without a marker would fire 288 times a day for one stuck order. The
-- marker is the notification row itself, matched on the request or order id, so
-- no new column is needed and nothing can drift out of step with it.
--
-- Nothing here touches money, the cash flag, disputes or the deposit ledger: this
-- is one behaviour change, reversible by restoring the two bodies.

-- ── 1. Rides and any other request: notify, never cancel ───────────────────
create or replace function public.expire_stale_requests()
returns integer
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_minutes int;
  v_every   int;
  v_last    timestamptz;
  v_count   int := 0;
  r         record;
begin
  v_minutes := public.request_expiry_minutes();
  if v_minutes is null or v_minutes <= 0 then
    return 0;
  end if;

  -- The cadence gate: a tick that arrives too soon does nothing and leaves the
  -- last-sweep stamp alone, so the next real sweep still counts from the last
  -- one that actually ran.
  v_every := public.request_expiry_sweep_minutes();
  select nullif((value #>> '{}'), '')::timestamptz
    into v_last
    from public.app_settings where key = 'request_expiry_last_sweep_at';
  if v_last is not null and v_last > now() - make_interval(mins => v_every) then
    return 0;
  end if;

  update public.app_settings
     set value = to_jsonb(now())
   where key = 'request_expiry_last_sweep_at';

  for r in
    select id, rider_id, variant
    from public.requests
    where status in ('searching', 'offered')
      and created_at < now() - make_interval(mins => v_minutes)
    for update skip locked
  loop
    -- One alert per order, ever: the notification row is the marker.
    if exists (
      select 1 from public.notifications n
       where n.payload ->> 'type' = 'request_waiting_admin'
         and n.payload ->> 'request_id' = r.id::text
    ) then
      continue;
    end if;

    insert into public.notifications (user_id, title, body, payload, kind)
    select u.id,
           'طلب مستني من زمان',
           'طلب ' || r.id || ' عدّى ' || v_minutes || ' دقيقة ومحدش قبله. الطلب لسه مفتوح ومتاح لأي كابتن — راجعه أو الغيه بنفسك.',
           jsonb_build_object('request_id', r.id, 'type', 'request_waiting_admin', 'variant', r.variant),
           'admin_alert'
      from public.users u
     where u.role = 'admin';

    v_count := v_count + 1;
  end loop;

  return v_count;
end
$fn$;

-- ── 2. Kitchen dispatch: alert, and leave the order in `dispatching` ───────
create or replace function public.escalate_stale_kitchen_dispatches()
returns integer
language plpgsql
security definer
set search_path to 'public'
as $fn$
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

    -- The one line that changed: no `status = 'dispatch_stalled'`. The order is
    -- still dispatching because it still is: it is waiting for a captain.
    update public.kitchen_orders
      set escalated_at = now()
      where id = v_row.id;

    v_found := v_found + 1;
  end loop;

  delete from public.kitchen_dispatch_checks
   where ran_at < now() - interval '7 days';

  insert into public.kitchen_dispatch_checks (ran_at, stalled_found) values (now(), v_found);
  return v_found;
end
$fn$;
