-- توصّلني — migration verification.
--
-- Run this whole file on the target database AFTER applying 0001…0032 in order:
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/verify_migrations.sql
--
-- Every row is one object the migrations promise. `status` must be OK for all of
-- them; the second result set (`schema_ready = 1`) is what CI should assert on.
-- Nothing here writes data.

with checks(kind, name, ok) as (
  -- ---------- tables (0001…0029) ----------
  select 'table', 'public.cities', to_regclass('public.cities') is not null
  union all select 'table', 'public.users', to_regclass('public.users') is not null
  union all select 'table', 'public.requests', to_regclass('public.requests') is not null
  union all select 'table', 'public.offers', to_regclass('public.offers') is not null
  union all select 'table', 'public.trips', to_regclass('public.trips') is not null
  union all select 'table', 'public.app_settings', to_regclass('public.app_settings') is not null
  union all select 'table', 'public.topup_requests', to_regclass('public.topup_requests') is not null
  union all select 'table', 'public.withdrawal_requests', to_regclass('public.withdrawal_requests') is not null
  union all select 'table', 'public.posts', to_regclass('public.posts') is not null
  union all select 'table', 'public.schools', to_regclass('public.schools') is not null
  union all select 'table', 'public.school_subscriptions', to_regclass('public.school_subscriptions') is not null
  union all select 'table', 'public.user_safety_settings', to_regclass('public.user_safety_settings') is not null
  union all select 'table', 'public.emergency_alerts', to_regclass('public.emergency_alerts') is not null
  union all select 'table', 'public.governorates', to_regclass('public.governorates') is not null
  union all select 'table', 'public.neighborhoods', to_regclass('public.neighborhoods') is not null
  union all select 'table', 'public.linked_areas', to_regclass('public.linked_areas') is not null
  union all select 'table', 'public.services', to_regclass('public.services') is not null
  union all select 'table', 'public.school_routes', to_regclass('public.school_routes') is not null
  union all select 'table', 'public.students', to_regclass('public.students') is not null
  union all select 'table', 'public.school_invoices', to_regclass('public.school_invoices') is not null
  union all select 'table', 'public.payment_methods', to_regclass('public.payment_methods') is not null
  union all select 'table', 'public.messages', to_regclass('public.messages') is not null

  -- ---------- columns: 0023 theme ----------
  union all select 'column', 'app_settings.font_family', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'font_family')
  union all select 'column', 'app_settings.font_scale', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'font_scale')
  union all select 'column', 'app_settings.font_size_preset', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'font_size_preset')
  union all select 'column', 'app_settings.tier_color_intra', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'tier_color_intra')
  union all select 'column', 'app_settings.tier_color_inter', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'tier_color_inter')
  union all select 'column', 'app_settings.tier_color_travel', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'tier_color_travel')
  union all select 'column', 'app_settings.admin_accent_color', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'admin_accent_color')

  -- ---------- columns: 0024 safety ----------
  union all select 'column', 'user_safety_settings.share_trip_link', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'share_trip_link')
  union all select 'column', 'user_safety_settings.share_live_location', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'share_live_location')
  union all select 'column', 'user_safety_settings.notify_trusted_contacts', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'notify_trusted_contacts')
  union all select 'column', 'user_safety_settings.auto_call_emergency', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'auto_call_emergency')
  union all select 'column', 'user_safety_settings.hide_phone_number', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'hide_phone_number')
  union all select 'column', 'user_safety_settings.require_ride_pin', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'require_ride_pin')
  union all select 'column', 'user_safety_settings.record_audio', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'record_audio')
  union all select 'column', 'user_safety_settings.night_safety_checks', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'night_safety_checks')
  union all select 'column', 'user_safety_settings.verified_captains_only', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'verified_captains_only')
  union all select 'column', 'user_safety_settings.share_eta', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'share_eta')
  union all select 'column', 'user_safety_settings.sos_on_route_deviation', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'sos_on_route_deviation')
  union all select 'column', 'user_safety_settings.emergency_contacts', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'emergency_contacts')

  -- ---------- columns: 0025 tiers / locations ----------
  union all select 'column', 'requests.tier', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'tier')
  union all select 'column', 'requests.safety_snapshot', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'safety_snapshot')
  union all select 'column', 'requests.ride_pin', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'ride_pin')
  union all select 'column', 'requests.audio_recording_url', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'audio_recording_url')
  union all select 'column', 'requests.shared_with', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'shared_with')
  union all select 'column', 'requests.sos_triggered_at', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'sos_triggered_at')

  -- ---------- columns: 0027 school prices ----------
  union all select 'column', 'schools.logo_url', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'logo_url')
  union all select 'column', 'schools.phone', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'phone')
  union all select 'column', 'schools.monthly_price', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'monthly_price')
  union all select 'column', 'schools.quarterly_price', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'quarterly_price')
  union all select 'column', 'schools.annual_price', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'annual_price')
  union all select 'column', 'schools.sibling_discount_second', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'sibling_discount_second')
  union all select 'column', 'schools.sibling_discount_third', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'sibling_discount_third')
  union all select 'column', 'schools.registration_fee', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'schools' and c.column_name = 'registration_fee')

  -- ---------- columns: 0028 payment switches ----------
  union all select 'column', 'app_settings.payment_vodafone', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_vodafone')
  union all select 'column', 'app_settings.payment_orange', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_orange')
  union all select 'column', 'app_settings.payment_etisalat', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_etisalat')
  union all select 'column', 'app_settings.payment_we', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_we')
  union all select 'column', 'app_settings.payment_instapay', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_instapay')
  union all select 'column', 'app_settings.payment_fawry', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_fawry')
  union all select 'column', 'app_settings.payment_visa', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_visa')
  union all select 'column', 'app_settings.payment_mastercard', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_mastercard')
  union all select 'column', 'app_settings.payment_meeza', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_meeza')
  union all select 'column', 'app_settings.payment_apple', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_apple')
  union all select 'column', 'app_settings.payment_google', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_google')
  union all select 'column', 'app_settings.payment_cash', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_cash')
  union all select 'column', 'app_settings.payment_wallet', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_wallet')
  union all select 'column', 'app_settings.payment_valu', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_valu')
  union all select 'column', 'app_settings.payment_points', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'app_settings' and c.column_name = 'payment_points')

  -- ---------- columns: 0031 / 0032 debt ----------
  union all select 'column', 'requests.ride_pin_attempts', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'ride_pin_attempts')
  union all select 'column', 'requests.ride_pin_locked_until', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'requests' and c.column_name = 'ride_pin_locked_until')
  union all select 'column', 'service_types.service_id', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'service_types' and c.column_name = 'service_id')
  union all select 'column', 'users.gender', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'users' and c.column_name = 'gender')
  union all select 'column', 'user_safety_settings.female_driver_only', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'user_safety_settings' and c.column_name = 'female_driver_only')
  union all select 'column', 'captain_profiles.is_female_verified', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'captain_profiles' and c.column_name = 'is_female_verified')
  union all select 'column', 'captain_profiles.female_verification_doc_url', exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'captain_profiles' and c.column_name = 'female_verification_doc_url')

  -- ---------- feature flags ----------
  union all select 'seed', 'app_settings.use_new_shells=false', exists (select 1 from public.app_settings where key = 'use_new_shells' and value = 'false'::jsonb)
  union all select 'seed', 'app_settings.safety_panel_enabled=false', exists (select 1 from public.app_settings where key = 'safety_panel_enabled' and value = 'false'::jsonb)
  union all select 'seed', 'services.ride', exists (select 1 from public.services where code = 'ride')
  union all select 'seed', 'services.ship', exists (select 1 from public.services where code = 'ship')
  union all select 'seed', 'services.grocery', exists (select 1 from public.services where code = 'grocery')
  union all select 'seed', 'services.school', exists (select 1 from public.services where code = 'school')
  union all select 'seed', 'payment_methods 15 rows', (select count(*) from public.payment_methods) = 15

  -- ---------- indexes ----------
  union all select 'index', 'requests_status_created_idx', to_regclass('public.requests_status_created_idx') is not null
  union all select 'index', 'offers_request_id_idx', to_regclass('public.offers_request_id_idx') is not null
  union all select 'index', 'notifications_user_unread_idx', to_regclass('public.notifications_user_unread_idx') is not null
  union all select 'index', 'messages_order_created_idx', to_regclass('public.messages_order_created_idx') is not null
  union all select 'index', 'requests_tier_idx', to_regclass('public.requests_tier_idx') is not null
  union all select 'index', 'service_types_service_idx', to_regclass('public.service_types_service_idx') is not null
  union all select 'index', 'captain_profiles_female_idx', to_regclass('public.captain_profiles_female_idx') is not null
  union all select 'index', 'neighborhoods_governorate_name_key', to_regclass('public.neighborhoods_governorate_name_key') is not null

  -- ---------- triggers ----------
  union all select 'trigger', 'user_safety_settings_updated_at', exists (select 1 from pg_trigger t join pg_class r on r.oid = t.tgrelid where r.relname = 'user_safety_settings' and t.tgname = 'user_safety_settings_updated_at')
  union all select 'trigger', 'services_updated_at', exists (select 1 from pg_trigger t join pg_class r on r.oid = t.tgrelid where r.relname = 'services' and t.tgname = 'services_updated_at')
  union all select 'trigger', 'payment_methods_updated_at', exists (select 1 from pg_trigger t join pg_class r on r.oid = t.tgrelid where r.relname = 'payment_methods' and t.tgname = 'payment_methods_updated_at')
  union all select 'trigger', 'students_updated_at', exists (select 1 from pg_trigger t join pg_class r on r.oid = t.tgrelid where r.relname = 'students' and t.tgname = 'students_updated_at')
  union all select 'trigger', 'school_routes_updated_at', exists (select 1 from pg_trigger t join pg_class r on r.oid = t.tgrelid where r.relname = 'school_routes' and t.tgname = 'school_routes_updated_at')

  -- ---------- RPCs ----------
  union all select 'function', 'is_parent()', exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'is_parent')
  union all select 'function', 'eligible_captains_for_ride(uuid,uuid)', exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'eligible_captains_for_ride')
  union all select 'function', 'accept_school_line(uuid)', exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'accept_school_line')
  union all select 'function', 'admin_overview()', exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'admin_overview')

  -- ---------- RLS enabled ----------
  union all select 'rls', 'user_safety_settings', exists (select 1 from pg_class c where c.relname = 'user_safety_settings' and c.relrowsecurity)
  union all select 'rls', 'emergency_alerts', exists (select 1 from pg_class c where c.relname = 'emergency_alerts' and c.relrowsecurity)
  union all select 'rls', 'governorates', exists (select 1 from pg_class c where c.relname = 'governorates' and c.relrowsecurity)
  union all select 'rls', 'neighborhoods', exists (select 1 from pg_class c where c.relname = 'neighborhoods' and c.relrowsecurity)
  union all select 'rls', 'linked_areas', exists (select 1 from pg_class c where c.relname = 'linked_areas' and c.relrowsecurity)
  union all select 'rls', 'services', exists (select 1 from pg_class c where c.relname = 'services' and c.relrowsecurity)
  union all select 'rls', 'school_routes', exists (select 1 from pg_class c where c.relname = 'school_routes' and c.relrowsecurity)
  union all select 'rls', 'students', exists (select 1 from pg_class c where c.relname = 'students' and c.relrowsecurity)
  union all select 'rls', 'school_invoices', exists (select 1 from pg_class c where c.relname = 'school_invoices' and c.relrowsecurity)
  union all select 'rls', 'payment_methods', exists (select 1 from pg_class c where c.relname = 'payment_methods' and c.relrowsecurity)
  union all select 'rls', 'messages', exists (select 1 from pg_class c where c.relname = 'messages' and c.relrowsecurity)

  -- ---------- policies ----------
  union all select 'policy', 'user_safety_settings: owners read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'user_safety_settings' and policyname = 'owners read their safety settings')
  union all select 'policy', 'user_safety_settings: owners write', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'user_safety_settings' and policyname = 'owners update their safety settings')
  union all select 'policy', 'emergency_alerts: owners read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'emergency_alerts' and policyname = 'owners read their alerts')
  union all select 'policy', 'emergency_alerts: admins', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'emergency_alerts' and policyname = 'admins handle alerts')
  union all select 'policy', 'services: active read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'services' and policyname = 'active services readable')
  union all select 'policy', 'services: admins', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'services' and policyname = 'admins manage services')
  union all select 'policy', 'payment_methods: active read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'payment_methods' and policyname = 'active payment methods readable')
  union all select 'policy', 'payment_methods: admins', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'payment_methods' and policyname = 'admins manage payment methods')
  union all select 'policy', 'students: guardians read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'students' and policyname = 'guardians read their students')
  union all select 'policy', 'invoices: guardians read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'school_invoices' and policyname = 'guardians read their invoices')
  union all select 'policy', 'messages: parties read', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'messages' and policyname = 'order parties read messages')
  union all select 'policy', 'messages: parties send', exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'messages' and policyname = 'order parties send messages')
  union all select 'view', 'shipments_v: exists', exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relname = 'shipments_v' and c.relkind = 'v')
  union all select 'view', 'shipments_v: security_invoker', exists (select 1 from pg_class where relname = 'shipments_v' and 'security_invoker=true' = any(reloptions))

  -- ---------- 0043…0046 (Phase 12 Part F) ----------
  union all select 'function', 'captain_accept_request: one overload',
    (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public' and p.proname = 'captain_accept_request') = 1
  union all select 'function', 'captain_accept_request: female_driver_required',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public' and p.proname = 'captain_accept_request'
               and p.prosrc like '%female_driver_required%')
  union all select 'extension', 'postgis', exists (select 1 from pg_extension where extname = 'postgis')
  union all select 'column', 'captain_profiles.current_lat',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'captain_profiles' and column_name = 'current_lat')
  union all select 'column', 'captain_profiles.current_lng',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'captain_profiles' and column_name = 'current_lng')
  union all select 'column', 'captain_profiles.is_online',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'captain_profiles' and column_name = 'is_online')
  union all select 'column', 'captain_profiles.current_location (generated)',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'captain_profiles' and column_name = 'current_location' and is_generated = 'ALWAYS')
  union all select 'index', 'idx_captains_location_gist', to_regclass('public.idx_captains_location_gist') is not null
  union all select 'function', 'nearby_captains(double,double,int)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'nearby_captains')
  union all select 'function', 'captain_set_location(double,double,boolean)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'captain_set_location')
  union all select 'table', 'public.idempotency_keys', to_regclass('public.idempotency_keys') is not null
  union all select 'table', 'public.audit_logs', to_regclass('public.audit_logs') is not null
  union all select 'table', 'public.fraud_alerts', to_regclass('public.fraud_alerts') is not null
  union all select 'table', 'public.user_two_factor', to_regclass('public.user_two_factor') is not null
  union all select 'column', 'requests.idempotency_key',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'requests' and column_name = 'idempotency_key')
  union all select 'column', 'users.two_factor_enabled',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'users' and column_name = 'two_factor_enabled')
  union all select 'index', 'requests_rider_idempotency_key', to_regclass('public.requests_rider_idempotency_key') is not null
  union all select 'index', 'fraud_alerts_open_key', to_regclass('public.fraud_alerts_open_key') is not null
  union all select 'function', 'idempotency_claim(text,text)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'idempotency_claim')
  union all select 'function', 'cleanup_old_data()',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'cleanup_old_data')
  union all select 'function', 'admin_2fa_status()',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'admin_2fa_status')
  union all select 'trigger', 'trg_audit_services', exists (select 1 from pg_trigger where tgname = 'trg_audit_services')
  union all select 'trigger', 'trg_audit_promo', exists (select 1 from pg_trigger where tgname = 'trg_audit_promo')
  union all select 'rls', 'audit_logs', exists (select 1 from pg_class where relname = 'audit_logs' and relrowsecurity)
  union all select 'rls', 'fraud_alerts', exists (select 1 from pg_class where relname = 'fraud_alerts' and relrowsecurity)
  union all select 'rls', 'user_two_factor', exists (select 1 from pg_class where relname = 'user_two_factor' and relrowsecurity)
  union all select 'policy', 'audit_logs: admin all',
    exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'audit_logs' and policyname = 'audit_admin_all')
  union all select 'policy', 'audit_logs: user own',
    exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'audit_logs' and policyname = 'audit_user_own')
  union all select 'policy', 'fraud_alerts: admin all',
    exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'fraud_alerts' and policyname = 'fraud_admin_all')
  union all select 'policy', 'user_two_factor: no policies',
    not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'user_two_factor')
  union all select 'grant', 'authenticated cannot read user_two_factor',
    not has_table_privilege('authenticated', 'public.user_two_factor', 'SELECT')
  union all select 'column', 'users.deleted_at',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'users' and column_name = 'deleted_at')
  union all select 'function', 'is_admin_role()',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'is_admin_role')
  union all select 'function', 'admin_2fa_verify(text)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'admin_2fa_verify')
  union all select 'function', 'delete_my_account(text)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'delete_my_account')
  union all select 'function', 'purge_deleted_accounts(int)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'purge_deleted_accounts')
)
select kind, name, ok, case when ok then 'OK' else 'MISSING' end as status
  from checks
 order by ok, kind, name;

-- Second result set: schema sanity — must return 1.
select (to_regclass('public.app_settings') is not null)::int as schema_ready;
