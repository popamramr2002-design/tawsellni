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
