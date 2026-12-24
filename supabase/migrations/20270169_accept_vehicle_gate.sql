-- 20270169_accept_vehicle_gate.sql
--
-- Adds the vehicle rule to `captain_accept_shipment`.
--
-- The body below is production's own definition, de-indented, with the guard
-- inserted after the row lock. It is deliberately NOT the repo's 0054 version:
-- production carries two things 0054 does not — delivery-agent eligibility
-- (`my_captain_verified() or (my_delivery_service_on() and
-- my_delivery_agent_verified())`) and the negative-balance floor (`v_floor`).
-- Re-creating from 0054 would silently revert both, which is the exact drift
-- this repo has been bitten by before. Anything that re-creates a function
-- must start from what production actually runs.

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
v_vehicle text;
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
and status = 'pending'
and carrier_id is null
for update skip locked;

if not found then
return jsonb_build_object(
'error', 'shipment_not_available',
'message', 'الشحنة غير متاحة أو تم إسنادها بالفعل'
);
end if;
-- The vehicle rule lived only in the app. `shipmentFitsVehicle` filters the
-- courier's board, so a parcel that does not fit is never *shown* to him — but
-- this function locked the row on status and carrier alone, so a stale board,
-- a second device or a direct call could still assign a parcel to a vehicle
-- that cannot carry it. A rule enforced in a list holds until the first stale
-- screen; the rule belongs on the data.
--
-- The comparison is a key match and nothing more: `shipments.vehicle_type`
-- carries the catalogue key and `vehicles.type` carries the same key. Empty on
-- either side means "not stated", and not stated is allowed — refusing there
-- would block a courier whose vehicle has not been recorded yet.
select v.type into v_vehicle
from public.vehicles v
where v.captain_id = v_captain_id
and v.is_active
and v.verified
limit 1;

if coalesce(trim(lower(v_shipment.vehicle_type)), '') <> ''
and coalesce(trim(lower(v_vehicle)), '') <> ''
and trim(lower(v_shipment.vehicle_type)) <> trim(lower(v_vehicle)) then
return jsonb_build_object(
'error', 'vehicle_mismatch',
'shipment_vehicle', v_shipment.vehicle_type,
'courier_vehicle', v_vehicle
);
end if;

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
end;
$function$;
comment on function public.captain_accept_shipment(uuid) is
'يقبل المندوب شحنة متاحة. يرفضها لو المركبة النشطة مش مناسبة للشحنة (vehicle_mismatch).';

revoke all on function public.captain_accept_shipment(uuid) from public;
revoke all on function public.captain_accept_shipment(uuid) from anon;
grant execute on function public.captain_accept_shipment(uuid) to authenticated;
