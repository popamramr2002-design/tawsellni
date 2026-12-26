-- 20270329_fare_reads_the_class_row.sql
--
-- The per-class price matrix has never priced anything.
--
-- `service_vehicle_types` carries one row per (scope, class) with its own base,
-- per-km, per-minute and minimum — the table the panel's «مصفوفة الأسعار» edits —
-- and `resolved_class_fare()` reads it field by field with the service row as the
-- fallback. But nothing calls that function: `request_fare()`, which is what
-- charges the rider and what the insert trigger writes into `rider_price`, read
-- `service_types` only. Measured on 25 Dec: a 7 km, 20 minute inside-city trip
-- returned 77.50 for موتوسكيل, ملاكي, توك توك and فان alike.
--
-- So the fare now reads the row for the class the ride is requested in — the row
-- he edits — and nothing else changes:
--
--   * a class row with a price of its own wins, field by field;
--   * a class row that exists but is empty falls back to the service row;
--   * a scope that does not price classes at all (kitchen delivery, and any
--     service whose class rows carry no fares) keeps the old behaviour exactly;
--   * a scope that DOES price classes, asked for a real class that has no price,
--     refuses with CLASS_NOT_PRICED instead of quietly charging the service
--     price. A wrong number is worse than a clear refusal: the app already hides
--     a class with no fare (`ride_vehicles.dart`, `fareKnown`), so a refusal here
--     is a bug surfacing, not a customer blocked.

create or replace function public.request_fare(
  p_service uuid,
  p_distance_km numeric,
  p_duration_min numeric,
  p_trip_mode public.trip_mode default 'one_way',
  p_extra_stops integer default 0,
  p_variant text default null,
  p_surge numeric default 0
)
returns numeric
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  st             public.service_types%rowtype;
  cls            public.service_vehicle_types%rowtype;
  v_km           numeric := greatest(coalesce(p_distance_km, 0), 0);
  v_min          numeric := greatest(coalesce(p_duration_min, 0), 0);
  v_stops        integer := greatest(coalesce(p_extra_stops, 0), 0);
  v_surge        numeric := greatest(coalesce(p_surge, 0), 0);
  v_rate         numeric := 0;
  v_hours        numeric;
  v_raw          numeric;
  v_value        numeric;
  v_base         numeric;
  v_per_km       numeric;
  v_per_min      numeric;
  v_min_fare     numeric;
  v_scope_prices boolean := false;
begin
  select * into st from public.service_types where id = p_service;
  if not found then
    raise exception 'SERVICE_TYPE_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- The service's own numbers, then the class's where the class has some.
  v_base     := st.base_fare;
  v_per_km   := st.per_km;
  v_per_min  := st.per_min;
  v_min_fare := st.min_fare;

  if p_variant is not null and length(btrim(p_variant)) > 0 then
    select exists (
      select 1 from public.service_vehicle_types
       where service_type_id = p_service
         and active
         and (base_fare is not null or per_km is not null or per_min is not null or min_fare is not null)
    ) into v_scope_prices;

    select * into cls
      from public.service_vehicle_types
     where service_type_id = p_service
       and vehicle_type_key = btrim(p_variant)
       and active;

    if cls.vehicle_type_key is not null
       and (cls.base_fare is not null or cls.per_km is not null or cls.per_min is not null or cls.min_fare is not null) then
      v_base     := coalesce(cls.base_fare, st.base_fare);
      v_per_km   := coalesce(cls.per_km, st.per_km);
      v_per_min  := coalesce(cls.per_min, st.per_min);
      v_min_fare := coalesce(cls.min_fare, st.min_fare);
    elsif v_scope_prices
          and exists (select 1 from public.vehicle_types where key = btrim(p_variant)) then
      raise exception 'CLASS_NOT_PRICED'
        using errcode = 'P0002',
              detail = format('service=%s class=%s', p_service, p_variant);
    end if;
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
    return round(greatest(coalesce(v_min_fare, 0), v_raw), 2);
  end if;

  v_raw   := coalesce(v_base, 0)
             + coalesce(v_per_km, 0) * v_km
             + coalesce(v_per_min, 0) * v_min;
  v_value := v_raw;

  if p_trip_mode = 'round_trip' then
    v_value := v_value * 1.85;
  end if;

  if v_stops > 0 then
    v_value := v_value + coalesce(v_base, 0) * 0.35 * v_stops;
  end if;

  if v_surge > 0 then
    v_value := v_value * (1 + v_surge);
  end if;

  return round(greatest(coalesce(v_min_fare, 0), v_value), 2);
end;
$$;

comment on function public.request_fare(uuid, numeric, numeric, public.trip_mode, integer, text, numeric) is
  'The fare actually charged. Reads the class row in service_vehicle_types for p_variant (the row the panel edits), the service row where the class has no number of its own, and refuses with CLASS_NOT_PRICED when the scope prices classes and the class has no price.';
