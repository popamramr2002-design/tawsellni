-- 20270169_kitchen_dispatch_when_ready.sql — the captain is called when the food
-- is ready, and the food is ready when she says so
--
-- Two earlier versions of this file guessed the moment and both were wrong.
-- `20270136` dispatched on **insert**, so every order was dispatched at checkout,
-- before she accepted it: her card was born in `dispatching`, «اقبل الطلب» never
-- rendered, and a captain could be sent to a kitchen where nothing was cooking.
-- The first version of this file moved the trigger to `preparing`, which is the
-- moment she **starts** cooking — better, but still a guess, and it made her
-- «جاهز — ابعت كابتن» button unreachable, because the trigger fired in the same
-- transaction and the order was already `dispatching` before anything could read
-- it.
--
-- The owner settled it, and his reasoning is the one that counts: cooking here can
-- take more than an hour, and a captain may already be near the customer. A
-- captain called when she starts cooking stands at the door for an hour; a captain
-- already nearby needs five minutes. So the call belongs at the food being ready,
-- and the only thing that knows when the food is ready is her.
--
-- **So there is no dispatch trigger at all.** «جاهز — ابعت كابتن» calls
-- `dispatch_kitchen_order`, which is what it was built to do, and the RPC keeps
-- every guard it had: no pickup pin, zero delivery fee, no `kitchen_delivery`
-- service type — each refused with a reason she can read.
--
-- What replaces the trigger is not another trigger, it is a person. Two sweeps run
-- on the same every-minute cron and name the orders nobody moved:
--
--   §3  an order nobody **accepted** past the kitchen's prep window;
--   §4  an order she started cooking and never called a captain for.
--
-- Both windows are rows in `app_settings`, not constants in this file, because a
-- deadline is something the operator tunes.
--
-- What removing the trigger changes for the two orders `20270136` was written for
-- (b96effc8, 55131536 — pending, no request, invisible to every captain): they
-- were invisible because nothing called dispatch and nothing watched. §3 watches
-- now, and it watches `pending` as well as `accepted`.
--
-- Verification: syntax check only. Applied by the database owner, after `20270108`
-- (dispatch), `20270110` (the status table), `20270136` (the insert trigger this
-- file removes) and `20270137` (the function restated in §2).

-- ── 1. The trigger goes ────────────────────────────────────────────────────
-- One name covers both versions: `20270136` created `trg_kitchen_order_dispatch`
-- on insert, and the first cut of this file recreated it on update of status.
-- Dropping the trigger first and the function second leaves no path that
-- dispatches without her press.
drop trigger if exists trg_kitchen_order_dispatch on public.kitchen_orders;
drop function if exists public.trg_kitchen_order_dispatch();

