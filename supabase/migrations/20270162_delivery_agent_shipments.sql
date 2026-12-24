-- ===========================================================================
-- 20270162_delivery_agent_shipments.sql — مندوب التوصيل يقدر يشتغل
-- ===========================================================================
-- المشكلة: طلب «مندوب توصيل» بيتعمل ويتنشر، ومفيش مندوب يقدر يستلمه. دوال
-- الشحنة كانت بتسأل my_captain_verified() — أي captain_profiles.docs_verified —
-- والمندوب مالوش صف في captain_profiles، فكل نداء بيرجع not_a_captain. وكمان
-- سياسة القراءة على shipments كانت بتسمح للكابتن بس يشوف الطلبات المتاحة،
-- فلوحة المندوب كانت هتفضل فاضية حتى لو البوابة اتظبطت.
--
-- اللي بيفتحه الملف:
--   • «مندوب التوصيل» يشوف الطلبات المتاحة (RLS)، ويستلم، ويرفع، ويسلّم.
--     التحصيل والدفع من المحفظة مالهمش بوابة دور في آخر تعريف ليهم (بيسألوا
--     carrier_id = auth.uid() بس)، فبعد الاستلام بيشتغلوا للمندوب زي الكابتن.
--   • مفتاح «مندوب التوصيل» في قسم «الخدمات» بالإعدادات: المستخدم اللي معاه
--     كابتن أو مندوب بيشغّله وبيقفله، ومخزّنه delivery_agent_profiles.
--     الكابتن اللي بيشغّله بيشوف طلبات التوصيل زي المندوب، واللي بيقفله
--     بيقفل الخدمة على نفسه. الصف الغايب معناه: المندوب شغّال افتراضيًا،
--     والكابتن مش مشغّل الخدمة غير لما يختارها.
--
-- اللي ما بيفتحهوش، عمدًا:
--   • ولا رحلة، ولا طلب راكب، ولا advance_trip، ولا شاشة كابتن.
--     my_captain_verified() نفسها لم تتغير، وكل ما يعتمد عليها في الرحلات
--     والمستندات زي ما هو. المندوب بيوصّل طرود، مش ناس.
--
-- كل جملة منتهية بفاصلة منقوطة وواقفة لوحدها: لو فشلت جملة متأخرة، اللي قبلها
-- يبقى مطبَّقًا.
-- ===========================================================================

-- ── 1. مندوب توصيل موثّق ───────────────────────────────────────────────────
-- صف user_roles معتمد للدور delivery_agent. المندوب مش كابتن، فالسؤال بيتسأل
-- من جدول الأدوار لا من captain_profiles.

create or replace function public.my_delivery_agent_verified()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.user_roles
     where user_id = auth.uid()
       and role = 'delivery_agent'
       and status = 'approved'
  );
$$;

grant execute on function public.my_delivery_agent_verified() to authenticated;

-- ── 2. متاح للطلبات أم لا ─────────────────────────────────────────────────
-- الجدول public.delivery_agent_profiles موجود في 20261225، وهو اللي بيملك
-- شكله: user_id, vehicle_type, active, docs_verified, rating, ratings_count,
-- created_at, updated_at. مش بنعيد تعريفه هنا، ومفيش عمود جديد: المفتاح هو
-- `active` الموجود، وغياب الصف معناه «شغّال» للمندوب.
--
-- سياسة القراءة في الإنتاج اسمها "read own delivery_agent_profile" (بشرطة
-- سفلية) وفيها is_admin()، فهي مش بتتلمس ومفيش سياسة تانية بتتضاف.

-- هل خدمة «مندوب التوصيل» مشغّلة عندي؟
-- صف غايب: المندوب شغّال افتراضيًا (مستنداته معتمدة، مالوش لازمة يفتح مفتاح
-- الأول)، والكابتن مش مشغّل الخدمة غير لما يختارها بنفسه — الخدمة بتزيده شغل
-- مش بتقلله، فالقرار قراره.
create or replace function public.my_delivery_service_on()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(
    (select active from public.delivery_agent_profiles where user_id = auth.uid()),
    public.my_delivery_agent_verified()
  );
$$;

grant execute on function public.my_delivery_service_on() to authenticated;

