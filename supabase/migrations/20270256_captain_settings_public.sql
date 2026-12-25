-- 20270251_captain_settings_public.sql
--
-- The captain's own screens now read two panel numbers: the wallet floor he may
-- not go online below (`captain_min_wallet_balance`) and how often an unanswered
-- request re-alerts him (`captain_alert_repeat_seconds`).
--
-- `app_settings` is readable by the app only where `is_public = true`
-- (20270103's policy). `captain_min_wallet_balance` was seeded by 0060 without
-- it, so the app could not read the panel's number at all and fell back to the
-- shipped -200: the value on the screen was a constant that happened to match.
-- This makes the row readable, and seeds the cadence key the alert reads.
--
-- Data only: no schema object changes, so the replay fingerprint is unaffected.

begin;

update public.app_settings
   set is_public = true
 where key = 'captain_min_wallet_balance'
   and is_public is distinct from true;

insert into public.app_settings (key, value, value_type, category, label_ar, description_ar, is_public)
values (
  'captain_alert_repeat_seconds',
  '10'::jsonb,
  'number',
  'captain',
  'تكرار تنبيه الطلب (ثانية)',
  'كل كام ثانية يتكرر تنبيه الكابتن لطلب لسه محدش قبله. صفر يوقف التكرار.',
  true
)
on conflict (key) do nothing;

commit;