-- ── 2. The pins on the request ─────────────────────────────────────────────
-- Restated from `20270137` with the two drop coordinates written from the address
-- snapshot. Nothing else in the body changes: same guards, same statuses, same
-- answer shape.
create or replace function public.dispatch_kitchen_order_internal(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order public.kitchen_orders%rowtype;
  v_pickup public.kitchen_pickup%rowtype;
  v_service_type uuid;
  v_request_id uuid;
  v_drop_lat double precision;
  v_drop_lng double precision;
begin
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

  if v_order.delivery_fee is null or v_order.delivery_fee <= 0 then
    return jsonb_build_object('error', 'zero_delivery_fee',
      'hint', 'this order has no delivery fee; set one on the kitchen before dispatching',
      'order_id', p_order_id);
  end if;

  select * into v_pickup from public.kitchen_pickup where kitchen_id = v_order.kitchen_id;
  if not found or v_pickup.lat is null or v_pickup.lng is null then
    return jsonb_build_object('error', 'missing_pickup_point');
  end if;

  select id into v_service_type from public.service_types where code = 'kitchen_delivery';
  if v_service_type is null then
    return jsonb_build_object('error', 'missing_service_type');
  end if;

  -- The customer's pin, when they dropped one. A JSON null, a missing key and a
  -- non-numeric string all answer null — this must never raise on an address
  -- somebody typed by hand.
  begin
    v_drop_lat := nullif(v_order.address->>'lat', '')::double precision;
    v_drop_lng := nullif(v_order.address->>'lng', '')::double precision;
  exception when others then
    v_drop_lat := null;
    v_drop_lng := null;
  end;

  insert into public.requests (
    rider_id, service_type_id, variant,
    pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address, notes,
    suggested_price, rider_price, status
  ) values (
    v_order.user_id, v_service_type, 'kitchen',
    v_pickup.lat, v_pickup.lng, v_pickup.street_address,
    v_drop_lat, v_drop_lng, coalesce(v_order.address->>'details', ''), v_order.notes,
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

revoke all on function public.dispatch_kitchen_order_internal(uuid) from public, anon, authenticated;

-- ── 3. The safety net: tell a person ───────────────────────────────────────
-- Called by the same every-minute cron as `escalate_stale_kitchen_dispatches`.
-- An order that has waited past the kitchen's prep window without being accepted
-- is an order nobody is cooking, and the operator is the only party who can do
-- something about it. One notification per order: the `payload` carries the order
-- id and the function skips an order it has already reported.
create or replace function public.notify_kitchen_orders_awaiting_acceptance()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order record;
  v_admin record;
  v_count integer := 0;
  v_window integer;
begin
  -- Shape-tolerant on purpose: `kitchen_dispatch_timeout_minutes` is stored as
  -- `{"minutes": 5}` by 20270108, and a row that follows that shape would break a
  -- bare cast. Numbers are read, objects are ignored, absent means 45.
  select coalesce(
           (select (value #>> '{}')::integer from public.app_settings
             where key = 'kitchen_prep_minutes' and jsonb_typeof(value) = 'number'),
           45)
    into v_window;

  for v_order in
    select o.id, o.kitchen_id, o.created_at, k.name
      from public.kitchen_orders o
      join public.kitchens k on k.id = o.kitchen_id
     where o.status in ('pending', 'accepted')
       and o.request_id is null
       and o.created_at < now() - make_interval(mins => v_window)
       and not exists (
         select 1 from public.notifications n
          where n.payload->>'kitchen_order_id' = o.id::text
            and n.payload->>'kind' = 'kitchen_order_unaccepted'
       )
  loop
    for v_admin in select id from public.users where role = 'admin' loop
      insert into public.notifications (user_id, title, body, payload)
      values (
        v_admin.id,
        'طلب مطبخ مستني من غير قبول',
        -- Words the operator can act on: which kitchen, and how long.
        'مطبخ ' || v_order.name || ' عنده طلب من ' ||
          to_char(v_order.created_at at time zone 'Africa/Cairo', 'HH24:MI') ||
          ' لسه محدش قبله.',
        jsonb_build_object(
          'kind', 'kitchen_order_unaccepted',
          'kitchen_order_id', v_order.id,
          'kitchen_id', v_order.kitchen_id
        )
      );
    end loop;
    v_count := v_count + 1;
  end loop;

  return v_count;
end $$;

revoke all on function public.notify_kitchen_orders_awaiting_acceptance() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'kitchen-order-awaiting-acceptance',
      '* * * * *',
      'select public.notify_kitchen_orders_awaiting_acceptance()'
    );
  end if;
end $$;

-- ── 4. She started cooking and nobody called a captain ─────────────────────
-- The one state the other sweep cannot see. `20270170`'s stage 2 looks for
-- `dispatching` or `dispatch_stalled` **with a `request_id`** — an order that was
-- dispatched and found no captain. An order still in `preparing` with no request
-- has no `dispatched_at` and no request at all, so it is invisible to that sweep
-- and to every captain. Before this file the trigger covered it by dispatching on
-- entry; with the trigger gone this is the only order that can sit unseen, so it
-- gets its own sweep.
--
-- The window is the same setting `20270170` reads, default five minutes: one knob
-- for "how long before a person hears", not two that drift.
create or replace function public.notify_kitchen_orders_never_dispatched()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order record;
  v_admin record;
  v_count integer := 0;
  v_minutes integer;
  v_waited integer;
begin
  -- The helper 20270108 already ships, and the only correct reader of that row:
  -- its value is `{"minutes": 5}`, so a bare `value::integer` cast raises
  -- "cannot cast jsonb object to type integer" every time this sweep ran.
  v_minutes := public.kitchen_dispatch_timeout_minutes();

  for v_order in
    select o.id, o.kitchen_id, o.updated_at, k.name
      from public.kitchen_orders o
      join public.kitchens k on k.id = o.kitchen_id
     where o.status = 'preparing'
       and o.request_id is null
       and o.updated_at < now() - make_interval(mins => v_minutes)
       and not exists (
         select 1 from public.notifications n
          where n.payload->>'kitchen_order_id' = o.id::text
            and n.payload->>'kind' = 'kitchen_order_never_dispatched'
       )
  loop
    v_waited := greatest(0, floor(extract(epoch from (now() - v_order.updated_at)) / 60)::integer);

    -- The operator, once per order. `dispatch_now` is first because it is the one
    -- action that needs no decision from anybody: the order is real, it is
    -- cooking, and it needs a captain.
    for v_admin in select id from public.users where role = 'admin' loop
      insert into public.notifications (user_id, title, body, payload)
      values (
        v_admin.id,
        'طلب مطبخ في التحضير ومفيش كابتن اتبعتله',
        'مطبخ ' || coalesce(v_order.name, '') || ': الطلب في التحضير من ' ||
          v_waited::text || ' دقيقة ومحدش بعت كابتن. الطلب مش هيوصل لحد ما يتبعت.',
        jsonb_build_object(
          'kind', 'kitchen_order_never_dispatched',
          'kitchen_order_id', v_order.id,
          'kitchen_id', v_order.kitchen_id,
          'waited_minutes', v_waited,
          'actions', jsonb_build_array('dispatch_now', 'call_kitchen', 'cancel_and_refund')
        )
      );
    end loop;

    v_count := v_count + 1;
  end loop;

  return v_count;
end $$;

revoke all on function public.notify_kitchen_orders_never_dispatched() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'kitchen-order-never-dispatched',
      '* * * * *',
      'select public.notify_kitchen_orders_never_dispatched()'
    );
  end if;
end $$;