-- المفتاح بيكتبه صاحب الخدمة: كابتن أو مندوب. اللي مالوش أي من الدورين
-- بيرجع not_eligible، فمفيش مفتاح شغّال بيوعد بشغل مش من حقه.
create or replace function public.set_delivery_service(p_enabled boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not (public.my_delivery_agent_verified() or public.my_captain_verified()) then
    raise exception 'not_eligible';
  end if;
  insert into public.delivery_agent_profiles (user_id, active, updated_at)
  values (auth.uid(), coalesce(p_enabled, true), now())
  on conflict (user_id) do update
    set active = coalesce(p_enabled, true),
        updated_at = now();
end $$;

grant execute on function public.set_delivery_service(boolean) to authenticated;

-- العمود `active` افتراضيًا false في 20261225، والخدمة للمندوب المفروض تبقى
-- شغّالة من غير ما يفتح مفتاح الأول: مستنداته معتمدة، ومفتاح بيقفل الخدمة
-- قرار بياخده هو، مش عقبة قبل أول طلب. فالافتراضي هنا true، والصفوف القديمة
-- اللي اتقفلت بتتفتح للمندوب المعتمد مرة واحدة، وبعدها المفتاح بيلغي ويعيد.
alter table public.delivery_agent_profiles alter column active set default true;

update public.delivery_agent_profiles p
   set active = true
 where p.active = false
   and exists (
     select 1 from public.user_roles r
      where r.user_id = p.user_id
        and r.role = 'delivery_agent'
        and r.status = 'approved'
   );

-- ── 3. المندوب يشوف الطلبات المتاحة ───────────────────────────────────────
-- نفس سياسة 0054، وبند واحد جديد: مندوب موثّق يشوف الطلب المفتوح زي الكابتن.

-- is_captain_visible موجودة في الإنتاج، ومسجّلة في هذا المستودع في
-- 20270142_record_three_more_drifted_functions.sql بنفس الجسم. ملف التسجيل ده
-- مش داخل ترتيب الإعادة (replay_order.txt)، فقاعدة الإعادة مبتعرفش الدالة
-- والسياسة اللي تحتها بتفشل. بنعرّفها هنا بنفس الجسم بالحرف: على الإنتاج
-- create or replace مش بتغيّر حاجة، وعلى الإعادة بتبني الدالة اللي السياسة
-- بتناديها.
create or replace function public.is_captain_visible(p_user uuid)
returns boolean
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select coalesce((
    select cp.docs_verified
      from public.captain_profiles cp
     where cp.user_id = p_user
  ), false)
  and exists (
    select 1 from public.user_roles r
     where r.user_id = p_user and r.role = 'captain' and r.status = 'approved'
  );
$function$;

drop policy if exists "shipments captain read" on public.shipments;
create policy "shipments captain read" on public.shipments
  for select to authenticated
  using (
    rider_id = auth.uid()
    or carrier_id = auth.uid()
    or (
      status = 'pending'
      and carrier_id is null
      and (
        public.is_captain_visible(auth.uid())
        or (public.my_delivery_service_on() and public.my_delivery_agent_verified())
      )
    )
    or is_admin()
  );

-- ── 4. دوال الشحنة: البوابة تقبل كابتن موثّق أو مندوب موثّق ومتاح ─────────
-- الأجسام منقولة كما هي من آخر تعريف لكل دالة (20270116)، والتغيير سطر البوابة
-- وحده. اسم المتغير v_is_captain باقٍ كما هو: تغييره كان هيلمس كل سطر في الدوال
-- الثلاث، والمعنى الآن «موثّق لنقل الشحنة».

-- captain_accept_shipment
CREATE OR REPLACE FUNCTION public.captain_accept_shipment(p_shipment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
  v_balance numeric(12,2);
  v_grace int;
  v_deadline timestamptz;
  v_cod numeric(10,2);
  v_floor numeric(12,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  v_is_captain := public.my_captain_verified()
      or (public.my_delivery_service_on() and public.my_delivery_agent_verified());
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  -- The row lock is what makes two captains tapping «قبول» at the same time
  -- resolvable: the second caller gets `shipment_not_available`, never a
  -- double assignment.
  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and status = 'pending'
    and carrier_id is null
  for update skip locked;

  if not found then
    return jsonb_build_object(
      'error', 'shipment_not_available',
      'message', 'الشحنة غير متاحة أو تم إسنادها بالفعل'
    );
  end if;

  -- A captain without a wallet row gets one so the balance lookup is total.
  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
  from public.wallets where user_id = v_captain_id
  for update;

  select coalesce((value #>> '{}')::int, 30) into v_grace
  from public.app_settings where key = 'shipment_payment_grace_minutes';
  v_grace := coalesce(v_grace, 30);

  select coalesce((value #>> '{}')::numeric, -200) into v_floor
  from public.app_settings where key = 'captain_min_wallet_balance';
  v_floor := coalesce(v_floor, -200);

  if v_balance <= v_floor then
    return jsonb_build_object(
      'error', 'wallet_below_limit',
      'balance', v_balance,
      'floor', v_floor,
      'topup_required', round(greatest(0, -v_balance), 2)
    );
  end if;

  -- COD: the recipient pays the captain, so no wallet movement at acceptance.
  if v_shipment.payment_status = 'cod_to_carrier' or v_shipment.payment_channel = 'cod' then
    v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'cod_to_carrier',
      payment_channel = 'cod',
      cod_amount = v_cod,
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'cod_to_carrier',
      'wallet_balance', v_balance,
      'amount_due', 0,
      'cod_amount', v_cod,
      'grace_until', null
    );
  end if;

  -- Prepaid: the sender has already settled the freight with the platform, so
  -- accepting the parcel moves no money. Before this branch the prepaid channel
  -- fell through to the wallet branch below and charged the captain for a parcel
  -- that was already paid (and turned a zero balance into a grace window).
  if v_shipment.payment_channel = 'prepaid' then
    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'paid_to_platform',
      payment_channel = 'prepaid',
      cod_amount = null,
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'paid_to_platform',
      'wallet_balance', v_balance,
      'amount_due', 0,
      'cod_amount', null,
      'grace_until', null
    );
  end if;

  if v_balance >= v_shipment.price then
    update public.wallets
    set balance = balance - v_shipment.price, updated_at = now()
    where user_id = v_captain_id;

    insert into public.transactions (user_id, type, amount, status, ref, note)
    values (
      v_captain_id,
      'adjustment',
      -v_shipment.price,
      'completed',
      v_shipment.id::text,
      'دفع قيمة شحنة #' || left(v_shipment.id::text, 8)
    );

    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'paid_to_platform',
      payment_channel = 'wallet',
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'paid_to_platform',
      'wallet_balance', v_balance - v_shipment.price,
      'amount_due', 0,
      'cod_amount', null,
      'grace_until', null
    );
  end if;

  -- Not enough balance: assign anyway and give the captain a grace window,
  -- measured from now, that a cron returns to the auction when it lapses.
  v_deadline := now() + make_interval(mins => v_grace);

  update public.shipments set
    carrier_id = v_captain_id,
    status = 'assigned',
    assigned_at = now(),
    payment_status = 'pending',
    payment_channel = 'wallet',
    cancel_reason = null,
    payment_deadline = v_deadline
  where id = v_shipment.id;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'pending',
    'wallet_balance', v_balance,
    'amount_due', v_shipment.price - v_balance,
    'cod_amount', null,
    'grace_until', v_deadline
  );
end $function$;

-- captain_pickup_shipment
CREATE OR REPLACE FUNCTION public.captain_pickup_shipment(p_shipment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  v_is_captain := public.my_captain_verified()
      or (public.my_delivery_service_on() and public.my_delivery_agent_verified());
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  if v_shipment.status = 'picked_up' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'status', 'picked_up'
    );
  end if;

  if v_shipment.status not in ('assigned', 'pending') then
    return jsonb_build_object('error', 'invalid_status');
  end if;

  update public.shipments
  set status = 'picked_up'
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'تم استلام الشحنة', 'picked_up', now());

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'picked_up'
  );
end $function$;

-- captain_deliver_shipment
CREATE OR REPLACE FUNCTION public.captain_deliver_shipment(p_shipment_id uuid, p_proof_photo_url text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  v_is_captain := public.my_captain_verified()
      or (public.my_delivery_service_on() and public.my_delivery_agent_verified());
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  if v_shipment.payment_status = 'cod_to_carrier' then
    return jsonb_build_object('error', 'use_cod_collect');
  end if;

  if v_shipment.payment_status <> 'paid_to_platform' then
    return jsonb_build_object('error', 'not_paid');
  end if;

  update public.shipments set
    status = 'delivered',
    proof_photo_url = coalesce(p_proof_photo_url, proof_photo_url)
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'تم التسليم', 'delivered', now());

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'delivered'
  );
end $function$;
