-- 20270366_otp_code_length_from_panel.sql — the login code is six digits, and
-- the length is a panel value.
--
-- Item 121 of the agreement list: «كود الدخول 6 أرقام». It was four, generated
-- by two places in the `request-otp` function with `1000 + random * 9000`, and
-- validated by the app against a constant in Dart — three places holding one
-- fact, none of them the panel.
--
-- This seeds the panel row. The function now reads it (`otp_code_length`) and
-- generates a code of that length in both paths — manual and automatic — and the
-- app's code screen sizes its input from the same row. Six is the seed, so a
-- database that has never been edited issues six.
--
-- The seed uses the same column shape as 20270103 so the panel's settings page
-- renders it with every other value, with its own label and bounds.

insert into public.app_settings (
  key, value, value_type, category, label_ar, description_ar,
  min_value, max_value, is_public
) values (
  'otp_code_length',
  '6'::jsonb,
  'number',
  'auth',
  'عدد أرقام كود الدخول',
  'طول كود الدخول اللي بيتبعت للمستخدم. الافتراضي ٦ أرقام.',
  4,
  8,
  true
)
on conflict (key) do update
   set value_type = excluded.value_type,
       category = excluded.category,
       label_ar = excluded.label_ar,
       description_ar = excluded.description_ar,
       min_value = excluded.min_value,
       max_value = excluded.max_value,
       is_public = excluded.is_public;
