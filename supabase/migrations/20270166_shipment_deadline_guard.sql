-- ===========================================================================
-- 20270166_shipment_deadline_guard.sql — المهلة تخصّ الإسناد، لا الطرد اللي في إيده
-- ===========================================================================
-- `check_shipment_payment_deadlines()` (0054) كان بيدور على أي شحنة فاتت
-- مهلة دفعها، من غير ما يبص على حالتها. فلو المهلة فاتت والشحنة **في إيد
-- المندوب** (`picked_up`)، الدالة كانت بتشيل الإسناد وترجّعها للمزاد وتقول له
-- «تم إلغاء إسناد الشحنة» — والطرد ساعتها في شنطة على موتوسيكل، ومحدش غير
-- المندوب ده يقدر يوصّله. الشحنة اللي اتحركت خلاص ما ترجعش للمزاد.
--
-- القاعدة بعد الملف ده:
--   • `assigned` وفاتت المهلة → زي ما كانت: ترجع للمزاد ويتنبّه المندوب.
--   • `picked_up` وفاتت المهلة → **ما بتترجعش**؛ تفضل معاه، وبيتنبّه الأدمن
--     مرة واحدة عشان حد يقرر يعمل إيه في طرد اتحرك.
--   • الحاجز على الحالة نفسها، مش على `payment_status` — وإلا الحاجز يبقى
--     معتمد على حاجز تاني (التسليم بيرفض الشحنة غير المدفوعة).
-- ===========================================================================

comment on column public.shipments.payment_deadline is
  'آخر لحظة يدفع فيها المندوب قيمة شحنة مخصومة من محفظته (قناة wallet) قبل أن يرجع الإسناد للمزاد — وده بيحصل فقط لو رصيده ما كفاش وقت القبول. الشحنة اللي اتحركت لـ picked_up ما بترجعش للمزاد: بتفضل معاه وبيتنبّه الأدمن.';

comment on function public.captain_accept_shipment(uuid) is
  'قبول الشحنة. الحاجز المالي هنا هو أرضية المحفظة فقط (captain_min_wallet_balance، سالبة، معناها «لحد فين ينزل تحت الصفر» — مش فحص قدرة على الدفع). لو الرصيد أقل من قيمة الشحنة، الشحنة بتتسند برضه مع payment_deadline، والرفض الحقيقي بيحصل في captain_pay_shipment بـ insufficient_balance.';

create or replace function public.check_shipment_payment_deadlines()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row record;
  v_count integer := 0;
  v_admin uuid;
begin
  -- 1. Nothing has moved yet: the assignment can go back to the auction.
  for v_row in
    select id, carrier_id
    from public.shipments
    where payment_status = 'pending'
      and status = 'assigned'
      and payment_deadline is not null
      and payment_deadline < now()
    for update skip locked
  loop
    update public.shipments set
      carrier_id = null,
      status = 'pending',
      assigned_at = null,
      payment_status = 'pending',
      payment_channel = null,
      payment_deadline = null,
      cancel_reason = 'payment_timeout'
    where id = v_row.id;

    if v_row.carrier_id is not null then
      insert into public.notifications (user_id, title, body, payload)
      values (
        v_row.carrier_id,
        'انتهت مهلة الدفع',
        'تم إلغاء إسناد الشحنة #' || left(v_row.id::text, 8) || ' بسبب عدم الدفع',
        jsonb_build_object(
          'kind', 'shipment_payment_timeout',
          'shipment_id', v_row.id
        )
      );
    end if;

    v_count := v_count + 1;
  end loop;

  -- 2. The parcel is physically in his hands. It must not go back to the
  --    auction: nobody else can collect it. A human decides, once.
  for v_row in
    select id, carrier_id
    from public.shipments
    where payment_status = 'pending'
      and status = 'picked_up'
      and payment_deadline is not null
      and payment_deadline < now()
      and not exists (
        select 1 from public.shipment_checkpoints c
         where c.shipment_id = shipments.id
           and c.name = 'فاتت المهلة والطرد مع المندوب'
      )
    for update skip locked
  loop
    insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
    values (v_row.id, 'فاتت المهلة والطرد مع المندوب', 'picked_up', now());

    for v_admin in select id from public.users where role = 'admin' loop
      insert into public.notifications (user_id, title, body, payload)
      values (
        v_admin,
        'طرد مع المندوب وفاتت مهلة الدفع',
        'شحنة #' || left(v_row.id::text, 8) || ' اتحركت للمندوب ومهلة دفعها فاتت. لازم حد يقرر.',
        jsonb_build_object(
          'kind', 'shipment_deadline_passed_in_hand',
          'shipment_id', v_row.id
        )
      );
    end loop;

    v_count := v_count + 1;
  end loop;

  return v_count;
end $$;

comment on function public.check_shipment_payment_deadlines() is
  'يعيد إسناد الشحنة للمزاد لما تفوت مهلة الدفع — فقط لو لسه assigned وما اتحركتش. الشحنة اللي بقت picked_up بتفضل مع المندوب وبيتنبّه الأدمن مرة واحدة. يُشغَّل من pg_cron كل دقيقتين.';

revoke all on function public.check_shipment_payment_deadlines() from public;
revoke all on function public.check_shipment_payment_deadlines() from anon;
revoke all on function public.check_shipment_payment_deadlines() from authenticated;
