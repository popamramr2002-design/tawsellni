-- ═══════════════════════════════════════════════════════════════════════════
-- 20270143_panel_wiring.sql — part one of 20270124: the switches, no prices
-- ═══════════════════════════════════════════════════════════════════════════
-- 20270124_one_source_of_truth.sql never applied to production, so eight changes
-- it makes are missing. They are one decision for the owner — does the panel
-- actually control these values — but they are two migrations, because two of
-- them change money the moment they land and the rest do not.
--
-- This file is the part that cannot reprice anything:
--   * `setting_number`, `grocery_delivery_fee` and `service_fee_for` exist but
--     nothing calls them yet;
--   * `validate_promo` learns the services the panel already offers;
--   * the feature-flag rows exist, so the panel's switches have something to
--     switch;
--   * the `shipment_addons` rows exist;
--   * the tier-colour overrides are cleared, with the `not null` contradiction
--     fixed rather than worked around;
--   * the dead `min_withdrawal` inside the `payments` row goes.
--
-- Part two is 20270144, and it is the money: the commission rate and the طازة
-- fees. Apply this one first, verify, then decide the second on its own.
-- ═══════════════════════════════════════════════════════════════════════════

-- ---------- 0. helpers ----------
create or replace function public.setting_number(p_key text, p_fallback numeric)
returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select case jsonb_typeof(value)
              when 'number' then (value #>> '{}')::numeric
              when 'string' then nullif(value #>> '{}', '')::numeric
              when 'object' then nullif(value ->> 'value', '')::numeric
            end
       from public.app_settings
      where key = p_key),
    p_fallback);
$$;

comment on function public.setting_number(text, numeric) is
  'Reads one numeric app_settings row, falling back when the row is missing or not a number.';

grant execute on function public.setting_number(text, numeric) to anon, authenticated;

-- The delivery fee of the first active طازة region, the same rule the app
-- applies in `cartTotalsProvider`. 15 is the fallback the app ships.
create or replace function public.grocery_delivery_fee()
returns numeric
language plpgsql stable security definer set search_path = public as $$
declare
  v_value jsonb;
  v_zones jsonb;
  v_fee numeric;
begin
  select value into v_value from public.app_settings where key = 'market_zones';
  if v_value is null then
    return 15;
  end if;
  v_zones := case
    when jsonb_typeof(v_value) = 'array' then v_value
    else coalesce(v_value -> 'zones', '[]'::jsonb)
  end;
  select nullif(z ->> 'delivery_fee', '')::numeric into v_fee
    from jsonb_array_elements(v_zones) z
   where coalesce((z ->> 'active')::boolean, true)
   limit 1;
  return coalesce(v_fee, 15);
exception when others then
  return 15;
end $$;

grant execute on function public.grocery_delivery_fee() to authenticated;

-- The platform fee of one service, from `app_settings.service_fees`.
create or replace function public.service_fee_for(p_service text, p_fallback numeric default 0)
returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select case jsonb_typeof(value -> p_service)
              when 'number' then (value ->> p_service)::numeric
              when 'string' then nullif(value ->> p_service, '')::numeric
            end
       from public.app_settings
      where key = 'service_fees'),
    p_fallback);
$$;

grant execute on function public.service_fee_for(text, numeric) to authenticated;

-- ---------- 2. coupons: the service the code applies to is a parameter ----------
create or replace function public.validate_promo(
  p_code text,
  p_subtotal numeric,
  p_service text
)
returns table(code text, discount numeric, valid boolean, reason text)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v promo_codes;
begin
  select * into v from promo_codes where upper(promo_codes.code) = upper(p_code) and active;
  if v.id is null then
    return query select p_code, 0::numeric, false, 'الكود غير صحيح';
  elsif v.expires_at is not null and v.expires_at < now() then
    return query select v.code, 0::numeric, false, 'انتهت صلاحية الكود';
  elsif p_subtotal < v.min_order then
    return query select v.code, 0::numeric, false,
      'الحد الأدنى للطلب ' || v.min_order::text || ' جنيه';
  elsif v.applicable_to not in ('all', p_service) then
    return query select v.code, 0::numeric, false,
      'الكود لا ينطبق على هذه الخدمة';
  elsif v.usage_limit is not null
        and (select count(*) from grocery_orders g where upper(g.coupon_code) = upper(v.code)) >= v.usage_limit then
    return query select v.code, 0::numeric, false, 'انتهى حد استخدام الكود';
  else
    return query select v.code,
      round(greatest(v.amount_off, p_subtotal * v.percent_off / 100.0), 2), true, null::text;
  end if;
