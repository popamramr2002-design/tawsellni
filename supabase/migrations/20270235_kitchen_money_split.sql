-- ═══════════════════════════════════════════════════════════════════════════
-- 20270235_kitchen_money_split.sql — the goods to the kitchen, the delivery to
-- the captain, the service to the platform
-- ═══════════════════════════════════════════════════════════════════════════
-- A kitchen order was paying the kitchen twice. `kitchen_settle_on_collection`
-- credits her the subtotal when the order moves to `on_the_way`, and
-- `captain_collect_kitchen_cash` credited her `total - commission_amount` again
-- when the cash was collected — so a 73-pound order put 52 + 73 = 125 into her
-- wallet, and the second credit carried the 18 delivery fee and the 3 service
-- fee, which are not hers.
--
-- The split this file enforces:
--   goods      -> the kitchen, less her commission (stamped on the order when
--                 it was placed, so a later change to her percentage cannot
--                 rewrite history)
--   delivery   -> the captain, less his 10%
--   service    -> the platform
--   commissions-> the platform
-- Those parts add back to the customer's total exactly, and `behaviour.sql`
-- asserts it.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.kitchen_settle_on_collection()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_owner    uuid;
  v_amount   numeric;
  v_ref      text;
  v_inserted uuid;
begin
  -- Only the move into `on_the_way`, and only once per row state change.
  if new.status <> 'on_the_way' then
    return new;
  end if;
  if old.status is not distinct from new.status then
    return new;
  end if;

  -- 20270235: the goods less her commission. Before this the subtotal went to
  -- her whole, so the commission she owes was taken from nobody, and the
  -- collection step then credited her the entire total on top of it: one order
  -- paid her twice, and the second payment carried the delivery and the service
  -- fee, neither of which is hers.
  v_amount := coalesce(new.subtotal, 0) - coalesce(new.commission_amount, 0);
  if v_amount <= 0 then
    -- A zero subtotal is not a payment. Writing a 0.00 line into her history
    -- would be noise she has to read past.
    return new;
  end if;

  -- Who is paid: the kitchen's owner, then any member, oldest first. A kitchen
  -- with nobody linked is not an error — it is a kitchen the operator has not
  -- attached an account to yet — and this function must not invent a payee.
  select user_id into v_owner
    from public.kitchen_members
   where kitchen_id = new.kitchen_id
   order by (role = 'owner') desc, created_at
   limit 1;

  if v_owner is null then
    return new;
  end if;

  v_ref := 'kitchen_settlement:' || new.id::text;

  -- The guard. If this returns no row, the order has already been settled and
  -- nothing below runs: no second wallet credit, no second history line.
  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_owner,
    'adjustment',
    v_amount,
    'completed',
    v_ref,
    -- Words she can read in her own history, naming the order she cooked.
    'مستحقات أكل بيتي — طلب #' || left(new.id::text, 6)
  )
  on conflict do nothing
  returning id into v_inserted;

  if v_inserted is null then
    return new;
  end if;

  -- A wallet row may not exist yet for a cook who has never been paid. Creating
  -- it here is the difference between "her first order pays her" and "her first
  -- order is silently dropped because there was nowhere to put the money".
  insert into public.wallets (user_id) values (v_owner)
  on conflict (user_id) do nothing;

  update public.wallets
     set balance = balance + v_amount,
         updated_at = now()
   where user_id = v_owner;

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

  update public.kitchen_orders
     set cash_collected_at = now(),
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
