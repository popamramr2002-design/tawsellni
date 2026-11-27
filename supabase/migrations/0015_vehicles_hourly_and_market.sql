-- Vehicles can now be billed by the hour when the rider chooses more than one
-- destination. The admin overrides the value per vehicle card
-- (`vehicle_options` in app_settings); this column is the catalogue default.
alter table service_types
  add column if not exists hourly_rate numeric not null default 0;

-- Grocery products get the optional marketing copy the admin edits in طازة.
alter table market_products
  add column if not exists description text;

-- Seed sensible hourly fares so a fresh database charges by the hour straight
-- away instead of falling back to the per-kilometre fare.
update service_types set hourly_rate = 90 where hourly_rate = 0 and code = 'inside_city';
update service_types set hourly_rate = 140 where hourly_rate = 0 and code = 'intercity';
update service_types set hourly_rate = 180 where hourly_rate = 0 and code = 'freight';
update service_types set hourly_rate = 120 where hourly_rate = 0 and code = 'parcel';