end $function$;

grant execute on function public.validate_promo(text, numeric, text) to authenticated;

-- ---------- 4. feature flags: one answer per switch ----------
-- The value the app runs with today. Twenty of these rows were written by the
-- panel and never read, so whatever they held was not what riders saw: aligning
-- them to the shipped value changes nothing at launch and makes the panel the
-- only answer from now on. The four rows the app *did* read are left untouched.
insert into public.app_settings (key, value, value_type, category, label_ar, is_public) values
  ('use_new_shells', 'false'::jsonb, 'boolean', 'flags', 'القوائم الأربعة الجديدة', true),
  ('safety_panel_enabled', 'true'::jsonb, 'boolean', 'flags', 'لوحة الأمان في حجز الرحلة', true),
  ('realtime_enabled', 'true'::jsonb, 'boolean', 'flags', 'البث المباشر', true),
  ('card_payments_enabled', 'false'::jsonb, 'boolean', 'flags', 'الدفع بالبطاقة', true),
  ('tier_logic_enabled', 'false'::jsonb, 'boolean', 'flags', 'منطق الفئات', true),
  ('payment_selector_enabled', 'true'::jsonb, 'boolean', 'flags', 'اختيار طريقة الدفع', true),
  ('font_customization_enabled', 'false'::jsonb, 'boolean', 'flags', 'تخصيص الخط', true),
  ('ride_booking_enabled', 'true'::jsonb, 'boolean', 'flags', 'شاشة حجز الرحلة', true),
  ('ride_tracking_enabled', 'true'::jsonb, 'boolean', 'flags', 'تتبّع الرحلة', true),
  ('ride_chat_enabled', 'true'::jsonb, 'boolean', 'flags', 'محادثة الرحلة', true),
  ('ride_rating_enabled', 'true'::jsonb, 'boolean', 'flags', 'تقييم الرحلة', true),
  ('ship_booking_enabled', 'true'::jsonb, 'boolean', 'flags', 'حجز الشحن', true),
  ('ship_tracking_enabled', 'true'::jsonb, 'boolean', 'flags', 'تتبّع الشحنة', true),
  ('grocery_enabled', 'true'::jsonb, 'boolean', 'flags', 'ماركت طازة', true),
  ('grocery_tracking_enabled', 'true'::jsonb, 'boolean', 'flags', 'تتبّع طلب طازة', true),
  ('school_parent_enabled', 'true'::jsonb, 'boolean', 'flags', 'شاشات ولي الأمر', true),
  ('school_tracking_enabled', 'true'::jsonb, 'boolean', 'flags', 'تتبّع رحلة المدرسة', true),
  ('school_captain_enabled', 'true'::jsonb, 'boolean', 'flags', 'شاشة كابتن المدرسة', true),
  ('captain_pin_enabled', 'true'::jsonb, 'boolean', 'flags', 'رمز الرحلة (PIN)', true),
  ('captain_trip_enabled', 'true'::jsonb, 'boolean', 'flags', 'ملخص الأجرة للكابتن', true),
  ('captain_vehicle_enabled', 'true'::jsonb, 'boolean', 'flags', 'شاشة مركبة الكابتن', true),
  ('captain_stats_enabled', 'true'::jsonb, 'boolean', 'flags', 'إحصائيات الكابتن', true),
  ('captain_withdraw_enabled', 'true'::jsonb, 'boolean', 'flags', 'سحب الكابتن', true),
  ('captain_dashboard_enabled', 'true'::jsonb, 'boolean', 'flags', 'لوحة الكابتن', true)
on conflict (key) do nothing;

update public.app_settings set is_public = true where key in (
  'use_new_shells', 'safety_panel_enabled', 'realtime_enabled', 'card_payments_enabled',
  'tier_logic_enabled', 'payment_selector_enabled', 'font_customization_enabled',
  'ride_booking_enabled', 'ride_tracking_enabled', 'ride_chat_enabled', 'ride_rating_enabled',
  'ship_booking_enabled', 'ship_tracking_enabled', 'grocery_enabled', 'grocery_tracking_enabled',
  'school_parent_enabled', 'school_tracking_enabled', 'school_captain_enabled',
  'captain_pin_enabled', 'captain_trip_enabled', 'captain_vehicle_enabled',
  'captain_stats_enabled', 'captain_withdraw_enabled', 'captain_dashboard_enabled'
);

