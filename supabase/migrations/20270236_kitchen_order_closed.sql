-- ═══════════════════════════════════════════════════════════════════════════
-- 20270236_kitchen_order_closed.sql — an order that is finished says so
-- ═══════════════════════════════════════════════════════════════════════════
-- A kitchen order could be delivered and paid and still sit at `delivered`
-- forever. Nothing said "done", so the cook's history had no last state and any
-- query asking what is still open had to guess.
--
-- `closed` is that state, and two things reach it — no nightly job, no timer:
--   * an order that owes nothing at the door closes the moment it is delivered;
--   * an order that owes cash closes when the captain collects it.
-- `status` is text, so this is a value, not an enum change.
--
-- ── 0. The status column has a check, and `closed` has to be in it ─────────
-- The column is text, but a check constraint lists its values, so the new state
-- is a constraint change as well as a value. Dropped and rebuilt from the list
-- as it stands, plus the one new member.
alter table public.kitchen_orders
  drop constraint if exists kitchen_orders_status_check;

alter table public.kitchen_orders
  add constraint kitchen_orders_status_check
  check (status in ('pending', 'accepted', 'preparing', 'dispatching',
                    'dispatch_stalled', 'on_the_way', 'delivered',
                    'cancelled', 'rejected', 'closed'));

-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.kitchen_order_follow_trip()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_status text;
  v_target text;
