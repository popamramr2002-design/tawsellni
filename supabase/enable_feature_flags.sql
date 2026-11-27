-- Turn the Step 6 (ride), Step 7 (shipping), Step 9 (school) and Step 10
-- (captain) screens on for a database.
--
-- Run in the Supabase dashboard → SQL Editor (service role bypasses the
-- admin-only policy on app_settings). The app reads these keys at startup
-- through FeatureFlags.applyRemote(); a missing row keeps the default (false).
--
-- Every screen is still demo-backed until the real backend is verified —
-- see tech_debt.md DEBT-011 / DEBT-012.

-- ---------- enable ----------
insert into public.app_settings (key, value) values
  ('ride_booking_enabled',  'true'::jsonb),
  ('ride_tracking_enabled', 'true'::jsonb),
  ('ride_chat_enabled',     'true'::jsonb),
  ('ride_rating_enabled',   'true'::jsonb),
  ('ship_booking_enabled',  'true'::jsonb),
  ('ship_tracking_enabled', 'true'::jsonb),
  ('grocery_enabled',       'true'::jsonb),
  ('grocery_tracking_enabled', 'true'::jsonb),
  ('school_parent_enabled',   'true'::jsonb),
  ('school_tracking_enabled', 'true'::jsonb),
  ('school_captain_enabled',  'true'::jsonb),
  ('captain_pin_enabled',       'true'::jsonb),
  ('captain_trip_enabled',      'true'::jsonb),
  ('captain_vehicle_enabled',   'true'::jsonb),
  ('captain_stats_enabled',     'true'::jsonb),
  ('captain_withdraw_enabled',  'true'::jsonb),
  ('captain_dashboard_enabled', 'true'::jsonb),
  ('realtime_enabled',      'true'::jsonb)
on conflict (key) do update
  set value = excluded.value,
      updated_at = now();

-- ---------- check ----------
select key, value
from public.app_settings
where key in (
  'ride_booking_enabled',
  'ride_tracking_enabled',
  'ride_chat_enabled',
  'ride_rating_enabled',
  'ship_booking_enabled',
  'ship_tracking_enabled',
  'grocery_enabled',
  'grocery_tracking_enabled',
  'school_parent_enabled',
  'school_tracking_enabled',
  'school_captain_enabled',
  'captain_pin_enabled',
  'captain_trip_enabled',
  'captain_vehicle_enabled',
  'captain_stats_enabled',
  'captain_withdraw_enabled',
  'captain_dashboard_enabled',
  'realtime_enabled'
)
order by key;

-- ---------- rollback (run this block instead to hide them again) ----------
-- update public.app_settings
--    set value = 'false'::jsonb, updated_at = now()
--  where key in (
--    'ride_booking_enabled', 'ride_tracking_enabled', 'ride_chat_enabled',
--    'ride_rating_enabled', 'ship_booking_enabled', 'ship_tracking_enabled',
--    'grocery_enabled', 'grocery_tracking_enabled',
--    'school_parent_enabled', 'school_tracking_enabled',
--    'school_captain_enabled', 'captain_pin_enabled', 'captain_trip_enabled',
--    'captain_vehicle_enabled', 'captain_stats_enabled',
--    'captain_withdraw_enabled', 'captain_dashboard_enabled'
--  );
