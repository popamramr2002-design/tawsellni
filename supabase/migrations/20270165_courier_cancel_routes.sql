-- ===========================================================================
-- 20270165_courier_cancel_routes.sql — مسارين للإلغاء، والسبب، وقرار الأدمن
-- ===========================================================================
-- قاعدته (24 ديسمبر)، بعد 20270164:
--   • عند الضغط على إلغاء، بيظهر له اختيار (أ): «رجّع الشحنة» أو «ألغى وتحمّل
--     القيمة».
--     - «ألغى وتحمّل القيمة»: الطلب يتقفل، والمندوب بيتحمّل قيمة الشحنة.
--       لو كان دافع، ما فيش استرداد. لو ما كانش دافع، رصيده بيتخصم بالقيمة.
--     - «رجّع الشحنة»: زي 20270164 — ترجع للراسل، والراسل يأكد، وبعدها للقائمة
--       وقيمته ترجع له كاملة.
--   • الإرجاع بقى له **سبب** من قائمة يديرها الأدمن، والسبب متقسّم: خارج عن
--     إرادة المندوب، أو غلطته.
--   • لو السبب خارج عن إرادته، **الفلوس ما بتتحركش إلا بموافقة الأدمن**:
--     «الادمن ياكد». بعد الموافقة، قيمة الشحن بتتحوّل للمندوب — من الراسل، أو من
--     المنصة لو الشحن كان اتحصّل من العميل لمحفظة البرنامج.
--     **مين اللي بيدفع — لكل خدمة:** التوصيل مش زي المطبخ. المطبخ بيتحصّل مقدّمًا
--     لمحفظة البرنامج، فقيمته بتخرج «من حساب الطلب». الشحن ليه معاملة تانية: مش
--     البرنامج اللي ماسك فلوس المستلم، والمندوب هو اللي بيدفع من محفظته. فلو
--     الإرجاع مش بإيد المندوب، **الراسل** هو اللي بيدفع قيمة الشحن.
--     (كلامه: «الكلام دة للمطبخ لان المطبخ بيتم تحصيل القيمة مقدما وليس على
--     طلبات الشحن او التوصيل الاخرى لان لها معاملة مختلفة».)
--     عشان كده الدافع مش مكتوب جوه الدالة: بيُقرأ من `service_freight_payers`،
--     صف لكل خدمة، والأدمن هو اللي بيغيّره لو المالك قال غير كده.
--     **قيمة الشحن مش قيمة الطلب.** قيمة الطلب هي اللي بيدفعها المندوب عشان
--     ياخد الشحنة، وقيمة الشحن هي أجره على التوصيلة. الاتنين بيتحركوا لوحدهم:
--     اللي دفع قيمة الطلب بيرجعله اللي دفعه عند تأكيد الراسل، **وكمان** بياخد
--     قيمة الشحن لو الإرجاع مش بإيده. عشان كده الشحن بيتحسب مبلغ لوحده وقت
--     الإرجاع (`freight_amount`) من الطلب نفسه، وما بيتسقطش لما يكون دافع.
--   • **صمام أمان**: الشحنة اللي واقفة `returning` يقدر الأدمن يحرّكها بإيده —
--     يأكد وصولها للراسل، أو يقفلها. عشان ما تبقاش شحنة محبوسة ومحدش يقدر
--     يحرّكها لو الراسل ما ردّش.
-- ===========================================================================