begin
  if new.request_id is null then
    return new;
  end if;

  select status into v_status
    from public.kitchen_orders
   where request_id = new.request_id;

  if not found then
    -- A ride or a parcel: the same table, and nothing here is a kitchen order.
    return new;
  end if;

  -- 20270236: delivered is not the end. An order with nothing left to collect is
  -- closed as it is delivered; one that still owes cash at the door waits for
  -- `captain_collect_kitchen_cash`, which closes it.
  v_target := case
    when new.completed_at is not null then
      case when coalesce((select o.due_amount from public.kitchen_orders o
                           where o.request_id = new.request_id), 0) > 0
           then 'delivered' else 'closed' end
    when new.started_at is not null then 'on_the_way'
    else null
  end;

  if v_target is null then
    return new;
  end if;

  -- The same table `set_kitchen_order_status` enforces, restated here because a
  -- trigger writes the row directly. A state that is not reachable from where
  -- the order stands is not reachable from a trip either.
  if not (
       (v_target = 'on_the_way' and v_status in ('dispatching', 'dispatch_stalled'))
    or (v_target in ('delivered', 'closed')
        and v_status in ('dispatching', 'dispatch_stalled', 'on_the_way'))
  ) then
    return new;
  end if;

  begin
    update public.kitchen_orders
       set status = v_target
     where request_id = new.request_id
       -- The row as it was read. If something else moved it in between, this
       -- matches nothing and the order is left alone rather than overwritten.
       and status = v_status;
  exception when others then
    -- Deliberately swallowed: mirroring a status is never worth failing a
    -- delivery over. The trip keeps its own truth either way.
    null;
  end;

  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.captain_collect_kitchen_cash(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_captain        uuid := auth.uid();
  v_order          public.kitchen_orders%rowtype;
  v_assigned       uuid;
  v_kitchen_credit numeric(10, 2);
  v_kitchen_user   uuid;
  v_balance_now    numeric(12, 2);
  v_block          numeric(12, 2);
  v_cap            numeric(12, 2);
  v_cash_now       numeric(12, 2);
  v_captain_balance numeric(12, 2);
  v_kitchen_balance numeric(12, 2);
begin
  if v_captain is null then
    return jsonb_build_object('error', 'not_signed_in');
  end if;

  -- FOR UPDATE, so two taps cannot both read "not collected" and both move money.
  select * into v_order from public.kitchen_orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;

  -- Idempotent retry: the cash was already taken, and a second press is a success
  -- that moves nothing.
  if v_order.cash_collected_at is not null then
    return jsonb_build_object(
      'order_id', v_order.id,
      'due_amount', v_order.due_amount,
      'kitchen_credit', v_order.subtotal - v_order.commission_amount,
      'kitchen_credited_here', false,
      'collected_at', v_order.cash_collected_at,
      'idempotent', true
    );
  end if;

  if v_order.due_amount is null or v_order.due_amount <= 0 then
    return jsonb_build_object('error', 'nothing_to_collect');
  end if;

  if v_order.status not in ('on_the_way', 'delivered') then
    return jsonb_build_object('error', 'not_out_for_delivery', 'status', v_order.status);
  end if;

  select t.captain_id into v_assigned
    from public.trips t
   where t.request_id = v_order.request_id
   limit 1;

  if v_assigned is null or v_assigned <> v_captain then
    return jsonb_build_object('error', 'not_yours');
  end if;

  -- The gate on a cash order is how much cash he may be carrying, not how deep
  -- his wallet is: a 1000 order means 500 in hand, and a -100 debt block would
  -- stop a working captain on his first delivery. At the cap he must settle
  -- before the next cash order, and the platform's exposure stays bounded.
  v_cap := public.captain_cash_in_hand_cap();
  select coalesce(w.cash_in_hand, 0), w.balance
    into v_cash_now, v_balance_now
    from public.wallets w
   where w.user_id = v_captain;

  -- A plain comparison of what he already holds, NOT `+ due_amount`: adding the
  -- order's own cash would make every order larger than the cap impossible to
  -- deliver (a 2000 order at 50% is 1000 due, and no captain could ever take it).
  -- The bound is cap + one order's due, and a smaller cap means a tighter bound.
  -- The real gate is at accepting, which is the dispatch flow; this is the backstop
  -- for a captain who accepted while under the cap and then kept going.
  if coalesce(v_cash_now, 0) >= v_cap then
    return jsonb_build_object(
      'error', 'cash_cap_reached',
      'cash_in_hand', coalesce(v_cash_now, 0),
      'due_amount', v_order.due_amount,
      'cap', v_cap
    );
  end if;

  -- 20270235: what she was already paid when the order moved to `on_the_way` —
  -- the goods less her commission. It is reported back for the caller, and it is
  -- **not** credited here: the settle trigger has already put it in her wallet,
  -- and crediting `total` here paid her a second time for the same food plus the
  -- delivery fee and the service fee, which belong to the captain and the
  -- platform.
  v_kitchen_credit := v_order.subtotal - v_order.commission_amount;

  -- Whose wallet is credited. A kitchen with no linked owner has nowhere to put
  -- the money, and crediting the wrong account is worse than refusing: the cash
  -- stays with the captain and the operator is told.
  select m.user_id into v_kitchen_user
    from public.kitchen_members m
   where m.kitchen_id = v_order.kitchen_id
     and m.role = 'owner'
   order by m.created_at
   limit 1;

  if v_kitchen_user is null then
    return jsonb_build_object('error', 'kitchen_owner_not_linked');
  end if;

  insert into public.wallets (user_id, balance)
  values (v_captain, 0)
  on conflict (user_id) do nothing;

  insert into public.wallets (user_id, balance)
  values (v_kitchen_user, 0)
  on conflict (user_id) do nothing;

  -- The captain is holding the cash, so his wallet goes down by exactly that,
  -- and the amount joins what he is carrying until he hands it over.
  update public.wallets
     set balance = balance - v_order.due_amount,
         cash_in_hand = coalesce(cash_in_hand, 0) + v_order.due_amount,
         updated_at = now()
   where user_id = v_captain
   returning balance, cash_in_hand into v_captain_balance, v_cash_now;

  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_captain, 'adjustment', -v_order.due_amount, 'completed',
    'kitchen_order:' || v_order.id::text,
    'تحصيل كاش أكل بيتي #' || left(v_order.id::text, 8)
  );

  -- 20270235: no second credit to the kitchen. She was paid at `on_the_way`.

  -- 20270235: her balance is reported, not changed. She was paid at `on_the_way`.
  select coalesce(balance, 0) into v_kitchen_balance
    from public.wallets where user_id = v_kitchen_user;

  -- 20270236: the money is in, so the order is done. `delivered` means the food
  -- arrived; `closed` means nothing is owed on it any more, which is the state
  -- the cook's screen and her figures can stop looking at.
  update public.kitchen_orders
     set status = 'closed',
         cash_collected_at = now(),
         cash_collected_by = v_captain
   where id = v_order.id;

  return jsonb_build_object(
    'order_id', v_order.id,
    'due_amount', v_order.due_amount,
    'kitchen_credit', v_kitchen_credit,
    'kitchen_balance', v_kitchen_balance,
    'captain_balance', v_captain_balance,
    'warning', v_captain_balance <= public.captain_cash_warning_balance(),
    'block_at', v_block,
    'cash_in_hand', v_cash_now,
    'cash_cap', v_cap,
    'cash_warning', v_cash_now >= public.captain_cash_warning_level(),
    'idempotent', false
  );
end $function$;
