-- ═══════════════════════════════════════════════════════════════════════════
-- 20270323_admin_stop_kitchen_order_refunds_in_full.sql — an order that stops
-- because no captain took it gives the deposit back whole
-- ═══════════════════════════════════════════════════════════════════════════
-- His rule, item 88 of the agreement list: «الأوردر اللي يتوقف لأن مفيش كابتن:
-- العربون يرجع كامل أوتوماتيك».
--
-- Today an order in that state has no way out that returns money. 20270302
-- stopped both sweeps from cancelling (correctly: the order stays open and
-- visible to every captain), so the only way an order stops for want of a captain
-- is the operator stopping it — and the operator had no such button, and the one
-- cancel function that existed (`kitchen_cancel_order`, 20270239) refunds half
-- after the cook has accepted, which would charge the customer for a captain
-- nobody sent.
--
-- So this adds the missing move. `admin_stop_kitchen_order`:
--
--   * admin only, through `is_admin()`, the same gate every panel RPC uses;
--   * refuses an order that is already closed, so a double click cannot pay
--     twice;
--   * refunds **the money actually collected**, not `paid_amount`: the sum of the
--     customer's own balance-moving debits on this order, capped at
--     `paid_amount` — the rule 20270239 established. A cash order that prepaid
--     nothing refunds nothing and says so;
--   * refunds it **whole**, with no half to the cook: nobody in this story did
--     anything wrong, so nobody pays for it. The platform absorbs it, which is
--     what «يرجع كامل» means;
--   * closes the delivery request and its pending offers, so captains stop
--     seeing a trip for an order that no longer exists;
--   * tells the customer (money moved, and why) and the cook (her order is off,
--     no money on her), in their own words;
--   * returns the numbers it moved, so the panel can print what it did instead
--     of claiming success.
--
-- The alert that already exists (`notify_kitchen_orders_without_captain`,
-- 20270211) names this exact move as `cancel_and_refund`. This function is that
-- move, so the alert's promise and the panel's button now mean the same thing.
--
-- Nothing here runs on a schedule and nothing here is automatic on a timeout:
-- stopping an order stays the operator's decision, and only the refund is
-- automatic once he takes it.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.admin_stop_kitchen_order(
  p_order_id uuid,
  p_reason text default 'no_captain'
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $fn$
declare
  v_order  public.kitchen_orders%rowtype;
  v_paid   numeric(10, 2);
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_cook   uuid;
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into v_order from public.kitchen_orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;

  if v_order.status in ('delivered', 'cancelled', 'rejected') then
    return jsonb_build_object('error', 'invalid_transition', 'status', v_order.status);
  end if;

  -- What was collected, never what the order claims. Same rule as 20270239.
  select coalesce(sum(-t.amount), 0)
    into v_paid
    from public.transactions t
   where t.user_id = v_order.user_id
     and t.affects_balance
     and t.amount < 0
     and t.ref like 'kitchen_order:' || v_order.id::text || '%';

  v_paid := least(coalesce(v_paid, 0), coalesce(v_order.paid_amount, 0));

  if v_paid > 0 then
    insert into public.wallets (user_id, balance) values (v_order.user_id, 0)
    on conflict (user_id) do nothing;

    update public.wallets
       set balance = balance + v_paid, updated_at = now()
     where user_id = v_order.user_id;

    insert into public.transactions (user_id, type, amount, status, note, ref)
    values (
      v_order.user_id,
      'refund',
      v_paid,
      'completed',
      'العربون رجع كامل — الطلب وقف لأن مفيش كابتن قبله',
      'kitchen_order:' || v_order.id::text || ':refund_no_captain'
    );
  end if;

  update public.kitchen_orders
     set status = 'cancelled',
         cancelled_at = now(),
         cancel_reason = coalesce(v_reason, 'no_captain')
   where id = p_order_id;

  -- The delivery request this order created, and any captain still looking at it.
  if v_order.request_id is not null then
    update public.offers
       set status = 'rejected'
     where request_id = v_order.request_id
       and status = 'pending';

    update public.requests
       set status = 'cancelled',
           cancel_reason = coalesce(v_reason, 'no_captain'),
           updated_at = now()
     where id = v_order.request_id
       and status not in ('completed', 'cancelled');
  end if;

  -- The customer: money moved, and why.
  insert into public.notifications (user_id, title, body, payload)
  values (
    v_order.user_id,
    case when v_paid > 0 then 'طلبك اتلغى والعربون رجع كامل'
         else 'طلبك اتلغى' end,
    case when v_paid > 0
      then 'مفيش كابتن قبل الطلب، فإحنا لغيناه ورجّعنا العربون كامل على محفظتك.'
      else 'مفيش كابتن قبل الطلب، فإحنا لغيناه. مفيش فلوس اتخصمت منك.'
    end,
    jsonb_build_object(
      'kind', 'kitchen_order_stopped_no_captain',
      'kitchen_order_id', p_order_id,
      'refunded', v_paid
    )
  );

  -- Her: the order is off, and it is not her money.
  for v_cook in
    select user_id from public.kitchen_members where kitchen_id = v_order.kitchen_id
  loop
    insert into public.notifications (user_id, title, body, payload)
    values (
      v_cook,
      'طلب اتلغى لأن مفيش كابتن',
      'طلب #' || left(p_order_id::text, 6) || ' اتلغى لأن مفيش كابتن قبله. مفيش فلوس عليك.',
      jsonb_build_object(
        'kind', 'kitchen_order_stopped_no_captain_cook',
        'kitchen_order_id', p_order_id
      )
    );
  end loop;

  return jsonb_build_object(
    'order_id', p_order_id,
    'status', 'cancelled',
    'reason', coalesce(v_reason, 'no_captain'),
    'refunded_to_customer', v_paid
  );
end $fn$;

comment on function public.admin_stop_kitchen_order(uuid, text) is
  'Operator stops a kitchen order that no captain took: closes it, cancels its delivery request, and refunds the collected deposit in full. Returns refunded_to_customer so the panel prints the amount it moved.';

revoke all on function public.admin_stop_kitchen_order(uuid, text) from public, anon;
grant execute on function public.admin_stop_kitchen_order(uuid, text) to authenticated;