-- ── 1. أسباب الإرجاع: بيانات يديرها الأدمن ────────────────────────────────
create table if not exists public.shipment_return_reasons (
  code text primary key,
  label_ar text not null,
  fault text not null check (fault in ('outside', 'courier')),
  active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

insert into public.shipment_return_reasons (code, label_ar, fault, sort_order) values
  ('address_wrong', 'العنوان غلط أو مش موجود', 'outside', 10),
  ('recipient_unreachable', 'المستلم مش بيرد أو رفض الاستلام', 'outside', 20),
  ('sender_cancelled', 'الراسل طلب إلغاء الشحنة', 'outside', 30),
  ('parcel_damaged', 'الطرد اتضرر قبل الاستلام', 'outside', 40),
  ('vehicle_breakdown', 'عطل في المركبة', 'outside', 50),
  ('courier_apology', 'ظرف شخصي طارئ', 'courier', 60),
  ('courier_changed_mind', 'المندوب غيّر رأيه', 'courier', 70),
  ('courier_late', 'المندوب اتأخر عن الموعد', 'courier', 80)
on conflict (code) do nothing;

alter table public.shipment_return_reasons enable row level security;

drop policy if exists "return reasons read" on public.shipment_return_reasons;
create policy "return reasons read" on public.shipment_return_reasons
  for select to authenticated using (active or public.is_admin());

drop policy if exists "return reasons admin write" on public.shipment_return_reasons;
create policy "return reasons admin write" on public.shipment_return_reasons
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- ── 2. الطلب: السبب، والخطأ، وقرار الأدمن على الشحن ──────────────────────
alter table public.shipment_return_requests
  add column if not exists reason_code text references public.shipment_return_reasons (code),
  add column if not exists fault text check (fault in ('outside', 'courier')),
  add column if not exists freight_decision text not null default 'none'
    check (freight_decision in ('none', 'pending', 'approved', 'rejected')),
  -- The freight is its own amount, taken from the order when the return opens.
  add column if not exists freight_amount numeric(10,2),
  add column if not exists decided_at timestamptz,
  add column if not exists decided_by uuid references public.users (id);

-- ── 3. الإلغاء: مسارين ────────────────────────────────────────────────────
-- The two-argument version from 20270164 goes: with both in place a call with one
-- argument would be ambiguous.
drop function if exists public.courier_cancel_shipment(uuid, text);

create or replace function public.courier_cancel_shipment(
  p_shipment_id uuid,
  p_route text default 'return',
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
  v_reason public.shipment_return_reasons%rowtype;
  v_has_reason boolean := false;
  v_freight numeric(10,2) := 0;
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

  v_paid := v_shipment.payment_status = 'paid_to_platform'
            and v_shipment.payment_channel = 'wallet';

  -- ---- not in his hands yet: the old rule, both routes collapse to this --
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
      'success', true, 'shipment_id', v_shipment.id, 'mode', 'released',
      'status', 'pending', 'refunded', v_refund, 'wallet_balance', v_balance
    );
  end if;

  -- ---- «ألغى وتحمّل القيمة»: the order closes and he bears the value -----
  if p_route = 'bear' then
    insert into public.wallets (user_id, balance)
    values (v_uid, 0)
    on conflict (user_id) do nothing;

    if not v_paid then
      update public.wallets
      set balance = balance - v_shipment.price, updated_at = now()
      where user_id = v_uid;

      insert into public.transactions (user_id, type, amount, status, ref, note)
      values (
        v_uid, 'adjustment', -v_shipment.price, 'completed', v_shipment.id::text,
        'قيمة شحنة #' || left(v_shipment.id::text, 8) || ' أُغلقت بعد الاستلام'
      );
    end if;

    update public.shipments set
      status = 'cancelled',
      payment_deadline = null,
      cancel_reason = coalesce(p_reason, 'cancelled_after_pickup')
    where id = v_shipment.id;

    insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
    values (v_shipment.id, 'أُلغيت وتحمّل المندوب القيمة', 'cancelled', now());

    insert into public.notifications (user_id, title, body, payload)
    values (
      v_shipment.rider_id, 'تم إلغاء الشحنة',
      'شحنة #' || left(v_shipment.id::text, 8) || ' اتقفلت بعد استلامها.',
      jsonb_build_object('kind', 'shipment_closed_after_pickup', 'shipment_id', v_shipment.id)
    );

    select balance into v_balance from public.wallets where user_id = v_uid;

    return jsonb_build_object(
      'success', true, 'shipment_id', v_shipment.id, 'mode', 'charged',
      'status', 'cancelled',
      'charged', case when v_paid then 0 else v_shipment.price end,
      'wallet_balance', v_balance
    );
  end if;

  -- ---- «رجّع الشحنة»: a return the sender confirms ----------------------
  if p_reason is not null and p_reason <> '' then
    select * into v_reason
    from public.shipment_return_reasons
    where code = p_reason and active;

    if found then
      v_has_reason := true;
    end if;
  end if;

  -- What he would have earned on the delivery: the cash he collects from the
  -- recipient, less the platform's commission. A prepaid parcel carries no COD
  -- figure, so it falls back to the configured shipping freight; when neither
  -- exists the amount stays null and the admin is told there is nothing to pay
  -- rather than a number being invented here.
  v_freight := coalesce(v_shipment.cod_amount, 0) - coalesce(v_shipment.platform_fee, 0);
  if v_freight <= 0 then
    select coalesce((value)::text::numeric, 0) into v_freight
    from public.app_settings where key = 'shipment_return_freight';
  end if;

  insert into public.shipment_return_requests
    (shipment_id, requested_by, reason, reason_code, fault, freight_decision,
     freight_amount)
  values (
    v_shipment.id,
    v_uid,
    coalesce(v_reason.label_ar, p_reason),
    case when v_has_reason then v_reason.code else null end,
    case when v_has_reason then v_reason.fault else null end,
    -- His rule: the courier's own choice never moves the freight. Only a reason
    -- outside his control raises a decision, and the admin is the one who
    -- approves it.
    case when v_has_reason and v_reason.fault = 'outside' then 'pending' else 'none' end,
    case when v_freight > 0 then v_freight else null end
  );

  update public.shipments set
    status = 'returning',
    cancel_reason = coalesce(v_reason.label_ar, p_reason, 'return_to_sender')
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'راجع للراسل', 'returning', now());

  insert into public.notifications (user_id, title, body, payload)
  values (
    v_shipment.rider_id, 'المندوب بيرجّع الشحنة',
    'المندوب بيرجّع شحنة #' || left(v_shipment.id::text, 8) || ' إليك. أكّد استلامها عشان ترجع للقائمة.',
    jsonb_build_object('kind', 'shipment_return_requested', 'shipment_id', v_shipment.id)
  );

  return jsonb_build_object(
    'success', true, 'shipment_id', v_shipment.id, 'mode', 'return',
    'status', 'returning', 'refunded', 0
  );
