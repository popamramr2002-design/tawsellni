-- Remove leaked setting keys written into `service_types.variants` (vehicle
-- names that contain ':', like `inside_city:موتوسيكل`) and the matching
-- `vehicle_options` / `vehicle_details` entries. A leaked name was rendered as
-- a separate vehicle in the app and could not be hidden from the dashboard.
update public.service_types
set variants = (
  select coalesce(array_agg(v order by ord), array[]::text[])
  from unnest(coalesce(variants, array[]::text[])) with ordinality as t(v, ord)
  where position(':' in v) = 0
)
where exists (
  select 1 from unnest(coalesce(variants, array[]::text[])) v where position(':' in v) > 0
);

update public.app_settings
set value = coalesce((
  select jsonb_object_agg(e.k, e.v)
  from jsonb_each(value) as e(k, v)
  where (length(e.k) - length(replace(e.k, ':', ''))) <= 1
), '{}'::jsonb)
where key in ('vehicle_options', 'vehicle_details')
  and jsonb_typeof(value) = 'object';
