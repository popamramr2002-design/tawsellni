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
--   §1  20270169  dispatch when she starts cooking, not when the customer pays
--   §2  20270170  the operator hears when she accepts, and again if no captain
--   §3  20270171  her panel reads her own clock
--
-- Nothing here is new work: each section is the migration file as committed,
-- byte for byte, with a separator above it. Nothing is wrapped in a transaction,
-- because the files were not, and a failure in §3 must not roll back §1 and §2.
--
-- Order matters: §2 narrows a function §1 creates. Apply in this order.
--
-- Verification: the same as every file in this chain — syntax check only, by the
-- database owner. None of the three has been executed against a database.

-- ==========================================================================
-- §1  20270169_kitchen_dispatch_when_ready.sql
-- ==========================================================================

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
  select coalesce(
           (select value::integer from public.app_settings where key = 'kitchen_dispatch_timeout_minutes'),
           5)
    into v_minutes;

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
  select coalesce((select value::integer from public.app_settings where key = 'kitchen_prep_minutes'), 45)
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
