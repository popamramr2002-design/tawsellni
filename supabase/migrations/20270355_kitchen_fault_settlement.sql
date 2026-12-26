-- 20270355_kitchen_fault_settlement.sql — the cause decides who pays
--
-- Items 89, 90, 91, 92 and 93 of the agreement list, as one rule. His words,
-- 12:14 on 26 Dec: «العميل اللى يرفض يستلم أو ميردش على حسب سبب الرفض لو السبب
-- من المندوب يتحمل المندوب السبب لو السبب تعنت العميل يتحمل العميل السبب لو
-- السبب مشكلة فى الاكل يتحمل المطبخ السبب» — and his one-line version of it:
-- «الغلط هو اللي يحدد مين يدفع».
--
-- So the money on a failed order is held, and it stays held until an admin names
-- the cause. The cause picks the party that bears; nothing else does, and there
-- is no fixed split anywhere in this file.
--
-- What "the money" is: the customer's total (food + delivery fee + service fee,
-- less any discount) and, separately, what was actually collected — the same
-- `affects_balance` sum `admin_stop_kitchen_order` (20270323) already trusts.
-- Nothing is ever refunded beyond what was collected.
--
-- The four causes and what each one does:
--
--   courier  · he bears the order's value; the customer is refunded everything
--              collected; the kitchen is paid its food price net of commission;
--              the courier gets no delivery fee — he broke the trip, so the fee
--              that pays for it is not his (that is 91 and 92 together).
--   kitchen  · the kitchen bears; the customer is refunded everything including
--              the delivery fee; the courier is paid his fee because he drove;
--              no commission is taken, because the kitchen is the party charged.
--   customer · he refused the delivery, so he bears the order: nothing comes
--              back to him and the food stays with him; the kitchen is paid its
--              price net of commission because it cooked; the courier is paid
--              his fee because he drove.
--   none     · nobody did anything wrong; the platform absorbs it and the
--              customer is refunded in full. This is 88's shape, reached from
--              the same function.
--
-- The commission follows the money and is kept only when the kitchen is paid.
-- The delivery fee follows the courier's work, not the order's outcome.
--
-- The reason and the amount can never separate: both are written in one row
-- (`kitchen_order_faults`) and the order's `cancel_reason` is written from the
-- same cause in the same transaction, so the card that says «الغلط من …» and the
-- line that says how much moved are always the same decision.
--
-- Nothing here runs on its own. Reporting a failure creates the hold; only
-- `admin_settle_kitchen_order` releases it, and only an admin can call it.

create table if not exists public.kitchen_order_faults (
  order_id uuid primary key references public.kitchen_orders(id) on delete cascade,
  cause text not null default 'undecided'
    check (cause in ('undecided', 'courier', 'kitchen', 'customer', 'none')),
  status text not null default 'held'
    check (status in ('held', 'settled')),
  reported_by uuid references public.users(id),
  reported_at timestamptz not null default now(),
  note text,
  decided_by uuid references public.users(id),
  decided_at timestamptz,
  settled_at timestamptz,
  customer_total numeric(10, 2) not null default 0,
  collected numeric(10, 2) not null default 0,
  charged_party text
    check (charged_party in ('courier', 'kitchen', 'customer', 'platform')),
  charged_amount numeric(10, 2) not null default 0,
  refunded_to_customer numeric(10, 2) not null default 0,
  paid_to_kitchen numeric(10, 2) not null default 0,
  paid_to_courier numeric(10, 2) not null default 0,
  commission_kept numeric(10, 2) not null default 0
);

create index if not exists kitchen_order_faults_held_idx
  on public.kitchen_order_faults (status, reported_at);

alter table public.kitchen_order_faults enable row level security;

drop policy if exists "faults: parties read" on public.kitchen_order_faults;
create policy "faults: parties read" on public.kitchen_order_faults
  as permissive for select
  using (
    is_admin()
    or exists (
      select 1 from public.kitchen_orders o
       where o.id = order_id and o.user_id = auth.uid()
    )
    or exists (
      select 1
        from public.kitchen_orders o
        join public.kitchen_members m on m.kitchen_id = o.kitchen_id
       where o.id = order_id and m.user_id = auth.uid()
    )
  );

