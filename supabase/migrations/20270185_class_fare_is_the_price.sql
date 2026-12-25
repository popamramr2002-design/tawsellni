-- ═══════════════════════════════════════════════════════════════════════════
-- 20270185_class_fare_is_the_price.sql — one class, five numbers, one place
-- ═══════════════════════════════════════════════════════════════════════════
-- «فان 18+9» could not be charged, and the reason was not a missing column.
-- The class row already carried base_fare, per_km and min_fare; the app ranks
-- it *last* — after `vehicle_details` and after the scope row — so a class
-- price never won while a scope row existed. The fix in the app is one order
-- change; the two numbers that had nowhere to live are these.
--
-- So the class row becomes the complete record: base, per_km, per_min, min_fare
-- and hourly. Every column stays nullable, and NULL means exactly one thing —
-- «not set for this class, take the scope's» — which is what keeps tonight's
-- prices untouched: no row is seeded, no value is written.
--
-- `resolved_class_fare` answers the panel's question the way the app must be
-- changed to answer it: the class value where it has one, the scope's where it
-- does not, and which layer each number came from. Nothing guesses.
begin;

alter table public.service_vehicle_types
  add column if not exists per_min numeric,
  add column if not exists hourly_rate numeric;

alter table public.service_vehicle_types
  drop constraint if exists service_vehicle_types_fare_non_negative;
alter table public.service_vehicle_types
  add constraint service_vehicle_types_fare_non_negative check (
    (base_fare      is null or base_fare      >= 0) and
    (per_km         is null or per_km         >= 0) and
    (per_min        is null or per_min        >= 0) and
    (min_fare       is null or min_fare       >= 0) and
    (hourly_rate    is null or hourly_rate    >= 0)
  );

comment on column public.service_vehicle_types.per_min is
  'سعر الدقيقة لهذه الفئة. NULL = خُد سعر النطاق من service_types.';
comment on column public.service_vehicle_types.hourly_rate is
  'سعر الساعة لهذه الفئة. NULL = خُد سعر النطاق من service_types.';

create or replace function public.resolved_class_fare(
  p_service_type uuid,
  p_vehicle_type_key text
) returns jsonb
language sql
stable
set search_path to 'public'
as $function$
  with z as (
    select base_fare, per_km, per_min, min_fare, hourly_rate
      from public.service_types
     where id = p_service_type
  ), c as (
    select base_fare, per_km, per_min, min_fare, hourly_rate
      from public.service_vehicle_types
     where service_type_id = p_service_type
       and vehicle_type_key = p_vehicle_type_key
  )
  select jsonb_build_object(
    'ok', exists (select 1 from z),
    'class_priced', exists (
      select 1 from c
       where base_fare is not null or per_km is not null or per_min is not null
          or min_fare is not null or hourly_rate is not null
    ),
    'fare', jsonb_build_object(
      'base_fare',   coalesce((select base_fare   from c), (select base_fare   from z)),
      'per_km',      coalesce((select per_km      from c), (select per_km      from z)),
      'per_min',     coalesce((select per_min     from c), (select per_min     from z)),
      'min_fare',    coalesce((select min_fare    from c), (select min_fare    from z)),
      'hourly_rate', coalesce((select hourly_rate from c), (select hourly_rate from z))
    ),
    'source', jsonb_build_object(
      'base_fare',   case when (select base_fare   from c) is not null then 'class'
                          when (select base_fare   from z) is not null then 'zone' else 'none' end,
      'per_km',      case when (select per_km      from c) is not null then 'class'
                          when (select per_km      from z) is not null then 'zone' else 'none' end,
      'per_min',     case when (select per_min     from c) is not null then 'class'
                          when (select per_min     from z) is not null then 'zone' else 'none' end,
      'min_fare',    case when (select min_fare    from c) is not null then 'class'
                          when (select min_fare    from z) is not null then 'zone' else 'none' end,
      'hourly_rate', case when (select hourly_rate from c) is not null then 'class'
                          when (select hourly_rate from z) is not null then 'zone' else 'none' end
    )
  );
$function$;

comment on function public.resolved_class_fare(uuid, text) is
  'السعر الفعلي لفئة داخل نطاق: قيمة الفئة لو موجودة، وإلا قيمة النطاق، ومع كل رقم من فين جاي.';

commit;
