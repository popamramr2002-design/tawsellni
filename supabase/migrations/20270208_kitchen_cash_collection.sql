-- ═══════════════════════════════════════════════════════════════════════════
-- 20270208_kitchen_cash_collection.sql — the captain collects the remainder, and
-- the money reaches her
-- ═══════════════════════════════════════════════════════════════════════════
-- `captain_collect_cod` cannot be pointed at a kitchen order: it reads
-- `public.shipments`, takes `cod_amount`, and debits the captain by the platform
-- FEE rather than by the cash he is holding — for a parcel the platform already
-- has the goods money. For a kitchen order the food money is hers, so the
-- arithmetic is different and it has to actually land in her wallet.
--
-- The rule, exactly:
--   * the captain presses «استلمت الكاش» and **his wallet is debited the full
--     amount he is holding** — `due_amount`, not a fee;
--   * **her wallet is credited `total − commission_amount`** in the same
--     transaction;
--   * the platform keeps the commission;
--   * a second press moves no money, because the order carries the moment the
--     cash was taken.
--
-- A 100 order at 10% commission, 50 paid online: customer −50 at checkout,
-- captain −50 at the door, kitchen +90, platform 10.
--
-- Only the captain the delivery is assigned to may call it, and only while the
-- order is out with him. Nothing here decides whether cash is allowed at all;
-- that is the owner's answer, and this function is what runs if he says yes.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

alter table public.kitchen_orders
  add column if not exists cash_collected_at timestamptz,
  add column if not exists cash_collected_by uuid references public.users(id) on delete set null;

-- ── The pressure on him to hand the money over ─────────────────────────────
-- Two thresholds, both admin rows: a warning at -50 and a block at -100 to
-- start. They are read, never hardcoded — the operator moves them without a
-- release, the same as every other number in this product. `captain_min_wallet_balance`
-- (0060) stays as it is: that one is the shipments floor, and a kitchen collection
-- is a different debt with a different limit.

insert into public.app_settings (key, value)
select 'captain_cash_warning_balance', to_jsonb(-50)
where not exists (select 1 from public.app_settings where key = 'captain_cash_warning_balance');

insert into public.app_settings (key, value)
select 'captain_cash_block_balance', to_jsonb(-100)
where not exists (select 1 from public.app_settings where key = 'captain_cash_block_balance');

create or replace function public.captain_cash_warning_balance()
returns numeric
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    (select (value #>> '{}')::numeric
       from public.app_settings
      where key = 'captain_cash_warning_balance'
        and jsonb_typeof(value) = 'number'),
    -50
  );
$$;

create or replace function public.captain_cash_block_balance()
returns numeric
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    (select (value #>> '{}')::numeric
       from public.app_settings
      where key = 'captain_cash_block_balance'
        and jsonb_typeof(value) = 'number'),
    -100
  );
$$;

revoke all on function public.captain_cash_warning_balance() from public, anon;
grant execute on function public.captain_cash_warning_balance() to authenticated;
revoke all on function public.captain_cash_block_balance() from public, anon;
grant execute on function public.captain_cash_block_balance() to authenticated;

-- ── The other ceiling: cash in his hand, not debt in his wallet ─────────────
-- A 1000 order means 500 in cash, which would blow a -100 block on the first
-- delivery and stop a working captain. So the gate on a cash order is a separate
-- number: how much cash he may be carrying at once, admin-set, 1000 to start.
-- The debt thresholds stay on the wallet; this one stays on the cash.

insert into public.app_settings (key, value)
select 'captain_cash_in_hand_cap', to_jsonb(2000)
where not exists (select 1 from public.app_settings where key = 'captain_cash_in_hand_cap');

-- The hour after which an unsettled captain stops taking cash orders. His day,
-- in the database's own timezone, and a row because it is a business number.
insert into public.app_settings (key, value)
select 'captain_cash_settle_hour', to_jsonb(22)
where not exists (select 1 from public.app_settings where key = 'captain_cash_settle_hour');

create or replace function public.captain_cash_settle_hour()
returns integer
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    (select (value #>> '{}')::int
       from public.app_settings
      where key = 'captain_cash_settle_hour'
        and jsonb_typeof(value) = 'number'),
    22
  );
$$;

revoke all on function public.captain_cash_settle_hour() from public, anon;
grant execute on function public.captain_cash_settle_hour() to authenticated;

create or replace function public.captain_cash_in_hand_cap()
returns numeric
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    (select (value #>> '{}')::numeric
       from public.app_settings
      where key = 'captain_cash_in_hand_cap'
        and jsonb_typeof(value) = 'number'),
    2000
  );
$$;

revoke all on function public.captain_cash_in_hand_cap() from public, anon;
grant execute on function public.captain_cash_in_hand_cap() to authenticated;

-- The warning is derived, not stored: 80% of the cap, computed here so it cannot
-- drift out of proportion with the number it belongs to. A second settings row
-- that has to be kept in step with the first is the two-rows-for-one-number fault
-- this codebase keeps removing.
create or replace function public.captain_cash_warning_level()
returns numeric
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select round(public.captain_cash_in_hand_cap() * 0.8, 2);
$$;

revoke all on function public.captain_cash_warning_level() from public, anon;
grant execute on function public.captain_cash_warning_level() to authenticated;

-- What he is carrying. Separate from `balance` on purpose: the wallet is a debt
-- and this is cash, and a single number cannot answer both questions.
alter table public.wallets
  add column if not exists cash_in_hand numeric(12, 2) not null default 0;

