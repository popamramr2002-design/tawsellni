-- 08_kitchen_dispatch_and_notifications.sql — the three files that make the
-- kitchen screens actually work, in one paste
--
-- The seven files the owner already has (`01_20270161` .. `07_20270168`) end at
-- the order count. They do not contain the dispatch fix, the operator
-- notifications, or her own clock, because those three were committed after the
-- batch was cut. Applying only the seven leaves the kitchen in the state that
-- looks unchanged: the dispatch trigger still fires at checkout, so her card is
-- born in `dispatching`, «اقبل الطلب» and «جاهز — ابعت كابتن» never render, and
-- the screen the owner is trying to fix looks exactly as it does today.
--
-- This file is those three files, verbatim and in dependency order:
--
--   §1  20270169  the captain is called by her press, and two sweeps name the
--                 orders nobody moved
--   §2  20270170  the operator hears when she accepts, and again if no captain
--   §3  20270171  her panel reads her own clock
--
-- Nothing here is new work: each section is the migration file as committed,
-- byte for byte, with a separator above it. Nothing is wrapped in a transaction,
-- because the files were not, and a failure in §3 must not roll back §1 and §2.
--
-- Order matters: §2 narrows a function §1 creates. Apply in this order.
--
-- ── What §1 changed, and why it is not the version you saw first ──────────
--
-- The first cut of `20270169` moved the dispatch trigger from insert to
-- `preparing` — the moment she starts cooking. The owner rejected that: cooking
-- here can take more than an hour, and a captain may already be near the
-- customer, so an early call parks a man at a door while a nearby captain needs
-- five minutes. **§1 now removes the dispatch trigger entirely.** Her «جاهز —
-- ابعت كابتن» press is the moment, and `dispatch_kitchen_order` keeps every
-- guard it had. What covers the orders nobody moves is a person: two sweeps, on
-- the same every-minute cron, that notify the operator.
--
-- Verification: the same as every file in this chain — syntax check only, by the
-- database owner. None of the three has been executed against a database.

-- ==========================================================================
-- §1  20270169_kitchen_dispatch_when_ready.sql
-- ==========================================================================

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

-- ==========================================================================
-- §2  20270170_kitchen_operator_notifications.sql
-- ==========================================================================

-- 20270170_kitchen_operator_notifications.sql — the operator hears early, and
-- then hears once more with something to press
--
-- The owner asked for the operator to be told before something goes wrong, not
-- only after. Two stages, and they are different jobs:
--
--   **Stage 1, the moment she accepts.** Kitchen, how many dishes, the amount,
--   and when the food has to leave. Early on purpose: it gives him time to line
--   up a captain while she cooks, which is preparation rather than firefighting.
--
--   **Stage 2, no captain by the deadline.** The order, how long it has waited,
--   and **what he can do about it**: call a captain himself, raise the delivery
--   fee on that order to attract one, or cancel and refund the customer. An alert
--   that says "no captain" with nothing to press is a phone buzzing at four in the
--   morning for nothing.
--
--   **And she hears it too**, quietly: a line that the order is still looking for
--   a captain. Not an alarm — she cannot fix it — but she should not be the last to
--   know while the food goes cold.
--
-- Three rules, and each one is a line below:
--
--   1. **Once per event, never once per check.** Both stages record a
--      notification per order and stage, and skip the insert when it exists — the
--      same guard shape as the settlement, because a sweep runs every minute and
--      a phone that buzzes every minute gets muted.
--   2. **Stage 1 never fires for an order she did not accept.** It fires on the
--      move into `accepted` and nothing else, and the "nobody accepted this"
--      notification is narrowed to `pending` in the same file, so the two can
--      never both fire for one order.
--   3. **No customer number in the operator's message.** He needs the kitchen, the
--      order and the time. The customer is not his to call, and a phone number in
--      a notification is a phone number in a notification forever.
--
-- Verification: syntax check only. Applied by the database owner, after `20270110`
-- (statuses and members), `20270169` (the awaiting-acceptance function this file
-- narrows) and `20270108` (the cron helper it registers beside).

-- ── Stage 1: she accepted it ───────────────────────────────────────────────
create or replace function public.notify_operator_order_accepted()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_kitchen public.kitchens%rowtype;
  v_admin record;
  v_dishes integer;
  v_prep integer;
  v_leaves text;
