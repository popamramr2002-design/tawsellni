-- ═══════════════════════════════════════════════════════════════════════════
-- 20270146_guest_read_path.sql — the signed-out app reads its ride through the
-- two functions the record already keeps for it, not through the table
-- ═══════════════════════════════════════════════════════════════════════════
-- The 2026-12-23 review of `requests` found `requests_select_guest_row`: a
-- SELECT policy for anon with the predicate `rider_id is null and guest_phone
-- is not null and guest_name is not null`. Anon is the key that ships inside
-- the client bundle, and that predicate does not tie the row to the caller, so
-- every guest request in the table was readable in full — guest_name,
-- guest_phone and both addresses — by anyone holding the public key. Measured
-- before the change: 3 guest rows, all with phone and name, read as anon
-- inside a rolled-back transaction.
--
-- 20270117 already names the two functions the signed-out app needs:
-- `create_guest_request` (booking) and `get_guest_request` (polling that
-- ride). Both exist in production and both are granted to anon. The client was
-- not using them; it inserted into `requests` directly and depended on the
-- SELECT policy to hand the created row back.
--
-- So: the table read goes away, and the polling function stops returning
-- columns a rider's tracking screen never shows.
--
-- `create_guest_request` keeps its `returns setof requests` shape: it returns
-- the single row it just inserted, to the caller who supplied the phone in the
-- first place, and changing it would break the booking path for no gain.
-- ═══════════════════════════════════════════════════════════════════════════

drop policy if exists requests_select_guest_row on public.requests;
revoke select on public.requests from anon;

-- The return type changes from `setof requests`, so this is a drop and create.
drop function if exists public.get_guest_request(uuid);

create function public.get_guest_request(p_id uuid)
returns table (
  id uuid,
  status public.request_status,
  tier text,
  pickup_lat double precision,
  pickup_lng double precision,
  pickup_address text,
  drop_lat double precision,
  drop_lng double precision,
  drop_address text,
  stops_json jsonb,
  distance_km numeric,
  duration_min numeric,
  suggested_price numeric,
  rider_price numeric,
  payment_method text,
  ride_pin text,
  scheduled_at timestamp with time zone,
  created_at timestamp with time zone
)
language sql
stable
security definer
set search_path to 'public'
as $$
  select r.id,
         r.status,
         r.tier,
         r.pickup_lat,
         r.pickup_lng,
         r.pickup_address,
         r.drop_lat,
         r.drop_lng,
         r.drop_address,
         r.stops_json,
         r.distance_km,
         r.duration_min,
         r.suggested_price,
         r.rider_price,
         r.payment_method,
         r.ride_pin,
         r.scheduled_at,
         r.created_at
    from public.requests r
   where r.id = p_id
     and r.rider_id is null
     and r.guest_phone is not null;
$$;

revoke all on function public.get_guest_request(uuid) from public;
grant execute on function public.get_guest_request(uuid) to anon, authenticated, service_role;

comment on function public.get_guest_request(uuid) is
  'Tracking read for a signed-out rider, by request id. Returns the columns a '
  'tracking screen shows and never guest_name or guest_phone (20270146).';
