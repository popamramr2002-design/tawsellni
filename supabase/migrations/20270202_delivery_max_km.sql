-- How far a delivery is allowed to go, and the number the panel owns.
--
-- Outside a region the fee grows by the kilometre, so the old refusal — no
-- region, no طازة — is the wrong rule: it refused a 3 km delivery and allowed
-- nothing at 20. But an order 30 km away is a mistake, not a service, so there
-- is one ceiling instead, and it is a panel row like every other price:
--
--   key: delivery_max_km, value: 15 (a number), category pricing
--
-- `delivery_quote` now answers `max_km` and `beyond_max` beside the fee, so the
-- app and the server read the ceiling from one place instead of each carrying a
-- constant. The quote still prices the order it is given: refusing is the
-- caller's decision, and both callers have to make it on the same number.

insert into public.app_settings (key, value, value_type, category, label_ar, description_ar, min_value, max_value, is_public)
values (
  'delivery_max_km',
  '15'::jsonb,
  'number',
  'pricing',
  'أقصى مسافة توصيل',
  'أبعد مسافة يقبلها التوصيل خارج المناطق، بالكيلومتر.',
  1,
  200,
  true
)
on conflict (key) do update set value = excluded.value, updated_at = now();

create or replace function public.delivery_max_km()
returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select case
              when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric
              when value #>> '{}' ~ '^-?[0-9]+(\.[0-9]+)?$' then (value #>> '{}')::numeric
            end
       from public.app_settings where key = 'delivery_max_km'),
    15);
$$;

grant execute on function public.delivery_max_km() to authenticated;

create or replace function public.delivery_quote(
  p_lat double precision,
  p_lng double precision,
  p_source_lat double precision default null,
  p_source_lng double precision default null
) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_zones jsonb;
  v_zone_name text;
  v_zone_fee numeric;
  v_src_lat double precision;
  v_src_lng double precision;
  v_km numeric;
  v_min int;
  v_rates jsonb;
  v_max numeric;
begin
  select case
           when jsonb_typeof(value) = 'array' then value
           else coalesce(value -> 'zones', '[]'::jsonb)
         end
    into v_zones
    from public.app_settings where key = 'market_zones';
  v_zones := coalesce(v_zones, '[]'::jsonb);

  if p_lat is not null and p_lng is not null then
    -- 1. Inside a region he drew: its own fixed fee. Nothing to measure, and
    --    nothing that changes when fuel does.
    select z ->> 'name', nullif(z ->> 'delivery_fee', '')::numeric
      into v_zone_name, v_zone_fee
      from jsonb_array_elements(v_zones) z
     where coalesce((z ->> 'active')::boolean, true)
       and (z ->> 'lat') ~ '^-?[0-9]+(\.[0-9]+)?$'
       and (z ->> 'lng') ~ '^-?[0-9]+(\.[0-9]+)?$'
       and public.geo_km(p_lat, p_lng,
             (z ->> 'lat')::double precision,
             (z ->> 'lng')::double precision)
           <= coalesce(nullif(z ->> 'radius_km', '')::double precision, 4)
     order by public.geo_km(p_lat, p_lng,
                (z ->> 'lat')::double precision,
                (z ->> 'lng')::double precision)
     limit 1;

    if found and v_zone_fee is not null then
      return jsonb_build_object(
        'priced_by', 'zone', 'zone', v_zone_name, 'fee', v_zone_fee,
        'distance_km', null, 'minutes', null,
        'max_km', null, 'beyond_max', false);
    end if;

    -- 2. Outside every region: measured from the kitchen when we know her door,
    --    otherwise from the nearest region centre.
    v_src_lat := p_source_lat;
    v_src_lng := p_source_lng;
    if v_src_lat is null or v_src_lng is null then
      select (z ->> 'lat')::double precision, (z ->> 'lng')::double precision
        into v_src_lat, v_src_lng
        from jsonb_array_elements(v_zones) z
       where coalesce((z ->> 'active')::boolean, true)
         and (z ->> 'lat') ~ '^-?[0-9]+(\.[0-9]+)?$'
         and (z ->> 'lng') ~ '^-?[0-9]+(\.[0-9]+)?$'
       order by public.geo_km(p_lat, p_lng,
                  (z ->> 'lat')::double precision,
                  (z ->> 'lng')::double precision)
       limit 1;
    end if;

    if v_src_lat is not null and v_src_lng is not null then
      v_rates := public.delivery_rates();
      v_max := public.delivery_max_km();
      -- Rounded before it prices, so the fee can be reproduced from the two
      -- numbers the order stores.
      v_km := round(public.geo_km(v_src_lat, v_src_lng, p_lat, p_lng)::numeric, 2);
      v_min := round(v_km / nullif((v_rates ->> 'avg_kmh')::numeric, 0) * 60)::int;
      return jsonb_build_object(
        'priced_by', 'distance',
        'zone', null,
        'fee', round((v_rates ->> 'base')::numeric
                     + (v_rates ->> 'per_km')::numeric * v_km
                     + (v_rates ->> 'per_minute')::numeric * v_min, 2),
        'distance_km', v_km,
        'minutes', v_min,
        'source_lat', v_src_lat,
        'source_lng', v_src_lng,
        'max_km', v_max,
        'beyond_max', (v_km > v_max));
    end if;
  end if;

  -- 3. No point on the address at all: the first active region's fee, which is
  --    what checkout quoted before any of this existed.
  select nullif(z ->> 'delivery_fee', '')::numeric
    into v_zone_fee
    from jsonb_array_elements(v_zones) z
   where coalesce((z ->> 'active')::boolean, true)
   limit 1;
  return jsonb_build_object(
    'priced_by', 'fallback', 'zone', null, 'fee', coalesce(v_zone_fee, 15),
    'distance_km', null, 'minutes', null,
    'max_km', null, 'beyond_max', false);
exception when others then
  return jsonb_build_object(
    'priced_by', 'fallback', 'zone', null, 'fee', 15,
    'distance_km', null, 'minutes', null,
    'max_km', null, 'beyond_max', false);
end $$;

grant execute on function public.delivery_quote(double precision, double precision, double precision, double precision) to authenticated;
