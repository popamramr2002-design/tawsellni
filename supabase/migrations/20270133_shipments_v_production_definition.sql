-- 20270133_shipments_v_production_definition.sql — the view production actually runs
--
-- The repo's shipments_v was older than production's: 20 columns missing, including
-- cod_amount, payment_status, ride_pin, recipient_phone and safety_snapshot. A rebuild
-- from the repo produced a view with no delivery fields and no PIN, which is a shipment
-- flow that compiles and then fails on a live order.
--
-- Definition taken from production with pg_get_viewdef on 2026-12-23 02:54 UTC.
--
-- drop and create, not create or replace: the newer definition inserts columns in the
-- middle, and create or replace can only append. Measured on a fresh rebuild —
-- "cannot change name of view column sender_id to sender_name".
--
-- And because the drop takes the reloptions and the grants with it, both are restated:
-- security_invoker, or the view comes back owner-rights and ignores RLS on shipments;
-- and the revoke, or the project's default privileges hand ALL back to anon and
-- authenticated on the new object. Same trap as 20270129 and 20270134.

drop view if exists public.shipments_v;

create view public.shipments_v
with (security_invoker = true) as
 SELECT id,
    rider_id,
    carrier_id,
    tier,
    package_size,
    package_description,
    vehicle_type,
    pickup_lat,
    pickup_lng,
    pickup_address,
    drop_lat,
    drop_lng,
    drop_address,
    distance_km,
    price,
    payment_method,
    add_ons,
    status,
    scheduled_at,
    proof_photo_url,
    proof_signature_url,
    cancel_reason,
    notes,
    created_at,
    updated_at,
    sender_name,
    sender_phone,
    recipient_name,
    recipient_phone,
    building,
    apartment,
    floor,
    delivery_notes,
    assigned_at,
    payment_status,
    payment_deadline,
    payment_channel,
    cod_amount,
    platform_fee,
    cod_collected_at,
    safety_snapshot,
    ride_pin,
    audio_recording_url,
    shared_with,
    sos_triggered_at,
    rider_id AS sender_id
   FROM shipments;

grant select on public.shipments_v to authenticated;
revoke insert, update, delete, truncate, references, trigger
  on public.shipments_v from anon, authenticated;
