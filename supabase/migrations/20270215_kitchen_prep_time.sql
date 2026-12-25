-- 20270174_kitchen_prep_time.sql — how long the food needs, per dish, and when
-- the order is due
--
-- The owner's refinement: mahshi is 30 minutes and grilled chicken is 50, so the
-- time is a property of **what she cooks**, not a number she types per order.
-- Three facts follow from that, and none of them exists today:
--
--   * `kitchen_dishes.prep_minutes` — how long each dish takes;
--   * the order's estimate — the **longest** dish time across its lines, counted
--     from the moment she accepts;
--   * `kitchen_orders.ready_at` — the instant that estimate runs out, stored so
--     the stall guard can compare against it later without recomputing from a dish
--     whose time may have changed since.
--
-- ── The four decisions this file takes ────────────────────────────────────
--
-- 1. **The dish carries the time; the order carries the answer.** `prep_minutes`
--    on `kitchen_dishes` is what she set when she created the dish. The order gets
--    `prep_minutes` (the resolved estimate) and `ready_at` (the instant). Storing
--    the resolved number is deliberate: the promise is made once, at accept, and
--    it must not move because a dish was re-timed afterwards. A generated column
--    cannot do it — it cannot call `now()`.
--
-- 2. **Longest, not sum.** A kitchen cooking mahshi and grilled chicken together
--    is not 80 minutes; it is the 50 the chicken needs. `max()`, stated here
--    because the sum is the obvious wrong answer.
--
-- 3. **The accept press can override it for one order.** `set_kitchen_order_status`
--    gains `p_prep_minutes integer default null`. When it is null the estimate is
--    computed; when it is not, hers wins for that order and the dishes are not
--    touched. The deployed app calls that RPC with exactly two named parameters
--    today, so it keeps working untouched and gets the computed estimate; her
--    panel passes a value only when she overrides.
--
-- 4. **The default is the admin's, and the kitchen's own number beats it.** The
--    chain at accept is: her override → `max(kitchen_dishes.prep_minutes)` → her
--    kitchen's `kitchens.prep_minutes` (the number she already set) →
--    `app_settings.kitchen_prep_default_minutes` → 45. The admin's default for a
--    **new dish** is the same setting, which is what her dish form pre-fills.
--
-- ── What it does to the stall guard ───────────────────────────────────────
--
-- `20270169` §4 notifies the operator when an order sits in `preparing` with no
-- request past a flat five-minute window. That sweep is restated here to prefer
-- the honest clock: the alert fires when **`ready_at` has passed** with no captain
-- sent, and falls back to the flat window for an order with no `ready_at` — every
-- order accepted before this file existed.
--
-- ── What is deliberately not here ─────────────────────────────────────────
--
-- The owner decided it is customer-facing: «آه يظهر، ولو في تعديل الطباخة هتبلّغه» —
-- yes it shows, and if she changes it she tells him. So §5 adds the revision path:
-- she moves the time for one order and the customer is notified with the new one.
-- Same `notifications` table 20270170 writes to, so it reaches the app's list with
-- no push. No new row shape was needed, and that was checked rather than assumed:
-- the table is `user_id, title, body, payload, read_at, created_at` with the kind
-- inside `payload`, and the app renders title and body for any row.
--
-- Verification: syntax check only. Applied by the database owner, after `20270107`
-- (the tables), `20270110` (the status function this file restates) and `20270169`
-- (the sweep it restates). Grants are reissued below because a dropped function
-- takes its grants with it.

-- ── 1. The dish's time ─────────────────────────────────────────────────────
alter table public.kitchen_dishes
  add column if not exists prep_minutes integer;

-- A dish that takes zero minutes is not cooking, and four hours is not a dish. The
-- bound catches a form sending seconds where minutes were meant; it is not an
-- argument with a slow kitchen.
alter table public.kitchen_dishes
  drop constraint if exists kitchen_dishes_prep_minutes_check;
alter table public.kitchen_dishes
  add constraint kitchen_dishes_prep_minutes_check
  check (prep_minutes is null or (prep_minutes >= 1 and prep_minutes <= 240));

comment on column public.kitchen_dishes.prep_minutes is
  'How long this dish takes her to cook. Null means she has not said, and the order estimate skips it.';

-- The admin's default for a new dish, and the last resort for an order whose dishes
-- have no time. A row, not a constant, because every default in this app is the
-- admin's. `jsonb` number, matching how the other deadline settings are stored.
insert into public.app_settings (key, value, value_type, category, label_ar, description_ar, min_value, max_value, is_public)
values (
  'kitchen_prep_default_minutes', '30'::jsonb, 'number', 'food',
  'وقت تحضير الصنف الافتراضي (دقيقة)',
  'الوقت اللي بيتحط افتراضيًا في خانة وقت التحضير لأي صنف جديد',
  1, 240, true
)
on conflict (key) do nothing;

-- ── 2. The order's answer ──────────────────────────────────────────────────
alter table public.kitchen_orders
  add column if not exists prep_minutes integer,
  add column if not exists ready_at timestamptz;

alter table public.kitchen_orders
  drop constraint if exists kitchen_orders_prep_minutes_check;
