-- Two holes in the parcel's money, closed in one file.
--
-- 1. Pickup took an unpaid parcel. `captain_pickup_shipment` moved a shipment
--    from `assigned` to `picked_up` without looking at `payment_status`, so a
--    courier could be holding goods the platform had not been paid for. Delivery
--    refuses an unpaid parcel, but a guard that holds only because a later
--    guard holds is not a guard — the parcel is already in his hands by then.
--    Pickup now accepts `paid_to_platform` (prepaid) and `cod_to_carrier`
--    (cash on delivery, where the money is collected at the door by design).
--
-- 2. The payment-deadline cron. `check_shipment_payment_deadlines()` cleared the
--    carrier and put the parcel back on the auction for any shipment past its
--    deadline, whatever its status. Fired on a parcel that was physically on a
--    motorcycle, it offered goods nobody else could collect and told the
--    courier his assignment was cancelled. The status guard is written in
--    explicitly: only `assigned` goes back to the auction; a `picked_up` parcel
--    stays with him and raises one admin notification, because a human decides
--    what happens to goods in transit.
--
-- Both functions are replaced whole, so applying this file twice is safe and
-- applying it to a database that already has the cron guard changes nothing.

create or replace function public.captain_pickup_shipment(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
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

  if v_shipment.status <> 'assigned' then
    return jsonb_build_object('error', 'invalid_status');
  end if;

  -- No pickup before payment. Delivery already refuses an unpaid parcel, and a
  -- rule that holds only because a later function also holds it is not a rule:
  -- a courier could collect a parcel whose payment had not landed and hold goods
  -- the platform had not been paid for. COD is the one mode where the money is
  -- collected on delivery, so it passes here by name rather than by accident.
  if v_shipment.payment_status not in ('paid_to_platform', 'cod_to_carrier') then
    return jsonb_build_object('error', 'not_paid');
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
end $$;

-- ---------------------------------------------------------------------------
-- The deadline cron, with the status guard written in.
-- ---------------------------------------------------------------------------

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
  'يعيد الشحنة للمزاد لما تفوت مهلة الدفع — فقط لو لسه assigned وما اتحركتش. الشحنة اللي بقت picked_up بتفضل مع المندوب وبيتنبّه الأدمن مرة واحدة.';

revoke all on function public.check_shipment_payment_deadlines() from public;
revoke all on function public.check_shipment_payment_deadlines() from anon;
revoke all on function public.check_shipment_payment_deadlines() from authenticated;

revoke all on function public.captain_pickup_shipment(uuid) from public;
revoke all on function public.captain_pickup_shipment(uuid) from anon;
grant execute on function public.captain_pickup_shipment(uuid) to authenticated;
