-- ===========================================================================
-- 20270164_courier_cancel_and_return.sql — إلغاء المندوب، وإرجاع الشحنة للراسل
-- ===========================================================================
-- قاعدته (24 ديسمبر)، في ثلاث حالات:
--   1. قبل الاستلام: إلغاء عادي، الشحنة ترجع للقائمة فورًا.
--   2. بعد الاستلام ودفع القيمة: مش إلغاء، ده **إرجاع**: الشحنة ترجع للراسل،
--      والراسل يأكد الاستلام، وبعدها الطلب يرجع للقائمة تلقائيًا وقيمة الشحنة
--      ترجع للمندوب كاملة.
--   3. بعد الاستلام من غير دفع: الطلب يتقفل، والمندوب يتحاسب على قيمة الشحنة.
--
-- والشكل اللي طلبه: **مفيش زرار إرجاع منفصل للمندوب**. المندوب بيضغط إلغاء،
-- والبرنامج نفسه بيفتح الإرجاع وبيوقف الطلب لحد ما الراسل يأكد الاستلام. والراسل
-- كمان مالوش زرار زيادة: هو بس بيأكد الاستلام.
--
-- اللي الملف بيضيفه:
--   • جدول `shipment_return_requests` — طلب واحد مفتوح لكل شحنة (فهرس فريد
--     جزئي)، والكتابة فيه من الدوال بس (مفيش سياسة insert/update)، زي
--     `delivery_agent_profiles`.
--   • حالة `returning` على الشحنة، ومكانها في قيد `shipments_status_check`.
--   • `courier_cancel_shipment` — نقطة الدخول الوحيدة لإلغاء المندوب، وبتفرّع
--     على الحالات التلاتة.
--   • `sender_confirm_return` — تأكيد الراسل لاستلام الطرد الراجع؛ بعدها الشحنة
--     ترجع للقائمة وقيمة الشحنة ترجع للمندوب كاملة.
--
-- TODO(المالك): اتنين مال لسه مش محسومين، ومش بنخترعهم هنا:
--   1. مين بيدفع مصاريف رحلة الإرجاع (الراسل / المندوب / المنصة).
--   2. لو الراسل ما أكّدش ولا رفض، الشحنة بتفضل `returning` — مفيش مهلة تلقائية
--      لحد ما يتقال.
-- ===========================================================================

-- ── 0. الحالة الجديدة على الشحنة ──────────────────────────────────────────
alter table public.shipments
  drop constraint if exists shipments_status_check;
alter table public.shipments
  add constraint shipments_status_check
  check (status in (
    'pending', 'assigned', 'picked_up', 'in_transit', 'at_hub',
    'out_for_delivery', 'returning', 'delivered', 'cancelled'
  ));

-- ── 1. طلبات الإرجاع ──────────────────────────────────────────────────────
create table if not exists public.shipment_return_requests (
  id uuid primary key default gen_random_uuid(),
  shipment_id uuid not null references public.shipments (id) on delete cascade,
  requested_by uuid not null references public.users (id) on delete cascade,
  reason text,
  status text not null default 'pending'
    check (status in ('pending', 'confirmed', 'cancelled')),
  confirmed_at timestamptz,
  confirmed_by uuid references public.users (id),
  created_at timestamptz not null default now()
);

create index if not exists shipment_return_requests_shipment_idx
  on public.shipment_return_requests (shipment_id);

-- One open return per parcel: a second cancel while the first is waiting for the
-- sender is not a second request.
create unique index if not exists shipment_return_requests_one_open
  on public.shipment_return_requests (shipment_id)
  where status = 'pending';

alter table public.shipment_return_requests enable row level security;

drop policy if exists "return requests read own" on public.shipment_return_requests;
create policy "return requests read own" on public.shipment_return_requests
  for select to authenticated
  using (
    requested_by = auth.uid()
    or exists (
      select 1 from public.shipments s
       where s.id = shipment_id and s.rider_id = auth.uid()
    )
    or public.is_admin()
  );

