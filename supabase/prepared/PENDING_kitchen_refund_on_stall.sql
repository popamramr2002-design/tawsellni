-- The deposit follows the reason the order ended, not how far it got.
--
-- `kitchen_cancel_order` split the deposit in half for every status except
-- `pending`, which meant an order the platform could not dispatch — our
-- failure, not the customer's and not the cook's — refunded half and paid the
-- cook for food nobody cooked. Two live orders (K-0039, K-0040, 20 pounds each)
-- are in exactly that state.
--
-- The rule now:
--   dispatch_stalled            full refund: the auction gave up.
--   accepted / preparing / dispatching / on_the_way
--                               half back, half to the cook: she accepted and
--                               the customer then cancelled.
--   pending                     full refund: nobody accepted.
--
-- A stall is only ever the platform's: the function is reached by the customer
-- or the operator, and neither of them can create `dispatch_stalled` — the
-- escalation sweep does. So the status alone decides, and `p_reason` stays a
-- record rather than a lever.

-- The split itself, as a function of the two things that decide it.
--
-- Extracted so the rule can be asserted without a customer, a wallet or an
-- auth session: five statuses in, five exact pairs out. `kitchen_cancel_order`
-- below is the only caller.
create or replace function public.kitchen_cancel_split(p_status text, p_paid numeric)
returns table (customer numeric, cook numeric)
language sql
immutable
as $$
  -- `dispatch_stalled` is deliberately absent from this list: the cook accepted
  -- in that state, but nothing was cooked and nobody is coming, so the deposit
  -- is not hers to keep.
  select
    case when p_status in ('accepted', 'preparing', 'dispatching', 'on_the_way')
         then round(coalesce(p_paid, 0) / 2.0, 2)
         else coalesce(p_paid, 0)
    end,
    case when p_status in ('accepted', 'preparing', 'dispatching', 'on_the_way')
         then coalesce(p_paid, 0) - round(coalesce(p_paid, 0) / 2.0, 2)
         else 0
    end;
$$;

comment on function public.kitchen_cancel_split(text, numeric) is
  'How a kitchen deposit is split when an order ends: half back to the customer and half to the cook when she had accepted and the customer cancelled, the whole deposit back when nobody accepted or when the platform failed to dispatch. p_status is kitchen_orders.status.';

revoke all on function public.kitchen_cancel_split(text, numeric) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.kitchen_cancel_order(p_order_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid        uuid := auth.uid();
  v_order      public.kitchen_orders%rowtype;
  v_paid       numeric(10, 2);
  v_customer   numeric(10, 2);
  v_cook       numeric(10, 2);
  v_cook_id    uuid;
  v_cook_cooked     boolean;
  v_platform_failed boolean;
begin
  if v_uid is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_order from public.kitchen_orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;

  -- The customer whose order it is, or the operator. The cook cancels through the
  -- operator's tools, not through the customer's button.
  if v_order.user_id <> v_uid and not public.is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  if v_order.status in ('delivered', 'cancelled', 'rejected') then
    return jsonb_build_object('error', 'invalid_transition', 'status', v_order.status);
  end if;

  -- 20270239: a refund can never exceed what was actually collected.
  -- `paid_amount` is what the order says was prepaid; what was *taken* is the
  -- customer's own balance-moving debit on this order. On a cash order nothing
  -- was ever taken, so the refund is zero — refunding the number on the order
  -- minted money the platform never received.
  select coalesce(sum(-t.amount), 0)
    into v_paid
    from public.transactions t
   where t.user_id = v_order.user_id
     and t.affects_balance
     and t.amount < 0
     and t.ref like 'kitchen_order:' || v_order.id::text || '%';

  v_paid := least(coalesce(v_paid, 0), coalesce(v_order.paid_amount, 0));

  -- Who the money belongs to depends on why the order ended, not on how far it
  -- got. `status <> 'pending'` answered "the cook had accepted" and "the
  -- platform could not find a captain" with the same yes, so a stalled order
  -- paid the cook for food nobody cooked while the customer lost half his
  -- deposit to our failure. Two orders are sitting in that state now.
  --
  --   dispatch_stalled            our own escalation gave up: nothing was
  --                               cooked and nobody is coming, so the deposit
  --                               goes back whole.
  --   accepted, preparing,
  --   dispatching, on_the_way     the cook took the order; a customer
  --                               cancellation then splits it, half back and
  --                               half to her for the food.
  --   pending                     nobody accepted: the deposit goes back whole.
  --
  -- `dispatching` is on the cook's side on purpose: she accepted and is
  -- waiting for a captain, so a customer who walks away then has cost her the
  -- food. `dispatch_stalled` is not: the auction ended with nobody assigned.
  v_cook_cooked := v_order.status in ('accepted', 'preparing', 'dispatching', 'on_the_way');
  v_platform_failed := v_order.status = 'dispatch_stalled';

  -- The rule lives in `kitchen_cancel_split`, so the five cases can be asserted
  -- without a wallet or an auth session (`supabase/kitchen_cancel_cases.sql`).
  select c.customer, c.cook into v_customer, v_cook
    from public.kitchen_cancel_split(v_order.status, v_paid) c;

  if v_customer > 0 then
    insert into public.wallets (user_id, balance) values (v_order.user_id, 0)
    on conflict (user_id) do nothing;
    update public.wallets set balance = balance + v_customer, updated_at = now()
     where user_id = v_order.user_id;

    insert into public.transactions (user_id, type, amount, status, note)
    values (
      v_order.user_id,
      'refund',
      v_customer,
      'completed',
      case
        when v_platform_failed then 'اترجّع كامل لأن المنصة ما لقتش كابتن للطلب'
        when v_cook_cooked then 'نصيبك من عربون اتلغى بعد قبول المطبخ'
        else 'اترجّع لأن المطبخ ما قبلش الطلب'
      end
    );
  end if;

  if v_cook > 0 then
    -- The cook's share goes to the kitchen's owner, and only when there is one:
    -- a kitchen with no member linked yet keeps the money on the platform rather
    -- than crediting nobody.
    select m.user_id into v_cook_id
      from public.kitchen_members m
     where m.kitchen_id = v_order.kitchen_id
     order by m.created_at
     limit 1;

    if v_cook_id is not null then
      insert into public.wallets (user_id, balance) values (v_cook_id, 0)
      on conflict (user_id) do nothing;
      update public.wallets set balance = balance + v_cook, updated_at = now()
       where user_id = v_cook_id;

      insert into public.transactions (user_id, type, amount, status, note)
      values (v_cook_id, 'kitchen_deposit_share', v_cook, 'completed',
              'نصيبك من عربون اتلغى بعد القبول');
    end if;
  end if;

  update public.kitchen_orders
     set status = 'cancelled',
         cancelled_at = now(),
         cancel_reason = nullif(btrim(coalesce(p_reason, '')), '')
   where id = p_order_id;

  return jsonb_build_object(
    'order_id', p_order_id,
    'status', 'cancelled',
    'deposit', v_paid,
    'refunded_to_customer', v_customer,
    'paid_to_cook', v_cook,
    'reason_recorded', coalesce(nullif(btrim(coalesce(p_reason, '')), ''), '')
  );
end $function$;
