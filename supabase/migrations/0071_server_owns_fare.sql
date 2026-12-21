-- ═══════════════════════════════════════════════════════════════════════════
-- 0071 — The server owns the fare
-- ═══════════════════════════════════════════════════════════════════════════
--
-- Before this migration `requests.suggested_price` and `requests.rider_price`
-- were whatever the app sent: `PricingEngine.estimate` ran on the device
-- (lib/features/rider_orders/domain/pricing_engine.dart:49-94) and the insert
-- stored its numbers verbatim. A modified client, an old build, or a stale
-- `service_types` cache could therefore open an order at any price.
--
-- This migration moves the formula into Postgres, in one function,
-- `public.request_fare`, that reproduces `PricingEngine.estimate` exactly:
--
--   distance   raw     = base_fare + per_km × km + per_min × minutes
--              round   = raw × 1.85                    (trip_mode = round_trip)
--              stops   = + base_fare × 0.35 × n        (n extra stops)
--              surge   = × (1 + rate)                  (rate 0 by default)
--              total   = max(min_fare, value)          (clamped, then rounded)
--
--   hourly     hours   = max(1, ceil(minutes / 60))
--              total   = max(min_fare, hourly_rate × hours)
--              (a multi-destination trip with an hourly rate is billed by the
--               hour — pricing_engine.dart:62-78)
--
-- A BEFORE INSERT OR UPDATE trigger overwrites both price columns on every
-- write, so the numbers the client sends are ignored. Rows that belong to a
-- market order (`market_order_id is not null`) are left alone: `place_market_order`
-- (0006) stores the grocery delivery fee there, not a trip fare.
--
-- The hourly rate is resolved on the server from
-- `app_settings.vehicle_options` — the row the dashboard's vehicle page writes,
-- keyed `"<service code>:<variant>"` — then falls back to
-- `service_types.hourly_rate`, the same order `OrderDraft.hourlyRate` uses
-- (order_providers.dart:90-96).
--
-- Nothing here rewrites an existing row: historical prices stay as they are.
-- Idempotent and re-runnable: `create or replace`, `drop trigger if exists`.
--
-- Apply order: this file, then the Flutter change in order_submission.dart.
-- They must ship together — the app stops sending a price the moment this is
-- applied, and the trigger is what fills it back in.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. the formula, in one place ───────────────────────────────────────────
create or replace function public.request_fare(
  p_service      uuid,
  p_distance_km  numeric,
  p_duration_min numeric,
  p_trip_mode    public.trip_mode default 'one_way',
  p_extra_stops  integer          default 0,
  p_variant      text             default null,
  p_surge        numeric          default 0
) returns numeric
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  st       public.service_types%rowtype;
  v_km     numeric := greatest(coalesce(p_distance_km, 0), 0);
  v_min    numeric := greatest(coalesce(p_duration_min, 0), 0);
  v_stops  integer := greatest(coalesce(p_extra_stops, 0), 0);
  v_surge  numeric := greatest(coalesce(p_surge, 0), 0);
  v_rate   numeric := 0;
  v_hours  numeric;
  v_raw    numeric;
  v_value  numeric;