-- No insert/update policy on purpose: the two functions below are the only way a
-- row is written, so the state machine cannot be walked around from a client.

-- ── 2. إلغاء المندوب ──────────────────────────────────────────────────────
create or replace function public.courier_cancel_shipment(
  p_shipment_id uuid,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_shipment public.shipments%rowtype;
  v_paid boolean;
  v_balance numeric(12,2);
  v_refund numeric(10,2) := 0;
begin
  if v_uid is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_uid
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  if v_shipment.status = 'returning' then
    return jsonb_build_object('error', 'return_already_open');
  end if;

  -- Did the courier settle this parcel from his own wallet?
  v_paid := v_shipment.payment_status = 'paid_to_platform'
            and v_shipment.payment_channel = 'wallet';

  -- ---- case 1: not in his hands yet — straight back to the pool ----------
  if v_shipment.status in ('pending', 'assigned') then
    if v_paid then
      v_refund := v_shipment.price;

      insert into public.wallets (user_id, balance)
      values (v_uid, 0)
      on conflict (user_id) do nothing;

      update public.wallets
      set balance = balance + v_refund, updated_at = now()
      where user_id = v_uid;

      insert into public.transactions (user_id, type, amount, status, ref, note)
      values (
        v_uid, 'refund', v_refund, 'completed', v_shipment.id::text,
        'استرداد قيمة شحنة #' || left(v_shipment.id::text, 8) || ' بعد إلغاء الإسناد'
      );
    end if;

    update public.shipments set
      carrier_id = null,
      status = 'pending',
      assigned_at = null,
      payment_deadline = null,
      cancel_reason = null,
      payment_status = case when v_paid then 'pending' else payment_status end,
      payment_channel = case when v_paid then null else payment_channel end
    where id = v_shipment.id;

    insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
    values (v_shipment.id, 'أعاد المندوب الطلب للقائمة', 'pending', now());

    select balance into v_balance from public.wallets where user_id = v_uid;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'mode', 'released',
      'status', 'pending',
      'refunded', v_refund,
      'wallet_balance', v_balance
    );
  end if;

  -- ---- case 2: in his hands and paid — a return the sender confirms ------
  if v_paid then
    insert into public.shipment_return_requests (shipment_id, requested_by, reason)
    values (v_shipment.id, v_uid, p_reason);

    update public.shipments set
      status = 'returning',
      cancel_reason = coalesce(p_reason, 'return_to_sender')
    where id = v_shipment.id;

    insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
    values (v_shipment.id, 'راجع للراسل', 'returning', now());

    insert into public.notifications (user_id, title, body, payload)
    values (
      v_shipment.rider_id,
      'المندوب بيرجّع الشحنة',
      'المندوب بيرجّع شحنة #' || left(v_shipment.id::text, 8) || ' إليك. أكّد استلامها عشان ترجع للقائمة.',
      jsonb_build_object('kind', 'shipment_return_requested', 'shipment_id', v_shipment.id)
    );

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'mode', 'return',
      'status', 'returning',
      'refunded', 0
    );
  end if;

  -- ---- case 3: in his hands and unpaid — closes, and he owes the value ---
  insert into public.wallets (user_id, balance)
  values (v_uid, 0)
  on conflict (user_id) do nothing;

  update public.wallets
  set balance = balance - v_shipment.price, updated_at = now()
  where user_id = v_uid
  returning balance into v_balance;

  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_uid, 'adjustment', -v_shipment.price, 'completed', v_shipment.id::text,
    'قيمة شحنة #' || left(v_shipment.id::text, 8) || ' أُغلقت بعد الاستلام'
  );

  update public.shipments set
    status = 'cancelled',
    payment_deadline = null,
    cancel_reason = coalesce(p_reason, 'closed_after_pickup')
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'أُغلقت بعد الاستلام', 'cancelled', now());

  insert into public.notifications (user_id, title, body, payload)
  values (
    v_shipment.rider_id,
    'تم إغلاق الشحنة',
    'شحنة #' || left(v_shipment.id::text, 8) || ' اتقفلت بعد استلامها.',
    jsonb_build_object('kind', 'shipment_closed_after_pickup', 'shipment_id', v_shipment.id)
  );

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'mode', 'charged',
    'status', 'cancelled',
    'charged', v_shipment.price,
    'wallet_balance', v_balance
  );