-- ── the hold ────────────────────────────────────────────────────────────────
create or replace function public.kitchen_order_report_failure(
  p_order_id uuid,
  p_note text default null
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $fn$
declare
  v_order public.kitchen_orders%rowtype;
  v_party boolean;
begin
  select * into v_order from public.kitchen_orders where id = p_order_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;

  v_party := v_order.user_id = auth.uid()
    or exists (
      select 1 from public.kitchen_members m
       where m.kitchen_id = v_order.kitchen_id and m.user_id = auth.uid()
    );

  if not v_party and not is_admin() then
    raise exception 'not_a_party' using errcode = '42501';
  end if;

  insert into public.kitchen_order_faults (order_id, reported_by, note)
  values (p_order_id, auth.uid(), nullif(btrim(coalesce(p_note, '')), ''))
  on conflict (order_id) do update
     set note = coalesce(excluded.note, public.kitchen_order_faults.note)
   where public.kitchen_order_faults.status = 'held';

  insert into public.notifications (user_id, title, body, payload)
  select u.id,
         'طلب محتاج تدخل',
         'طلب #' || left(p_order_id::text, 6) || ' فيه مشكلة والفلوس متوقفة لحد ما يتحدد السبب.',
         jsonb_build_object('kind', 'kitchen_order_held', 'kitchen_order_id', p_order_id)
    from public.users u
   where u.role = 'admin';

  return jsonb_build_object('order_id', p_order_id, 'status', 'held');
end $fn$;

comment on function public.kitchen_order_report_failure(uuid, text) is
  'Puts the money on hold and tells the admins. Moves nothing; only admin_settle_kitchen_order releases it.';

-- ── the settlement ──────────────────────────────────────────────────────────
create or replace function public.admin_settle_kitchen_order(
  p_order_id uuid,
  p_cause text,
  p_note text default null
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $fn$
declare
  v_order      public.kitchen_orders%rowtype;
  v_fault      public.kitchen_order_faults%rowtype;
  v_cause      text := lower(btrim(coalesce(p_cause, '')));
  v_collected  numeric(10, 2);
  v_total      numeric(10, 2);
  v_food_net   numeric(10, 2);
  v_fee        numeric(10, 2);
  v_courier    uuid;
  v_charged    text;
  v_refund     numeric(10, 2) := 0;
  v_kitchen    numeric(10, 2) := 0;
  v_courier_amt numeric(10, 2) := 0;
  v_commission numeric(10, 2) := 0;
  v_charge_amt numeric(10, 2) := 0;
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  if v_cause not in ('courier', 'kitchen', 'customer', 'none') then
    raise exception 'unknown_cause';
  end if;

  select * into v_order from public.kitchen_orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;

  select * into v_fault from public.kitchen_order_faults
   where order_id = p_order_id for update;
  if not found then
    -- Nothing is held, so there is nothing to release: the hold is the default
    -- state of a disputed order, not a step someone can skip past.
    raise exception 'not_held';
  end if;
  if v_fault.status = 'settled' then
    raise exception 'already_settled';
  end if;

  -- The courier on this order: the captain who took its delivery request.
  select o.captain_id into v_courier
    from public.offers o
   where o.request_id = v_order.request_id
     and o.status = 'accepted'
   order by o.created_at desc
   limit 1;

  select coalesce(sum(-t.amount), 0)
    into v_collected
    from public.transactions t
   where t.user_id = v_order.user_id
     and t.affects_balance
     and t.amount < 0
     and t.ref like 'kitchen_order:' || v_order.id::text || '%';
  v_collected := least(coalesce(v_collected, 0), coalesce(v_order.paid_amount, 0));

  v_total    := coalesce(v_order.total, 0);
  v_fee      := coalesce(v_order.delivery_fee, 0);
  v_food_net := greatest(0, coalesce(v_order.subtotal, 0) - coalesce(v_order.commission_amount, 0));

  if v_cause = 'courier' then
    if v_courier is null then
      raise exception 'no_courier_on_order';
    end if;
    v_charged    := 'courier';
    v_charge_amt := v_total;
    v_refund     := v_collected;
    v_kitchen    := v_food_net;
    v_courier_amt := 0;
    v_commission := coalesce(v_order.commission_amount, 0);
  elsif v_cause = 'kitchen' then
    v_charged    := 'kitchen';
    v_charge_amt := v_total;
    v_refund     := v_collected;
    v_kitchen    := 0;
    v_courier_amt := v_fee;
    v_commission := 0;
  elsif v_cause = 'customer' then
    v_charged    := 'customer';
    v_charge_amt := v_total;
    v_refund     := 0;
    v_kitchen    := v_food_net;
    v_courier_amt := v_fee;
    v_commission := coalesce(v_order.commission_amount, 0);
  else
    v_charged    := 'platform';
    v_charge_amt := 0;
    v_refund     := v_collected;
    v_kitchen    := v_food_net;
    v_courier_amt := v_fee;
    v_commission := coalesce(v_order.commission_amount, 0);
  end if;

  -- The customer.
  if v_refund > 0 then
    insert into public.wallets (user_id, balance) values (v_order.user_id, 0)
    on conflict (user_id) do nothing;
    update public.wallets set balance = balance + v_refund, updated_at = now()
     where user_id = v_order.user_id;
    insert into public.transactions (user_id, type, amount, status, note, ref)
    values (v_order.user_id, 'refund', v_refund, 'completed',
            'فلوس رجعت — الغلط مش منك', 'kitchen_order:' || v_order.id::text || ':refund_fault');
  end if;

  -- The kitchen, net of commission, only when the kitchen is not the party
  -- charged.
  if v_kitchen > 0 then
    insert into public.wallets (user_id, balance)
    select m.user_id, 0 from public.kitchen_members m
     where m.kitchen_id = v_order.kitchen_id
    on conflict (user_id) do nothing;

    update public.wallets w
       set balance = w.balance + v_kitchen, updated_at = now()
      from public.kitchen_members m
     where m.kitchen_id = v_order.kitchen_id and m.user_id = w.user_id;

    insert into public.transactions (user_id, type, amount, status, note, ref)
    select m.user_id, 'trip_earning', v_kitchen, 'completed',
           'حساب الأكل بعد العمولة — الطلب اتقفل بسبب مش منك',
           'kitchen_order:' || v_order.id::text || ':kitchen_net'
      from public.kitchen_members m
     where m.kitchen_id = v_order.kitchen_id;
  end if;

  -- The courier's fee, or his charge. One ledger, two directions.
  if v_courier is not null and v_courier_amt > 0 then
    insert into public.wallets (user_id, balance) values (v_courier, 0)
    on conflict (user_id) do nothing;
    update public.wallets set balance = balance + v_courier_amt, updated_at = now()
     where user_id = v_courier;
    insert into public.transactions (user_id, type, amount, status, note, ref)
    values (v_courier, 'trip_earning', v_courier_amt, 'completed',
            'أجرة التوصيل — الطلب اتقفل والغلط مش منك',
            'kitchen_order:' || v_order.id::text || ':courier_fee');
  end if;

  if v_charged = 'courier' and v_courier is not null and v_charge_amt > 0 then
    insert into public.wallets (user_id, balance) values (v_courier, 0)
    on conflict (user_id) do nothing;
    update public.wallets set balance = balance - v_charge_amt, updated_at = now()
     where user_id = v_courier;
    insert into public.transactions (user_id, type, amount, status, note, ref)
    values (v_courier, 'adjustment', -v_charge_amt, 'completed',
            'قيمة الطلب — الغلط كان من التوصيل',
            'kitchen_order:' || v_order.id::text || ':courier_charge');
  end if;

  -- The order itself: closed, with the cause written where the card reads it.
  update public.kitchen_orders
     set status = 'cancelled',
         cancelled_at = now(),
         cancel_reason = case v_cause
                           when 'courier'  then 'fault_courier'
                           when 'kitchen'  then 'fault_kitchen'
                           when 'customer' then 'fault_customer'
                           else 'fault_none'
                         end
   where id = p_order_id;

  if v_order.request_id is not null then
    update public.offers set status = 'rejected'
     where request_id = v_order.request_id and status = 'pending';
    update public.requests
       set status = 'cancelled', cancel_reason = 'fault_' || v_cause, updated_at = now()
     where id = v_order.request_id
       and status not in ('completed', 'cancelled');
  end if;

  update public.kitchen_order_faults
     set cause = v_cause,
         status = 'settled',
         decided_by = auth.uid(),
         decided_at = now(),
         settled_at = now(),
         note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), note),
         customer_total = v_total,
         collected = v_collected,
         charged_party = v_charged,
         charged_amount = v_charge_amt,
         refunded_to_customer = v_refund,
         paid_to_kitchen = v_kitchen,
         paid_to_courier = v_courier_amt,
         commission_kept = v_commission
   where order_id = p_order_id;

  -- The customer hears the cause and the amount in one message, because they
  -- are one decision.
  insert into public.notifications (user_id, title, body, payload)
  values (
    v_order.user_id,
    case when v_refund > 0 then 'طلبك اتقفل ورجع لك مبلغ' else 'طلبك اتقفل' end,
    case v_cause
      when 'customer' then 'الطلب اتقفل لأن الاستلام اترفض. المبلغ اللي دفعته مش راجع، والأكل فضل معاك.'
      when 'kitchen'  then 'الطلب اتقفل لأن المشكلة كانت في الأكل. رجع لك ' || v_refund || ' ج على محفظتك.'
      when 'courier'  then 'الطلب اتقفل لأن المشكلة كانت من التوصيل. رجع لك ' || v_refund || ' ج على محفظتك.'
      else                 'الطلب اتقفل ومحدش كان غلطان. رجع لك ' || v_refund || ' ج على محفظتك.'
    end,
    jsonb_build_object(
      'kind', 'kitchen_order_settled',
      'kitchen_order_id', p_order_id,
      'cause', v_cause,
      'refunded', v_refund
    )
  );

  return jsonb_build_object(
    'order_id', p_order_id,
    'cause', v_cause,
    'charged_party', v_charged,
    'charged_amount', v_charge_amt,
    'refunded_to_customer', v_refund,
    'paid_to_kitchen', v_kitchen,
    'paid_to_courier', v_courier_amt,
    'commission_kept', v_commission
  );
end $fn$;

comment on function public.admin_settle_kitchen_order(uuid, text, text) is
  'Admin names the cause of a failed kitchen order and the money moves once: courier/kitchen/customer/none, with the refund, the kitchen net, the courier fee and the commission written in the same row as the cause.';

revoke all on function public.kitchen_order_report_failure(uuid, text) from public, anon;
revoke all on function public.admin_settle_kitchen_order(uuid, text, text) from public, anon;
grant execute on function public.kitchen_order_report_failure(uuid, text) to authenticated;
grant execute on function public.admin_settle_kitchen_order(uuid, text, text) to authenticated;