begin
  if new.status <> 'accepted' then
    return new;
  end if;

  -- Once per order, whatever else happens: a status that passes through
  -- `accepted` twice (it cannot today) would still tell him once.
  if exists (
    select 1 from public.notifications n
     where n.payload->>'kitchen_order_id' = new.id::text
       and n.payload->>'kind' = 'kitchen_order_accepted'
  ) then
    return new;
  end if;

  select * into v_kitchen from public.kitchens where id = new.kitchen_id;
  v_dishes := coalesce(jsonb_array_length(new.items), 0);
  v_prep := coalesce(v_kitchen.prep_minutes, 45);
  -- When it has to leave, not when it was accepted: the operator is arranging a
  -- captain, so the useful number is the deadline.
  v_leaves := to_char((now() at time zone 'Africa/Cairo') + make_interval(mins => v_prep), 'HH24:MI');

  for v_admin in select id from public.users where role = 'admin' loop
    insert into public.notifications (user_id, title, body, payload)
    values (
      v_admin.id,
      'طلب مطبخ جديد اتقبل',
      'مطبخ ' || coalesce(v_kitchen.name, '') || ': ' || v_dishes::text || ' صنف، ' ||
        -- The amount she is cooking for. `subtotal` is the food; the delivery fee
        -- is the captain's and the service fee is the platform's.
        round(coalesce(new.subtotal, 0), 2)::text || ' ج.م. لازم يخرج الساعة ' || v_leaves || '.',
      jsonb_build_object(
        'kind', 'kitchen_order_accepted',
        'kitchen_order_id', new.id,
        'kitchen_id', new.kitchen_id,
        'dishes', v_dishes,
        'leaves_by', v_leaves
      )
    );
  end loop;

  return new;
end $$;

revoke all on function public.notify_operator_order_accepted() from public, anon, authenticated;

drop trigger if exists trg_kitchen_order_operator_accepted on public.kitchen_orders;
create trigger trg_kitchen_order_operator_accepted
  after update of status
  on public.kitchen_orders
  for each row
  when (new.status = 'accepted')
  execute function public.notify_operator_order_accepted();

-- ── Stage 2: nobody came for it ────────────────────────────────────────────
create or replace function public.notify_kitchen_orders_without_captain()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order record;
  v_admin record;
  v_cook record;
  v_count integer := 0;
  v_minutes integer;
  v_waited integer;
begin
  -- 20270108 stores this row as `{"minutes": 5}` and ships the only correct
  -- reader; a bare `value::integer` cast raises on an object, every minute.
  v_minutes := public.kitchen_dispatch_timeout_minutes();

  for v_order in
    select o.id, o.kitchen_id, o.dispatched_at, o.subtotal, k.name
      from public.kitchen_orders o
      join public.kitchens k on k.id = o.kitchen_id
     where o.status in ('dispatching', 'dispatch_stalled')
       and o.request_id is not null
       and o.dispatched_at is not null
       and o.dispatched_at < now() - make_interval(mins => v_minutes)
       and not exists (
         select 1 from public.notifications n
          where n.payload->>'kitchen_order_id' = o.id::text
            and n.payload->>'kind' = 'kitchen_order_no_captain'
       )
  loop
    v_waited := greatest(0, floor(extract(epoch from (now() - v_order.dispatched_at)) / 60)::integer);

    -- The operator: what happened, and the three moves.
    for v_admin in select id from public.users where role = 'admin' loop
      insert into public.notifications (user_id, title, body, payload)
      values (
        v_admin.id,
        'طلب مطبخ مستني كابتن',
        'مطبخ ' || coalesce(v_order.name, '') || ': الطلب مستني ' || v_waited::text ||
          ' دقيقة ومفيش كابتن قبله. تقدر تكلّم كابتن، أو تزوّد أجرة التوصيل على الطلب ده، أو تلغيه وترجّع الفلوس للعميل.',
        jsonb_build_object(
          'kind', 'kitchen_order_no_captain',
          'kitchen_order_id', v_order.id,
          'kitchen_id', v_order.kitchen_id,
          'waited_minutes', v_waited,
          'actions', jsonb_build_array('call_captain', 'raise_delivery_fee', 'cancel_and_refund')
        )
      );
    end loop;

    -- Her: one quiet line. She cannot fix it, and she should not be the last to
    -- know. No number, no instruction — just the state of her order.
    for v_cook in
      select user_id from public.kitchen_members where kitchen_id = v_order.kitchen_id
    loop
      if not exists (
        select 1 from public.notifications n
         where n.user_id = v_cook.user_id
           and n.payload->>'kitchen_order_id' = v_order.id::text
           and n.payload->>'kind' = 'kitchen_order_no_captain_cook'
      ) then
        insert into public.notifications (user_id, title, body, payload)
        values (
          v_cook.user_id,
          'طلبك لسه بيدور على كابتن',
          'طلب #' || left(v_order.id::text, 6) || ' مستني كابتن من ' || v_waited::text ||
            ' دقيقة. إحنا بنتابع، والأكل محتاج يفضل سخن.',
          jsonb_build_object(
            'kind', 'kitchen_order_no_captain_cook',
            'kitchen_order_id', v_order.id
          )
        );
      end if;
    end loop;

    v_count := v_count + 1;
  end loop;

  return v_count;
