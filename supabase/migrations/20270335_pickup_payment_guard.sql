-- 20270335_pickup_payment_guard.sql — a courier cannot collect a parcel the
-- platform has not been paid for.
--
-- Split from the file as received: that file also replaces
-- check_shipment_payment_deadlines(), and production already carries the
-- status guard in that function (verified against pg_proc), so replacing it
-- would only risk writing an older body over a newer one.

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


revoke all on function public.captain_pickup_shipment(uuid) from public;
revoke all on function public.captain_pickup_shipment(uuid) from anon;
grant execute on function public.captain_pickup_shipment(uuid) to authenticated;
