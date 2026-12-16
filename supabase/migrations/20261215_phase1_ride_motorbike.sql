-- Phase 1 launch (prepared, not applied yet):
--   * passenger transport only (service `ride`),
--   * motorbike only (`scooter`) inside the booking screen,
--   * admin show/hide of `services.active` stays the single switch and is
--     mirrored to `service_types.active` for pricing/legacy screens.
--
-- Safe to re-run. Does not delete any row.

-- ---------- 1. services.active -> service_types.active ----------
create or replace function public.sync_service_type_active()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.service_types
     set active = new.active,
         updated_at = now()
   where service_id = new.id
     and active is distinct from new.active;
  return new;
end $$;

drop trigger if exists services_sync_active on public.services;
create trigger services_sync_active
  after update of active on public.services
  for each row execute function public.sync_service_type_active();

-- ---------- 2. naming for the first launch ----------
update public.service_types set name = 'موتوسيكل' where code = 'scooter';

update public.services
   set name_ar = 'توصيل الركاب',
       description = 'توصيل الركاب بالدراجة النارية (موتوسيكل) داخل المدينة'
 where code = 'ride';

-- ---------- 3. only the ride service is visible first ----------
update public.services set active = (code = 'ride');
update public.service_types set active = (code in ('inside_city', 'scooter'));

-- ---------- 4. only the motorbike vehicle is offered first ----------
insert into public.app_settings (key, value)
values (
  'vehicle_options',
  jsonb_build_object(
    'ride:scooter',  jsonb_build_object('visible', true,  'hourly_rate', 0),
    'ride:private',  jsonb_build_object('visible', false, 'hourly_rate', 0),
    'ride:tricycle', jsonb_build_object('visible', false, 'hourly_rate', 0),
    'ride:van',      jsonb_build_object('visible', false, 'hourly_rate', 0),
    'ride:bus',      jsonb_build_object('visible', false, 'hourly_rate', 0)
  )
)
on conflict (key) do update
  set value = excluded.value,
      updated_at = now();

update public.app_settings
   set value = '"mvp"'::jsonb,
       updated_at = now()
 where key = 'launch_phase';