create or replace function public.captain_collect_kitchen_cash(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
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
      'kitchen_credit', v_order.total - v_order.commission_amount,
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

  -- What she is owed on this order: the whole order less the platform's
  -- commission. It does not depend on how the customer split the payment.
  v_kitchen_credit := v_order.total - v_order.commission_amount;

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

  -- And she is paid the order less the commission, in the same transaction.
  update public.wallets
     set balance = balance + v_kitchen_credit, updated_at = now()
   where user_id = v_kitchen_user
   returning balance into v_kitchen_balance;

  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_kitchen_user, 'adjustment', v_kitchen_credit, 'completed',
    'kitchen_order:' || v_order.id::text,
    'أكل بيتي #' || left(v_order.id::text, 8) || ' — بعد خصم عمولة المنصة'
  );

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
end $$;

revoke all on function public.captain_collect_kitchen_cash(uuid) from public, anon;
grant execute on function public.captain_collect_kitchen_cash(uuid) to authenticated;


-- ── Handing the money over ─────────────────────────────────────────────────
-- Without this the cap is a trap: at 1000 he could never take another cash order,
-- because nothing would ever lower the number. Settling credits his wallet (he is
-- paying down what the collection debited) and takes the same amount out of what
-- he is carrying. The operator confirms the cash; the function does the
-- arithmetic in one transaction.

create or replace function public.admin_settle_captain_cash(p_captain uuid, p_amount numeric)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_captain uuid := p_captain;
  v_holding numeric(12, 2);
  v_take    numeric(12, 2);
  v_balance numeric(12, 2);
begin
  -- The operator confirms the cash he received. A captain who can clear his own
  -- debt by pressing a button does not have a debt; he has a button.
  if not public.is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select coalesce(cash_in_hand, 0) into v_holding
    from public.wallets where user_id = v_captain for update;

  if v_holding is null or v_holding <= 0 then
    return jsonb_build_object('error', 'nothing_to_settle');
  end if;

  v_take := least(coalesce(p_amount, v_holding), v_holding);
  if v_take <= 0 then
    return jsonb_build_object('error', 'nothing_to_settle');
  end if;

  update public.wallets
     set balance = balance + v_take,
         cash_in_hand = cash_in_hand - v_take,
         updated_at = now()
   where user_id = v_captain
   returning balance into v_balance;

  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_captain, 'adjustment', v_take, 'completed',
    'cash_settlement:' || v_captain::text,
    'تسليم كاش المحفظة — تأكيد الإدارة'
  );

  return jsonb_build_object(
    'settled', v_take,
    'cash_in_hand', v_holding - v_take,
    'balance', v_balance
  );
end $$;

revoke all on function public.admin_settle_captain_cash(uuid, numeric) from public, anon;
grant execute on function public.admin_settle_captain_cash(uuid, numeric) to authenticated;


-- ── The gate on accepting, in one place ────────────────────────────────────
-- Three rules, and they are checked in this order because each one is stricter
-- than the last in a different way:
--
--   1. **Settle-now line**: at or above half the cap he settles before taking
--      another cash order. This is the one that actually keeps him moving — the
--      cap is the outer wall, the half is the nudge.
--   2. **Daily deadline**: past the settle hour with cash in hand, cash orders
--      lock until he settles. No cron job: the lock is computed, so it cannot be
--      missed by a scheduler that was down.
--   3. **Projected cash**: what he holds plus what he has already committed on
--      orders he accepted and has not collected yet, plus this order's cash, must
--      fit under the cap. The committed part is why a captain near the cap cannot
--      keep accepting small orders and shipping small amounts.
--
-- `due_amount` is frozen when the order is written at checkout, so the projection
-- cannot drift after he accepts.
create or replace function public.captain_can_take_cash_order(
  p_captain uuid,
  p_due numeric
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_cap        numeric(12, 2) := public.captain_cash_in_hand_cap();
  v_settle_now numeric(12, 2) := round(public.captain_cash_in_hand_cap() * 0.5, 2);
  v_hour       integer := public.captain_cash_settle_hour();
  v_holding    numeric(12, 2);
  v_committed  numeric(12, 2);
begin
  select coalesce(w.cash_in_hand, 0) into v_holding
    from public.wallets w where w.user_id = p_captain;

  select coalesce(sum(o.due_amount), 0) into v_committed
    from public.kitchen_orders o
    join public.trips t on t.request_id = o.request_id
   where t.captain_id = p_captain
     and o.cash_collected_at is null
     and o.due_amount > 0
     and o.status in ('dispatching', 'on_the_way', 'delivered');

  if coalesce(v_holding, 0) >= v_settle_now then
    return jsonb_build_object(
      'ok', false, 'reason', 'settle_first',
      'cash_in_hand', coalesce(v_holding, 0), 'settle_now_at', v_settle_now, 'cap', v_cap
    );
  end if;

  if extract(hour from now()) >= v_hour and coalesce(v_holding, 0) > 0 then
    return jsonb_build_object(
      'ok', false, 'reason', 'past_daily_deadline',
      'cash_in_hand', coalesce(v_holding, 0), 'settle_hour', v_hour
    );
  end if;

  if coalesce(v_holding, 0) + coalesce(v_committed, 0) + coalesce(p_due, 0) > v_cap then
    return jsonb_build_object(
      'ok', false, 'reason', 'over_cap',
      'cash_in_hand', coalesce(v_holding, 0), 'committed', coalesce(v_committed, 0),
      'due', coalesce(p_due, 0), 'cap', v_cap
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'cash_in_hand', coalesce(v_holding, 0),
    'committed', coalesce(v_committed, 0),
    'cap', v_cap, 'settle_now_at', v_settle_now
  );
end $$;

revoke all on function public.captain_can_take_cash_order(uuid, numeric) from public, anon;
grant execute on function public.captain_can_take_cash_order(uuid, numeric) to authenticated;
