-- ═══════════════════════════════════════════════════════════════════════════
-- 20270120_guest_request_duration_default.sql — guest booking works again
-- ═══════════════════════════════════════════════════════════════════════════
-- Found while proving the signed-out path end to end after 20270117.
-- `create_guest_request` passed `(p_payload->>'duration_min')::numeric`
-- straight into `requests.duration_min`, which is NOT NULL, and the client
-- never sends duration_min — it only ever reads it back. Every guest booking
-- aborted with 23502 before writing anything, so guest booking has never
-- worked since 20261223; the app would have shown «تعذّر إنشاء الطلب» every
-- time. distance_km is coalesced too, for the same reason.
--
-- Written out in full from the live function, so this file contains the result.
-- ═══════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.create_guest_request(p_payload jsonb)
 RETURNS SETOF requests
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_id uuid;
  v_phone text := nullif(regexp_replace(coalesce(p_payload->>'guest_phone',''), '\D', '', 'g'), '');
  v_name  text := nullif(btrim(coalesce(p_payload->>'guest_name','')), '');
begin
  if v_name is null or length(v_name) < 3 then raise exception 'GUEST_NAME_REQUIRED'; end if;
  if v_phone is null or v_phone !~ '^01[0-9]{9}$' then raise exception 'GUEST_PHONE_INVALID'; end if;

  insert into public.requests (
    rider_id, service_type_id, variant, pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address, stops_json, trip_mode, notes,
    distance_km, duration_min, suggested_price, rider_price, scheduled_at,
    status, payment_method, tier, safety_snapshot, ride_pin, idempotency_key,
    guest_name, guest_phone
  ) values (
    null,
    (p_payload->>'service_type_id')::uuid,
    p_payload->>'variant',
    (p_payload->>'pickup_lat')::double precision,
    (p_payload->>'pickup_lng')::double precision,
    p_payload->>'pickup_address',
    (p_payload->>'drop_lat')::double precision,
    (p_payload->>'drop_lng')::double precision,
    p_payload->>'drop_address',
    coalesce(p_payload->'stops_json', '[]'::jsonb),
    coalesce(nullif(p_payload->>'trip_mode','')::trip_mode, 'one_way'::trip_mode),
    p_payload->>'notes',
    -- Both are NOT NULL on `requests` and the client does not send duration
    -- at all (it only ever reads it back), so an explicit NULL here aborted
    -- every guest booking with 23502 before the row was written.
    coalesce((p_payload->>'distance_km')::numeric, 0),
    coalesce((p_payload->>'duration_min')::numeric, 0),
    (p_payload->>'suggested_price')::numeric,
    (p_payload->>'rider_price')::numeric,
    (p_payload->>'scheduled_at')::timestamptz,
    coalesce(nullif(p_payload->>'status','')::request_status, 'searching'::request_status),
    coalesce(p_payload->>'payment_method', 'cash'),
    coalesce(p_payload->>'tier', 'intra'),
    coalesce(p_payload->'safety_snapshot', '{}'::jsonb),
    p_payload->>'ride_pin',
    p_payload->>'idempotency_key',
    v_name, v_phone
  ) returning id into v_id;

  return query select * from public.requests r where r.id = v_id;
end $function$

