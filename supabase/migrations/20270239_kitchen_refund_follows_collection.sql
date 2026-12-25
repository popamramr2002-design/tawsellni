-- ═══════════════════════════════════════════════════════════════════════════
-- 20270239_kitchen_refund_follows_collection.sql — a refund cannot exceed what
-- was collected
-- ═══════════════════════════════════════════════════════════════════════════
-- `kitchen_cancel_order` refunded `paid_amount`, and `paid_amount` is a number
-- the order carries, not money the platform holds. On a cash order nothing was
-- ever taken — the deposit is not collected anywhere yet — so cancelling paid the
-- customer 20 out of nothing, and after acceptance it paid the cook 10 of the
-- same nothing.
--
-- The rule now: what is refunded is what the customer's own balance-moving debit
-- on this order actually took, capped at `paid_amount`. A wallet order that paid
-- its deposit refunds it; a cash order that paid nothing refunds nothing, and the
-- order records that. When the deposit's collection route is decided, only the
-- collection side changes: this side already follows the money.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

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
  v_accepted   boolean;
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
  v_accepted := v_order.status <> 'pending';

  if v_accepted then
    -- Half and half, and the customer's half takes the rounding: a 25 pound
    -- deposit pays 12.50 back and leaves 12.50 to the cook, never 12.49.
    v_customer := round(v_paid / 2.0, 2);
    v_cook := v_paid - v_customer;
  else
    v_customer := v_paid;
    v_cook := 0;
  end if;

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
      case when v_accepted
        then 'نصيبك من عربون اتلغى بعد قبول المطبخ'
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
