-- 0065_captain_deliver_shipment.sql
-- Allows the assigned captain to mark a (wallet-paid) shipment delivered,
-- optionally storing a proof-of-delivery photo URL. COD parcels are delivered
-- via captain_collect_cod, which also settles the commission.

create or replace function public.captain_deliver_shipment(
  p_shipment_id uuid,
  p_proof_photo_url text default null
)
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
end $$;

comment on function public.captain_deliver_shipment(uuid, text) is
  'يسمح للكابتن المُسند تسليم شحنة مدفوعة (wallet) وتسجيل إثبات التسليم.';

revoke all on function public.captain_deliver_shipment(uuid, text) from public;
revoke all on function public.captain_deliver_shipment(uuid, text) from anon;
grant execute on function public.captain_deliver_shipment(uuid, text) to authenticated;