alter table public.kitchen_orders
  add constraint kitchen_orders_prep_minutes_check
  check (prep_minutes is null or (prep_minutes >= 1 and prep_minutes <= 240));

comment on column public.kitchen_orders.prep_minutes is
  'The estimate for this order: her override, or the longest dish time, resolved at accept.';
comment on column public.kitchen_orders.ready_at is
  'When that estimate runs out: the instant she said the food would be ready.';

-- The sweep reads orders in `preparing` with no request, and only those.
create index if not exists idx_kitchen_orders_awaiting_dispatch
  on public.kitchen_orders (ready_at, updated_at)
  where status = 'preparing' and request_id is null;

-- ── 3. The accept press resolves it ────────────────────────────────────────
-- The transition table is unchanged, character for character. What is added is the
-- estimate on the move into `accepted`.
--
-- Dropped and recreated rather than replaced: a new parameter is a new signature,
-- and `create or replace` would leave the two-argument function in place beside it,
-- so PostgREST would have two candidates for the same named call.
drop function if exists public.set_kitchen_order_status(uuid, text);

-- `create or replace`, not `create`: the drop above removes the two-argument
-- version, and a re-run of this file must replace the three-argument one rather
-- than collide with it.
create or replace function public.set_kitchen_order_status(
  p_order_id uuid,
  p_status text,
  p_prep_minutes integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order public.kitchen_orders%rowtype;
  v_allowed boolean;
  v_prep integer;
  v_longest integer;
begin
  select * into v_order from public.kitchen_orders where id = p_order_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;
  if not (is_admin() or is_kitchen_member(v_order.kitchen_id)) then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  -- The whole transition table, in one place, so no screen can invent a jump.
  v_allowed := case v_order.status
    when 'pending' then p_status in ('accepted', 'rejected', 'cancelled')
    when 'accepted' then p_status in ('preparing', 'cancelled')
    when 'preparing' then p_status in ('cancelled')
    when 'dispatching' then p_status in ('on_the_way', 'delivered', 'cancelled')
    when 'dispatch_stalled' then p_status in ('on_the_way', 'delivered', 'cancelled')
    when 'on_the_way' then p_status in ('delivered')
    else false
  end;

  if not v_allowed then
    return jsonb_build_object('error', 'invalid_transition', 'from', v_order.status, 'to', p_status);
  end if;

  if p_status = 'accepted' then
    -- The longest dish on the order, matched on the snapshot's `dish_id` and
    -- scoped to this kitchen so a stale id cannot borrow another kitchen's time.
    select max(d.prep_minutes) into v_longest
      from jsonb_array_elements(v_order.items) as item
      join public.kitchen_dishes d
        on d.id = (item->>'dish_id')::uuid
       and d.kitchen_id = v_order.kitchen_id
     where d.prep_minutes is not null;

    -- Her override, then the longest dish, then her kitchen's number, then the
    -- admin's default, then 45. `nullif(..., 0)` because a kitchen whose
    -- `prep_minutes` is 0 has not set one, and zero minutes is not a promise.
    v_prep := coalesce(
      p_prep_minutes,
      v_longest,
      nullif((select prep_minutes from public.kitchens where id = v_order.kitchen_id), 0),
      nullif((select (value #>> '{}')::integer from public.app_settings
               where key = 'kitchen_prep_default_minutes'
                 and jsonb_typeof(value) = 'number'), 0),
      45
    );

    -- A caller can still send nonsense; the column's check would raise on it, and a
    -- raise inside the accept press looks like a broken button. Clamped, and the
    -- clamp is stated rather than silent: the check above still holds.
    v_prep := least(greatest(v_prep, 1), 240);

    update public.kitchen_orders
       set status = p_status,
           prep_minutes = v_prep,
           ready_at = now() + make_interval(mins => v_prep)
     where id = p_order_id;

    return jsonb_build_object(
      'order_id', p_order_id,
      'status', p_status,
      'prep_minutes', v_prep,
      'ready_at', (select ready_at from public.kitchen_orders where id = p_order_id)
    );
  end if;

  update public.kitchen_orders set status = p_status where id = p_order_id;
  return jsonb_build_object('order_id', p_order_id, 'status', p_status);
end $$;

revoke all on function public.set_kitchen_order_status(uuid, text, integer) from public, anon;
grant execute on function public.set_kitchen_order_status(uuid, text, integer) to authenticated;

-- ── 4. The stall guard now reads the promise ───────────────────────────────
-- 20270169 §4, restated. The difference is the clock it measures against:
--
--   * an order with a `ready_at` — the alert fires when that instant has passed
--     and no captain has been sent. A kitchen that promised 90 minutes is not late
--     at minute 6.
--   * an order without one — accepted before this file existed — falls back to the
--     flat window from `app_settings.kitchen_dispatch_timeout_minutes`.
--
-- One notification per order, as before: the `kind` is unchanged, so an order
-- already reported by the old sweep is not reported again by this one.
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
  -- The helper 20270108 ships, because that row is `{"minutes": 5}`.
  v_minutes := public.kitchen_dispatch_timeout_minutes();

  for v_order in
    select o.id, o.kitchen_id, o.updated_at, o.ready_at, k.name
      from public.kitchen_orders o
      join public.kitchens k on k.id = o.kitchen_id
     where o.status = 'preparing'
       and o.request_id is null
       -- The promise first; the flat window only when there is no promise.
       and coalesce(o.ready_at, o.updated_at + make_interval(mins => v_minutes)) < now()
       and not exists (
         select 1 from public.notifications n
          where n.payload->>'kitchen_order_id' = o.id::text
            and n.payload->>'kind' = 'kitchen_order_never_dispatched'
       )
  loop
    v_waited := greatest(
      0,
      floor(extract(epoch from (now() - coalesce(v_order.ready_at, v_order.updated_at))) / 60)::integer
    );

    for v_admin in select id from public.users where role = 'admin' loop
      insert into public.notifications (user_id, title, body, payload)
      values (
        v_admin.id,
        'طلب مطبخ في التحضير ومفيش كابتن اتبعتله',
        'مطبخ ' || coalesce(v_order.name, '') || ': الطلب في التحضير ووقت التحضير اللي اتحدد خلص من ' ||
          v_waited::text || ' دقيقة، ومحدش بعت كابتن. الطلب مش هيوصل لحد ما يتبعت.',
        jsonb_build_object(
          'kind', 'kitchen_order_never_dispatched',
          'kitchen_order_id', v_order.id,
          'kitchen_id', v_order.kitchen_id,
          'waited_minutes', v_waited,
          'ready_at', v_order.ready_at,
          'actions', jsonb_build_array('dispatch_now', 'call_kitchen', 'cancel_and_refund')
        )
      );
    end loop;

    v_count := v_count + 1;
  end loop;

  return v_count;
end $$;

revoke all on function public.notify_kitchen_orders_never_dispatched() from public, anon, authenticated;

-- The cron entry from 20270169 already points at this function by name, so it
-- needs no second registration here. Stated rather than assumed: if the job is
-- missing because 20270169 has not run, run 20270169 first.

-- ── 5. She revises the time, and the customer is told ─────────────────────
-- One order, one number. The dish is not touched: a house full of guests or an
-- oven that dies changes tonight, not her menu.
--
-- The notice fires only when there was an earlier time to change. The first
-- estimate is the accept, and telling a customer "the time changed" a second
-- after he ordered, to the time he was already given, is noise.
create or replace function public.revise_kitchen_order_ready_time(
  p_order_id uuid,
  p_prep_minutes integer
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order public.kitchen_orders%rowtype;
  v_prep integer;
  v_ready timestamptz;
  v_prev timestamptz;
  v_kitchen text;
  v_clock text;
begin
  if p_prep_minutes is null or p_prep_minutes < 1 or p_prep_minutes > 240 then
    return jsonb_build_object('error', 'invalid_prep_minutes');
  end if;

  select * into v_order from public.kitchen_orders where id = p_order_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;
  if not (is_admin() or is_kitchen_member(v_order.kitchen_id)) then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  -- Only while the food is still hers to promise. Once a captain is carrying it
  -- the time is his, and once it is delivered the promise is history.
  if v_order.status not in ('accepted', 'preparing') then
    return jsonb_build_object('error', 'not_revisable', 'status', v_order.status);
  end if;

  v_prev := v_order.ready_at;
  v_prep := least(greatest(p_prep_minutes, 1), 240);
  v_ready := now() + make_interval(mins => v_prep);

  update public.kitchen_orders
     set prep_minutes = v_prep,
         ready_at = v_ready
   where id = p_order_id;

  if v_prev is not null and v_prev <> v_ready then
    select name into v_kitchen from public.kitchens where id = v_order.kitchen_id;

    -- Twelve-hour clock and the Arabic meridiem, the shape every other time in
    -- this app prints: a «14:30» here and a «2:30 م» on the order screen is the
    -- kind of mismatch nobody reports and everybody notices.
    v_clock := to_char(v_ready at time zone 'Africa/Cairo', 'FMHH12:MI')
      || case
           when extract(hour from (v_ready at time zone 'Africa/Cairo')) >= 12 then ' م'
           else ' ص'
         end;

    insert into public.notifications (user_id, title, body, payload)
    values (
      v_order.user_id,
      'وقت طلبك اتغيّر',
      'مطبخ ' || coalesce(v_kitchen, '') || ' بلّغ إن الطلب هيبقى جاهز ' || v_clock || '.',
      jsonb_build_object(
        'kind', 'kitchen_order_ready_time_revised',
        'kitchen_order_id', v_order.id,
        'kitchen_id', v_order.kitchen_id,
        'ready_at', v_ready,
        'previous_ready_at', v_prev
      )
    );
  end if;

  return jsonb_build_object(
    'order_id', p_order_id,
    'prep_minutes', v_prep,
    'ready_at', v_ready
  );
end $$;

revoke all on function public.revise_kitchen_order_ready_time(uuid, integer) from public, anon;
grant execute on function public.revise_kitchen_order_ready_time(uuid, integer) to authenticated;