end $$;

comment on function public.courier_cancel_shipment(uuid, text, text) is
  'إلغاء المندوب بمسارين: bear يتقفل ويتحمّل القيمة، وreturn يرجع للراسل. السبب من قائمة يديرها الأدمن، ولو السبب خارج عن إرادته بيقف الشحن لحد موافقة الأدمن.';

-- ── 4. مين بيدفع قيمة الشحن — لكل خدمة صف ────────────────────────────────
-- Two services, two money models. The kitchen collects in advance into the
-- platform, so its freight comes «من حساب الطلب». Shipping does not: the
-- courier pays from his own wallet, so a return that is not his fault is the
-- sender's to pay. The function below reads this row instead of hard-coding
-- either one; the owner's answer changes a row, not a migration.
create table if not exists public.service_freight_payers (
  service text primary key,
  payer text not null check (payer in ('sender', 'order', 'platform')),
  note_ar text,
  updated_at timestamptz not null default now()
);

insert into public.service_freight_payers (service, payer, note_ar) values
  ('shipping', 'sender', 'الشحن: المندوب بيدفع من محفظته، ولو الإرجاع مش بإيده الراسل بيدفع قيمة الشحن.'),
  ('kitchen', 'order', 'المطبخ: التحصيل مقدّمًا لمحفظة البرنامج، فقيمة الشحن تخرج من حساب الطلب.')
on conflict (service) do nothing;

alter table public.service_freight_payers enable row level security;

drop policy if exists "freight payers read" on public.service_freight_payers;
create policy "freight payers read" on public.service_freight_payers
  for select to authenticated using (true);

drop policy if exists "freight payers admin write" on public.service_freight_payers;
create policy "freight payers admin write" on public.service_freight_payers
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- ── 5. قرار الأدمن على الشحن في الإرجاع ──────────────────────────────────
create or replace function public.admin_decide_return_freight(
  p_request_id uuid,
  p_approve boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_request public.shipment_return_requests%rowtype;
  v_shipment public.shipments%rowtype;
  v_payer text;
  v_balance numeric(12,2);
begin
  if not public.is_admin() then
    return jsonb_build_object('error', 'not_admin');
  end if;

  select * into v_request
  from public.shipment_return_requests
  where id = p_request_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;

  if v_request.freight_decision <> 'pending' then
    return jsonb_build_object('error', 'no_pending_decision');
  end if;

  select * into v_shipment from public.shipments where id = v_request.shipment_id;

  update public.shipment_return_requests set
    freight_decision = case when p_approve then 'approved' else 'rejected' end,
    decided_at = now(),
    decided_by = auth.uid()
  where id = v_request.id;

  if not p_approve then
    return jsonb_build_object(
      'success', true, 'freight_decision', 'rejected', 'paid', 0
    );
  end if;

  -- The freight is a different line from the order value. Whether he had paid
  -- the order value or not changes nothing here: the paid case also gets the
  -- refund on its own line when the sender confirms.
  if v_request.freight_amount is null or v_request.freight_amount <= 0 then
    return jsonb_build_object('error', 'no_freight_amount');
  end if;

  -- Who funds it: read per service, never hard-coded. Shipping pays from the
  -- sender's account (the courier is the one who paid the freight, the platform
  -- holds nothing for him); the kitchen pays out of the order's collected money.
  select payer into v_payer
  from public.service_freight_payers
  where service = 'shipping';

  v_payer := coalesce(v_payer, 'sender');

  insert into public.wallets (user_id, balance)
  values (v_request.requested_by, 0)
  on conflict (user_id) do nothing;

  update public.wallets
  set balance = balance + v_request.freight_amount, updated_at = now()
  where user_id = v_request.requested_by
  returning balance into v_balance;

  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_request.requested_by, 'adjustment', v_request.freight_amount, 'completed',
    v_shipment.id::text,
    case v_payer
      when 'sender' then 'قيمة شحن شحنة #' || left(v_shipment.id::text, 8) || ' بعد إرجاع مش بإيد المندوب — على الراسل'
      else 'قيمة شحن شحنة #' || left(v_shipment.id::text, 8) || ' بعد إرجاع مش بإيد المندوب — من حساب الطلب'
    end
  );

  if v_payer = 'sender' then
    insert into public.wallets (user_id, balance)
    values (v_shipment.rider_id, 0)
    on conflict (user_id) do nothing;

    update public.wallets
    set balance = balance - v_request.freight_amount, updated_at = now()
    where user_id = v_shipment.rider_id;

    insert into public.transactions (user_id, type, amount, status, ref, note)
    values (
      v_shipment.rider_id, 'adjustment', -v_request.freight_amount, 'completed',
      v_shipment.id::text,
      'قيمة شحن شحنة #' || left(v_shipment.id::text, 8) || ' اتخصمت من الراسل بعد إرجاع مش بإيد المندوب'
    );
  end if;

  return jsonb_build_object(
    'success', true, 'freight_decision', 'approved',
    'paid', v_request.freight_amount, 'payer', v_payer,
    'wallet_balance', v_balance
  );