begin
  select * into st from public.service_types where id = p_service;
  if not found then
    raise exception 'SERVICE_TYPE_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- Admin hourly fare for this vehicle, when the dashboard set one.
  if p_variant is not null and length(btrim(p_variant)) > 0 then
    select coalesce((s.value -> (st.code || ':' || p_variant)) ->> 'hourly_rate', '0')::numeric
      into v_rate
      from public.app_settings s
     where s.key = 'vehicle_options';
  end if;
  v_rate := coalesce(v_rate, 0);
  if v_rate <= 0 then
    v_rate := coalesce(st.hourly_rate, 0);
  end if;

  -- multi-destination: hourly billing, every started hour, minimum one.
  if (p_trip_mode = 'multi_stop' or v_stops > 0) and v_rate > 0 then
    v_hours := greatest(1, ceil(v_min / 60.0));
    v_raw   := v_rate * v_hours;
    return round(greatest(coalesce(st.min_fare, 0), v_raw), 2);
  end if;

  v_raw   := coalesce(st.base_fare, 0)
             + coalesce(st.per_km, 0) * v_km
             + coalesce(st.per_min, 0) * v_min;
  v_value := v_raw;

  if p_trip_mode = 'round_trip' then
    v_value := v_value * 1.85;
  end if;
  if v_stops > 0 then
    v_value := v_value + coalesce(st.base_fare, 0) * 0.35 * v_stops;
  end if;
  if v_surge > 0 then
    v_value := v_value * (1 + v_surge);
  end if;

  return round(greatest(coalesce(st.min_fare, 0), v_value), 2);
end;
$$;

comment on function public.request_fare(uuid, numeric, numeric, public.trip_mode, integer, text, numeric) is
  'The customer fare, computed from service_types + app_settings.vehicle_options. '
  'Mirrors PricingEngine.estimate; the only writer of requests.suggested_price/rider_price since 0071.';

-- The old three-argument helper keeps its signature (0003 granted it to anon)
-- and now delegates, so there is exactly one formula in the database.
create or replace function public.suggest_price(
  p_service uuid, p_distance_km numeric, p_duration_min numeric
) returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select public.request_fare(p_service, p_distance_km, p_duration_min);
$$;

-- ── 2. the price is written by the database, never by the client ────────────
create or replace function public.requests_price_from_catalogue()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_stops integer := 0;
begin
  -- A market order carries the grocery delivery fee written by place_market_order.
  if new.market_order_id is not null then
    return new;
  end if;

  if jsonb_typeof(new.stops_json) = 'array' then
    v_stops := jsonb_array_length(new.stops_json);
  end if;

  new.suggested_price := public.request_fare(
    p_service      => new.service_type_id,
    p_duration_min => new.duration_min,
    p_distance_km  => new.distance_km,
    p_trip_mode    => new.trip_mode,
    p_extra_stops  => v_stops,
    p_variant      => new.variant,
    p_surge        => 0
  );
  new.rider_price := new.suggested_price;
  return new;
end;
$$;

drop trigger if exists trg_requests_price on public.requests;
create trigger trg_requests_price
  before insert or update of
    service_type_id, variant, distance_km, duration_min, trip_mode,
    stops_json, suggested_price, rider_price
  on public.requests
  for each row execute function public.requests_price_from_catalogue();

-- ── 3. the quote endpoint the app calls before it charges ───────────────────
revoke all on function public.request_fare(uuid, numeric, numeric, public.trip_mode, integer, text, numeric) from public;
grant execute on function public.request_fare(uuid, numeric, numeric, public.trip_mode, integer, text, numeric) to authenticated;

-- ── 4. verification (run by hand after applying) ────────────────────────────
-- a) the formula matches the app for a plain intra-city trip:
--    select public.request_fare(
--             (select id from service_types where code = 'inside_city'),
--             10, 25, 'one_way', 0, null, 0);
--    → base_fare + per_km*10 + per_min*25, clamped to min_fare.
--
-- b) a client cannot choose its own price any more:
--    insert into requests (rider_id, service_type_id, pickup_lat, pickup_lng,
--                          pickup_address, distance_km, duration_min,
--                          suggested_price, rider_price)
--    values (<your uid>, (select id from service_types where code='inside_city'),
--            30.0444, 31.2357, 'test', 10, 25, 1, 1)
--    returning suggested_price, rider_price;
--    → both equal the value from (a), not 1.
--
-- c) a market order still keeps its delivery fee:
--    select r.suggested_price, m.delivery_fee
--      from requests r join market_orders m on m.request_id = r.id
--     order by r.created_at desc limit 5;
--    → equal per row.
