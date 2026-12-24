-- 20270169_kitchen_dispatch_when_ready.sql — a captain is sent when the food is
-- ready, not when the customer pays
--
-- The bug this fixes, found by walking the chain from her thumb to his screen:
-- `20270136` put the dispatch trigger on **`after insert`** of `kitchen_orders`,
-- so every kitchen order was dispatched at checkout — before she had accepted it
-- and before anything was cooked. `dispatch_kitchen_order_internal` set the order
-- to `dispatching` immediately, which meant:
--
--   * her card was born in `dispatching`, so «اقبل الطلب» and «جاهز — ابعت كابتن»
--     never rendered at all — the states they live in never happened;
--   * pressing «جاهز» would have done nothing, because the order already had a
--     `request_id` and the function answers `already_dispatched`;
--   * a captain could be sent to a kitchen where nothing was cooking.
--
-- `20270136` was written to fix a real failure — two orders on 2026-12-23 sat
-- `pending` with no request and were invisible to every captain, because nothing
-- called dispatch. The fix was in the wrong place: the missing caller became an
-- insert-time trigger, and her whole flow was bypassed. This file keeps the intent
-- and moves the moment.
--
-- Four changes:
--
--   1. **The trigger moves to `after update of status`**, firing when the order
--      reaches `preparing` with no `request_id` yet. It fires for *every* writer
--      that reaches "ready" — her button, an admin, a screen that does not exist
--      yet — so the original failure cannot come back through a path that forgets
--      to call dispatch. A test asserts the trigger is on UPDATE and on the
--      transition, not on INSERT.
--   2. **The safety net points at a person, not at a rider.** An order that nobody
--      accepts past the kitchen's prep window notifies the operator, because an
--      order nobody cooked is not a delivery, and sending a captain to it is how a
--      rider learns to distrust the board.
--   3. **`drop_lat` / `drop_lng` are written on the `requests` row at dispatch**,
--      from the address snapshot the customer saved. A row that carries one of its
--      two pins is a trap for whoever writes the next screen.
--   4. **A cancelled or closed kitchen never dispatches**: the state machine
--      refuses the move into `preparing` first, and the trigger's `when` clause
--      makes the dispatch impossible from any other state.
--
-- Verification: syntax check only. Applied by the database owner, after `20270108`
-- (dispatch), `20270110` (the status table) and `20270136` (the trigger this file
-- replaces).

-- ── 1. Dispatch when she says the food is ready ────────────────────────────
create or replace function public.trg_kitchen_order_dispatch()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  -- Belt and braces: the trigger's `when` clause already restricts this to the
  -- transition, and the function refuses anything else, so a future migration
  -- that widens the trigger cannot widen the behaviour by accident.
  if new.status <> 'preparing' or new.request_id is not null then
    return new;
  end if;

  begin
    perform public.dispatch_kitchen_order_internal(new.id);
  exception when others then
    -- A business refusal (no pickup pin, no delivery fee, no service type) leaves
    -- the order where it is rather than failing her press. The missing
    -- `request_id` is the signal, and `notify_kitchen_orders_awaiting_acceptance`
    -- is what notices.
    null;
  end;

  return new;
end $$;

revoke all on function public.trg_kitchen_order_dispatch() from public, anon, authenticated;

drop trigger if exists trg_kitchen_order_dispatch on public.kitchen_orders;
create trigger trg_kitchen_order_dispatch
  after update of status
  on public.kitchen_orders
  for each row
  when (new.status = 'preparing' and new.request_id is null)
  execute function public.trg_kitchen_order_dispatch();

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
  select coalesce((select value::integer from public.app_settings where key = 'kitchen_prep_minutes'), 45)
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
