-- ═══════════════════════════════════════════════════════════════════════════
-- 20270321_commission_food_is_five.sql — the kitchen's commission is 5%
-- ═══════════════════════════════════════════════════════════════════════════
-- His rule, item 59 of the agreement list: «عمولة المطبخ 5٪».
--
-- Production was running 15 — the value 20270103 seeded, which nobody changed
-- afterwards because it looked like a deliberate default. It was not: the seed
-- wrote 15 as a starting number, and the agreement says 5.
--
-- Three places carried the 15 and only one of them is this row:
--   * `lib/core/settings/app_settings.dart` — the fallback the app uses when the
--     read fails, changed to 5 in the same commit;
--   * `admin/app/settings/app/page.tsx` — the panel's own default, changed to 5;
--   * this row, which is the one that actually prices a dish.
--
-- The seed in 20270103 is history and stays as it was written: a migration is a
-- record of what happened, and rewriting it would make a fresh replay produce a
-- production that never existed. This file runs after it and leaves 5 behind.
--
-- Idempotent: the update is a plain assignment, and the insert only fires on a
-- database that never had the row.
-- ═══════════════════════════════════════════════════════════════════════════

update public.app_settings
   set value = to_jsonb(5),
       updated_at = now()
 where key = 'commission_food';

insert into public.app_settings
  (key, value, value_type, category, label_ar, description_ar, min_value, max_value, is_public)
select
  'commission_food', to_jsonb(5), 'percentage', 'commission',
  'نسبة عمولة الأكل البيتي', 'نسبة عمولة المنصة على الأكل البيتي', 0, 30, true
 where not exists (select 1 from public.app_settings where key = 'commission_food');

-- Read back, so a run that silently matched no row cannot look like success.
do $$
declare
  v_value numeric;
begin
  select (value #>> '{}')::numeric into v_value
    from public.app_settings where key = 'commission_food';

  if v_value is null then
    raise exception 'commission_food is missing after the update';
  end if;
  if v_value <> 5 then
    raise exception 'commission_food is %, not 5', v_value;
  end if;
end $$;
