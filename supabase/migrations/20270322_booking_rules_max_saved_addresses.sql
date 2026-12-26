-- ═══════════════════════════════════════════════════════════════════════════
-- 20270322_booking_rules_max_saved_addresses.sql — the address limit is a
-- setting, not a number in the app
-- ═══════════════════════════════════════════════════════════════════════════
-- His rule, item 72 of the agreement list: «حد العناوين من البانل مش رقم في
-- الكود».
--
-- The app carried `DeliveryAddress.maxAddresses = 3`. It now reads
-- `app_settings.booking_rules.max_saved_addresses`, through the row the rider
-- flow already reads for `max_extra_stops`, `shipment_notes_min_chars`,
-- `default_payment_method` and `geocoder_host` — the same read
-- (`BookingRules.applyRemote()`) at startup and on every home refresh, so a
-- changed limit applies without a release.
--
-- Which key, and why not a new row: `booking_rules` is already the rider's own
-- booking-rules row and already answers "how many stops may this trip have".
-- "How many addresses may this account keep" is the same kind of question about
-- the same screen, so it belongs in the same object; a second row would be a
-- second place to look for a number that governs one form.
--
-- 3 is written here so that applying this file changes nothing for anybody: the
-- app shipped with 3, and the operator moves it when he wants a different number.
-- The app clamps whatever it reads to 1..20 and keeps its last known value when
-- the read fails, so a bad row cannot lock a rider out of their own address book.
-- ═══════════════════════════════════════════════════════════════════════════

update public.app_settings
   set value = jsonb_set(
         coalesce(value, '{}'::jsonb),
         '{max_saved_addresses}',
         to_jsonb(3),
         true
       ),
       updated_at = now()
 where key = 'booking_rules'
   and not jsonb_exists(coalesce(value, '{}'::jsonb), 'max_saved_addresses');

-- A database that never had the row at all still gets a usable one.
insert into public.app_settings
  (key, value, value_type, category, label_ar, description_ar, is_public)
select
  'booking_rules',
  jsonb_build_object(
    'max_extra_stops', 5,
    'max_saved_addresses', 3,
    'default_payment_method', 'cash',
    'shipment_notes_min_chars', 10
  ),
  'json', 'booking', 'قواعد الحجز',
  'أقصى عدد نقاط إضافية في المشوار، وأقصى عدد عناوين محفوظة للحساب، وطريقة الدفع الافتراضية، وأقل عدد حروف لوصف الشحنة.',
  true
 where not exists (select 1 from public.app_settings where key = 'booking_rules');

do $$
declare
  v_limit text;
begin
  select value ->> 'max_saved_addresses' into v_limit
    from public.app_settings where key = 'booking_rules';

  if v_limit is null then
    raise exception 'booking_rules.max_saved_addresses is missing after the update';
  end if;
end $$;