end $$;

revoke all on function public.notify_kitchen_orders_without_captain() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'kitchen-order-without-captain',
      '* * * * *',
      'select public.notify_kitchen_orders_without_captain()'
    );
  end if;
end $$;

-- ── The two must not both fire for one order ───────────────────────────────
-- `notify_kitchen_orders_awaiting_acceptance` (20270169) covers orders nobody
-- accepted. It also matched `accepted`, which is the state stage 1 now owns — an
-- order she accepted and nobody dispatched would have produced two notifications
-- about two different problems. Narrowed to `pending`, which is the only state
-- that means "she has not taken it".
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
  -- Numbers are read, object-shaped rows are ignored, absent means 45: a bare
  -- cast here raises on a row written the way kitchen_dispatch_timeout_minutes is.
  select coalesce(
           (select (value #>> '{}')::integer from public.app_settings
             where key = 'kitchen_prep_minutes' and jsonb_typeof(value) = 'number'),
           45)
    into v_window;

  for v_order in
    select o.id, o.kitchen_id, o.created_at, k.name
      from public.kitchen_orders o
      join public.kitchens k on k.id = o.kitchen_id
     where o.status = 'pending'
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

-- ==========================================================================
-- §3  20270171_my_kitchens_clock.sql
-- ==========================================================================

-- 20270171_my_kitchens_clock.sql — her own panel reads the same clock the
-- customer does
--
-- 20270166 gave the storefront a clock (`kitchen_open_now`,
-- `kitchen_opens_next_at`) and left `my_kitchens()` returning the bare switch.
-- So the one screen she opens every evening could not say what her own week
-- says: a customer standing on a closed kitchen's card read «مقفول دلوقتي —
-- يفتح بكرة 6:00 م» while she read «مفتوح النهاردة» and could not tell why no
-- order was arriving.
--
-- Two columns added, both read-only, both from the same two functions the
-- storefront already uses. There is no second definition of open in this file.
--
-- What does not change: the function stays `security definer`, stays scoped to
-- `auth.uid()`, still returns only the kitchens she is a member of, and still
-- carries `area` and never the street — the pickup point lives in
-- `kitchen_pickup`, which has no policy for a cook.
--
-- The return type changes, so `create or replace` cannot carry it: the function
-- is dropped and recreated, and both grants are reissued below, because a
-- dropped function takes its grants with it and an unrevoked default would hand
-- execute to `public` for one deployment window.
--
-- Degrading: the app reads both columns as optional. Against a database without
-- this file her panel shows the switch alone, exactly as it does tonight.
--
-- Depends on 20270166 (both functions). Verification: syntax check only — this
-- file is committed as a file and is applied by the database owner.

drop function if exists public.my_kitchens();

create function public.my_kitchens()
returns table (
  kitchen_id uuid,
  name text,
  area text,
  is_open boolean,
  member_role text,
  is_open_now boolean,
  opens_next_at timestamptz
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    k.id,
    k.name,
    k.area,
    k.is_open,
    m.role,
    public.kitchen_open_now(k.id),
    public.kitchen_opens_next_at(k.id)
  from public.kitchen_members m
  join public.kitchens k on k.id = m.kitchen_id
  where m.user_id = auth.uid()
  order by k.name;
$$;

revoke all on function public.my_kitchens() from public, anon;
grant execute on function public.my_kitchens() to authenticated;
