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

  -- He is already past the block threshold: settle first. The debt is what makes
  -- him hand the money over, and a man who can keep collecting while his balance
  -- sinks has no reason to.
  v_block := public.captain_cash_block_balance();
  select balance into v_balance_now from public.wallets where user_id = v_captain;
  if v_balance_now is not null and v_balance_now <= v_block then
    return jsonb_build_object(
      'error', 'settle_first',
      'balance', v_balance_now,
      'block_at', v_block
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

  -- The captain is holding the cash, so his wallet goes down by exactly that.
  update public.wallets
     set balance = balance - v_order.due_amount, updated_at = now()
   where user_id = v_captain
   returning balance into v_captain_balance;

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
    'idempotent', false
  );
end $$;

revoke all on function public.captain_collect_kitchen_cash(uuid) from public, anon;
grant execute on function public.captain_collect_kitchen_cash(uuid) to authenticated;
