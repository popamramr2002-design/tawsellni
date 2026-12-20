-- 0067_captain_pickup_shipment.sql
-- Allows the assigned captain to mark a parcel as picked up (collected from the
-- sender) before it moves on to delivery. Delivery still happens through
-- captain_deliver_shipment (wallet) or captain_collect_cod (COD).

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
end $$;

comment on function public.captain_pickup_shipment(uuid) is
  'يسمح للكابتن المُسند استلام الشحنة من نقطة الانطلاق قبل التسليم.';

revoke all on function public.captain_pickup_shipment(uuid) from public;
revoke all on function public.captain_pickup_shipment(uuid) from anon;
grant execute on function public.captain_pickup_shipment(uuid) to authenticated;