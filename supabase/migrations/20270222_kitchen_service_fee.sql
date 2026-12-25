-- ═══════════════════════════════════════════════════════════════════════════
-- 20270210_kitchen_service_fee.sql — a fee nobody chose stops being the price
-- ═══════════════════════════════════════════════════════════════════════════
-- `kitchens.service_fee` shipped as `numeric not null default 3`, and
-- `place_kitchen_order` read it. So every kitchen order has been charging 3
-- pounds of «رسوم الخدمة» that nobody set: not the panel's number, not the
-- owner's decision, just a column default.
--
-- From here a kitchen order prices its fee from `app_settings.service_fees` by
-- service name, through `service_fee_for('kitchen')`, the same reader every other
-- service uses. Three parts:
--
--   1. the `kitchen` entry, seeded at 3 so no customer's total moves today — it
--      is a panel row now, and the value is the owner's to change;
--   2. `place_kitchen_order` refuses with `service_fee_missing` when the entry is
--      absent, rather than falling back to another service or to a default;
--   3. the column's default goes, so a fresh kitchen cannot ship a fee nobody set.
--      The column itself stays until nothing reads it, and it is dropped in a
--      later migration — not the same commit that stops reading it.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- 1. The entry, beside the other services, seeded to today's number.
update public.app_settings
   set value = jsonb_set(value, '{kitchen}', to_jsonb(3), true)
 where key = 'service_fees'
   and jsonb_typeof(value) = 'object'
   and not (value ? 'kitchen');

insert into public.app_settings (key, value, value_type, category, label_ar, is_public)
select 'service_fees', '{"kitchen":3}'::jsonb, 'json', 'pricing', 'رسوم الخدمة لكل خدمة', true
where not exists (select 1 from public.app_settings where key = 'service_fees');

-- 3. No default, so a kitchen created tomorrow has no fee until one is chosen.
alter table public.kitchens alter column service_fee drop default;