-- ---------- 5. shipping add-ons ----------
insert into public.app_settings (key, value, value_type, category, label_ar, is_public) values
  ('shipment_addons',
   '{"insurance":{"fixed_fee":15,"percent_fee":0},"express":{"fixed_fee":25,"percent_fee":0},"proof":{"fixed_fee":5,"percent_fee":0},"cooling":{"fixed_fee":40,"percent_fee":0},"cod":{"fixed_fee":0,"percent_fee":0.01}}'::jsonb,
   'json', 'pricing', 'إضافات الشحن', true)
on conflict (key) do nothing;

-- ---------- 6. tier colours: let the theme tokens decide again ----------
-- `tier_color_*` is an override on top of the active theme's tokens. The rows
-- that still hold the old brand defaults were written by the panel's own
-- defaults, not by an operator picking a colour, and they paint a bright patch
-- on the dark palettes. Clearing them (only those exact values) restores the
-- tokens; a colour an operator actually chose is never touched.
--
-- The columns are `not null` (0023), so "clear" cannot mean NULL until they are
-- nullable. That is the amendment this file needed: 20270124 as written would
-- fail on any database built from these migrations, and on production it would
-- have failed too the moment a theme row existed.
alter table public.app_settings alter column tier_color_intra drop not null;
alter table public.app_settings alter column tier_color_inter drop not null;
alter table public.app_settings alter column tier_color_travel drop not null;

update public.app_settings
   set tier_color_intra = null
 where key = 'theme' and upper(coalesce(tier_color_intra, '')) = '#FF6B35';
update public.app_settings
   set tier_color_inter = null
 where key = 'theme' and upper(coalesce(tier_color_inter, '')) = '#1B3A5C';
update public.app_settings
   set tier_color_travel = null
 where key = 'theme' and upper(coalesce(tier_color_travel, '')) = '#2D9CDB';

-- ---------- 6b. the platform fee, per service ----------
-- One entry per service code, each editable on its own in the pricing page. The
-- seeds are what each service charges today: ركاب 3 (the ride calculator's
-- literal), شحن 5 (the shipping calculator's literal), طازة 0 (the owner's
-- decision), and 0 for the two services that charge nothing.
insert into public.app_settings (key, value, value_type, category, label_ar, is_public) values
  ('service_fees',
   '{"ride":3,"delivery_agent":0,"ship":5,"grocery":0,"school":0}'::jsonb,
   'json', 'pricing', 'رسوم الخدمة لكل خدمة', true)
on conflict (key) do nothing;

-- The retired global `service_fee` row is deliberately left in place: builds already
-- in the field still read it, and a missing key there costs a rider a fare. The new
-- code never reads it; a later migration may drop it once the APK has rolled over.

-- ---------- 7. seed today's numbers so nothing else moves on ship ----------
-- The platform fee is per service now (`service_fees`), seeded to what each
-- service charges today, so the single `service_fee` row is retired.
--
-- The withdrawal minimum the app enforced was the payments row's 100; the
-- structured row said 200. Carry the live number over before the payments key is
-- dropped below.
update public.app_settings s
   set value = to_jsonb(p.minimum), updated_at = now()
  from (
    select case jsonb_typeof(value -> 'min_withdrawal')
             when 'number' then (value ->> 'min_withdrawal')::numeric
             when 'string' then nullif(value ->> 'min_withdrawal', '')::numeric
           end as minimum
      from public.app_settings
     where key = 'payments'
  ) p
 where s.key = 'min_withdrawal'
   and p.minimum is not null
   and p.minimum > 0
   and s.value is distinct from to_jsonb(p.minimum);

-- The peak surcharge: with no `pricing_rules` row the app charged 25% at 07–10
-- and 16–20. Write that row so the behaviour is unchanged and the panel now owns
-- the switch. An existing row is left exactly as it is.
insert into public.app_settings (key, value, value_type, category, label_ar, is_public) values
  ('pricing_rules',
   '{"tier_multipliers":{"intra":1,"inter":1.4,"travel":2.8},"surge_enabled":true,"surge_multiplier":1.25,"surge_windows":[{"start":"07:00","end":"10:00","multiplier":1.25},{"start":"16:00","end":"20:00","multiplier":1.25}],"tax_pct":0,"cancellation_fee":0,"waiting_fee":0}'::jsonb,
   'json', 'pricing', 'قواعد التسعير', true)
on conflict (key) do nothing;

-- ---------- 8. one withdrawal minimum ----------
-- `min_withdrawal` on the `payments` row was a second, quieter copy of
-- `app_settings.min_withdrawal`. The app now reads only the structured row.
update public.app_settings
   set value = value - 'min_withdrawal'
 where key = 'payments'
   and value ? 'min_withdrawal';