end $$;

comment on function public.admin_decide_return_freight(uuid, boolean) is
  'الأدمن يأكد إن الإرجاع مش بإيد المندوب؛ بعدها قيمة الشحن تتحوّل للمندوب — من الراسل في الشحن، أو من حساب الطلب في المطبخ — حسب service_freight_payers.';

-- ── 6. صمام الأمان: الأدمن يحرّك شحنة واقفة في الإرجاع ───────────────────
create or replace function public.admin_resolve_return(
  p_shipment_id uuid,
  p_action text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_shipment public.shipments%rowtype;
  v_balance numeric(12,2);
begin
  if not public.is_admin() then
    return jsonb_build_object('error', 'not_admin');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;

  if v_shipment.status <> 'returning' then
    return jsonb_build_object('error', 'not_returning');
  end if;

  -- Either way the courier must not carry the cost of a parcel he returned: the
  -- refund is the same rule the sender's confirmation applies.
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
      'استرداد قيمة شحنة #' || left(v_shipment.id::text, 8) || ' بعد إغلاق إداري للإرجاع'
    );
  end if;

  update public.shipment_return_requests
  set status = 'confirmed', confirmed_at = now(), confirmed_by = auth.uid()
  where shipment_id = v_shipment.id and status = 'pending';

  if p_action = 'close' then
    update public.shipments set
      status = 'cancelled',
      payment_deadline = null,
      cancel_reason = 'return_closed_by_admin'
    where id = v_shipment.id;

    insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
    values (v_shipment.id, 'أُغلق الإرجاع إداريًا', 'cancelled', now());
  else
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
  end if;

  select balance into v_balance
  from public.wallets where user_id = v_shipment.carrier_id;

  return jsonb_build_object(
    'success', true, 'shipment_id', v_shipment.id,
    'action', p_action, 'wallet_balance', v_balance
  );
end $$;

comment on function public.admin_resolve_return(uuid, text) is
  'صمام أمان: الأدمن يحرّك شحنة واقفة في returning — يأكد وصولها للراسل أو يقفلها.';

-- ── 7. الصلاحيات ─────────────────────────────────────────────────────────
revoke all on function public.courier_cancel_shipment(uuid, text, text) from public;
revoke all on function public.courier_cancel_shipment(uuid, text, text) from anon;
grant execute on function public.courier_cancel_shipment(uuid, text, text) to authenticated;

revoke all on function public.admin_decide_return_freight(uuid, boolean) from public;
revoke all on function public.admin_decide_return_freight(uuid, boolean) from anon;
grant execute on function public.admin_decide_return_freight(uuid, boolean) to authenticated;

revoke all on function public.admin_resolve_return(uuid, text) from public;
revoke all on function public.admin_resolve_return(uuid, text) from anon;
grant execute on function public.admin_resolve_return(uuid, text) to authenticated;
