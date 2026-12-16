-- Seed admin-managed minimum production years per vehicle type.
insert into public.app_settings (key, value)
values (
  'vehicle_min_years',
  jsonb_build_object(
    'scooter', 2009,
    'sedan', 2005,
    'suv', 2008,
    'pickup', 2006,
    'truck', 2007
  )
)
on conflict (key) do nothing;