end $$;

comment on function public.courier_cancel_shipment(uuid, text) is
  'إلغاء المندوب: قبل الاستلام يرجع الطلب للقائمة (ويسترد لو دفع)، وبعد الاستلام والدفع يفتح إرجاعًا للراسل، وبعد الاستلام بدون دفع يقفل الطلب ويحاسبه على قيمته.';

-- ── 3. تأكيد الراسل لاستلام الطرد الراجع ──────────────────────────────────
create or replace function public.sender_confirm_return(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_shipment public.shipments%rowtype;
  v_balance numeric(12,2);
begin
  if v_uid is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and rider_id = v_uid
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  if v_shipment.status <> 'returning' then
    return jsonb_build_object('error', 'not_returning');
  end if;

  -- His rule: the courier's paid amount comes back in full, and only once the
  -- sender has the parcel in his hands.
  if v_shipment.carrier_id is not null
     and v_shipment.payment_status = 'paid_to_platform'
     and v_shipment.payment_channel = 'wallet' then
    update public.wallets
    set balance = balance + v_shipment.price, updated_at = now()
    where user_id = v_shipment.carrier_id;

    insert into public.transactions (user_id, type, amount, status, ref, note)
    values (
      v_shipment.carrier_id, 'refund', v_shipment.price, 'completed',
      v_shipment.id::text,
      'استرداد قيمة شحنة #' || left(v_shipment.id::text, 8) || ' بعد رجوعها للراسل'
    );
  end if;

  update public.shipment_return_requests
  set status = 'confirmed', confirmed_at = now(), confirmed_by = v_uid
  where shipment_id = v_shipment.id and status = 'pending';

  -- Back to the pool: the parcel is with the sender again and still needs a
  -- courier.
  update public.shipments set
    carrier_id = null,
    status = 'pending',
    assigned_at = null,
    payment_deadline = null,
    cancel_reason = null,
    payment_status = 'pending',
    payment_channel = null
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'رجع للراسل ونزل للقائمة', 'pending', now());

  if v_shipment.carrier_id is not null then
    insert into public.notifications (user_id, title, body, payload)
    values (
      v_shipment.carrier_id,
      'الراسل استلم الشحنة الراجعة',
      'شحنة #' || left(v_shipment.id::text, 8) || ' رجعت للراسل ونزلت للقائمة تاني، وقيمتها رجعت لمحفظتك.',
      jsonb_build_object('kind', 'shipment_return_confirmed', 'shipment_id', v_shipment.id)
    );
  end if;

  select balance into v_balance
  from public.wallets where user_id = v_shipment.carrier_id;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'pending',
    'refunded', case when v_shipment.payment_status = 'paid_to_platform' then v_shipment.price else 0 end,
    'wallet_balance', v_balance
  );
end $$;

comment on function public.sender_confirm_return(uuid) is
  'الراسل يأكد استلام الطرد الراجع؛ الشحنة ترجع للقائمة وقيمة الشحنة ترجع للمندوب كاملة.';

revoke all on function public.courier_cancel_shipment(uuid, text) from public;
revoke all on function public.courier_cancel_shipment(uuid, text) from anon;
grant execute on function public.courier_cancel_shipment(uuid, text) to authenticated;

revoke all on function public.sender_confirm_return(uuid) from public;
revoke all on function public.sender_confirm_return(uuid) from anon;
grant execute on function public.sender_confirm_return(uuid) to authenticated;
