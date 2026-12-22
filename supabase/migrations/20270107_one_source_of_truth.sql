-- One source of truth: the admin panel owns every value the app shows.
--
-- This migration closes the gaps where the database still held a second copy of
-- a number the panel edits:
--
--   1. `company_commission_rate()` returned a hard-coded 10 while the panel
--      edited `commission_rides` (and the captain screen read it), so a change
--      moved the number the captain saw but not the number charged.
--   2. `place_grocery_order` hard-coded the طازة delivery fee (15) and service
--      fee (3), the same two numbers the app had in `cart_model.dart`.
--   3. `validate_promo` only understood `applicable_to in ('all','grocery')`
--      while the panel offered مشاوير / شحن / مدرسة, so those codes were refused
--      at checkout with no hint why.
--   4. The feature-flag rows: the app ignored twenty of them, so whatever the
--      panel stored was never what riders saw. The rows are aligned to what the
--      app actually runs today, so nothing changes on the next launch, and from
--      then on the panel's switch is the only answer.
--   5. `shipment_addons` gets its rows so the panel and the app start from the
--      same fees.
--   6. The tier colours the panel saved over the app's palette are cleared, so
--      the active theme's tokens decide again (only where the row still holds
--      the old brand default).
--   7. The dead `min_withdrawal` key in the `payments` row is removed: the
--      withdrawal minimum is the structured `app_settings.min_withdrawal` row.
--   8. The two numbers the app used to hard-code are seeded to the values that
--      are live today, so no rider sees a different price the day this ships:
--      `min_withdrawal` copied from the payments row, and `pricing_rules`
--      written with the peak surcharge on (what the app charged before this
--      patch when the row was missing). `service_fee` is **not** preserved: the
--      owner decided it ships at the row's value of 0, so the 3 EGP the app
--      charged is gone and the panel owns the number from here.
--
-- Idempotent: safe to run more than once.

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

-- ---------- 1. commission: the panel's row is the only one ----------
create or replace function public.company_commission_rate() returns numeric
language sql stable security definer set search_path = public as $$
  select public.setting_number('commission_rides', 10);
$$;

comment on function public.company_commission_rate() is
  'Base company commission, read from app_settings.commission_rides (the row the admin panel edits).';

-- ---------- 2. coupons: the service the code applies to is a parameter ----------
drop function if exists public.validate_promo(text, numeric);

create or replace function public.validate_promo(
  p_code text,
  p_subtotal numeric,
  p_service text default 'grocery'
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

-- ---------- 3. طازة receipt: fees from the panel ----------
create or replace function public.place_grocery_order(
  p_items jsonb,
  p_address jsonb,
  p_payment_method text,
  p_delivery_slot text default null,
  p_coupon_code text default null,
  p_idempotency_key text default null,
  p_scheduled_at timestamptz default null,
  p_notes text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_subtotal numeric := 0;
  v_delivery_fee numeric;
  v_service_fee numeric;
  v_discount numeric := 0;
  v_total numeric;
  v_order_id uuid;
  v_item jsonb;
  v_product_price numeric;
  v_coupon_result jsonb;
  v_existing jsonb;
  v_items_count int := 0;
  v_method_active boolean;
begin
  if v_user_id is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;

  if p_address is null or jsonb_typeof(p_address) <> 'object' then
    return jsonb_build_object('error', 'missing_address');
  end if;

  -- Legacy spellings reach the same catalogue row: 0014 wrote `card`, the
  -- pre-0028 wallet card wrote `vodafone_cash` / `etisalat_cash`.
  p_payment_method := public.normalize_payment_method(p_payment_method);

  -- The catalogue is `payment_methods` (0028); the admin owns `active`.
  if p_payment_method is null then
    return jsonb_build_object('error', 'invalid_payment_method');
  end if;

  select active into v_method_active
    from public.payment_methods
   where code = p_payment_method;

  if v_method_active is null or v_method_active is false then
    return jsonb_build_object('error', 'invalid_payment_method',
                              'payment_method', p_payment_method);
  end if;

  -- Idempotency check (cached for 24h by 0045).
  if p_idempotency_key is not null and p_idempotency_key <> '' then
    select response into v_existing
      from public.idempotency_keys
      where key = p_idempotency_key and user_id = v_user_id;
    if found then
      return v_existing;
    end if;
  end if;

  -- 1. Re-price every line from the catalogue; never trust client prices.
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    select price into v_product_price
      from public.grocery_products
      where id = (v_item->>'product_id')::uuid and active = true;
    if v_product_price is null then
      return jsonb_build_object('error', 'product_not_found',
        'product_id', v_item->>'product_id');
    end if;
    v_subtotal := v_subtotal + (v_product_price * coalesce((v_item->>'qty')::int, 0));
    v_items_count := v_items_count + 1;
  end loop;

  if v_subtotal <= 0 then
    return jsonb_build_object('error', 'empty_cart');
  end if;

  -- 2. Apply the coupon through the single source of truth.
  if p_coupon_code is not null and p_coupon_code <> '' then
    select to_jsonb(r) into v_coupon_result
      from public.validate_promo(p_coupon_code, v_subtotal) r;
    if coalesce((v_coupon_result->>'valid')::boolean, false) is true then
      v_discount := coalesce((v_coupon_result->>'discount')::numeric, 0);
    else
      return v_coupon_result;
    end if;
  end if;

  -- 3. Fees come from the admin panel, the same rows the cart reads:
  --    the طازة regions (`app_settings.market_zones`) and the platform fee
  --    (`app_settings.service_fee`). The old literals 15 and 3 lived here *and*
  --    in the app, so an admin change reached neither.
  v_delivery_fee := public.grocery_delivery_fee();
  v_service_fee := public.service_fee_for('grocery', 0);

  -- 4. Total is computed here, not by the client.
  v_total := v_subtotal + v_delivery_fee + v_service_fee - v_discount;

  -- 5. Insert the row with the server-computed receipt.
  insert into public.grocery_orders (
    user_id, items, subtotal, delivery_fee, service_fee, discount, total,
    address, payment_method, slot_label, scheduled_at, notes, coupon_code, status
  ) values (
    v_user_id, p_items, v_subtotal, v_delivery_fee, v_service_fee, v_discount, v_total,
    p_address, p_payment_method, p_delivery_slot, p_scheduled_at, p_notes,
    nullif(trim(p_coupon_code), ''), 'pending'
  ) returning id into v_order_id;

  -- 6. Cache the receipt for idempotent retries.
  if p_idempotency_key is not null and p_idempotency_key <> '' then
    insert into public.idempotency_keys (key, user_id, operation, response)
    values (
      p_idempotency_key, v_user_id, 'place_grocery_order',
      jsonb_build_object(
        'order_id', v_order_id, 'subtotal', v_subtotal,
        'delivery_fee', v_delivery_fee, 'service_fee', v_service_fee,
        'discount', v_discount, 'total', v_total, 'status', 'pending'
      )
    )
    on conflict (key) do nothing;
  end if;

  return jsonb_build_object(
    'order_id', v_order_id,
    'subtotal', v_subtotal,
    'delivery_fee', v_delivery_fee,
    'service_fee', v_service_fee,
    'discount', v_discount,
    'total', v_total,
    'status', 'pending'
  );
end $$;

grant execute on function public.place_grocery_order(
  jsonb, jsonb, text, text, text, text, timestamptz, text
) to authenticated;
revoke execute on function public.place_grocery_order(
  jsonb, jsonb, text, text, text, text, timestamptz, text
) from anon;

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

-- The twenty rows the app ignored: bring them to the value it actually runs.
update public.app_settings
   set value = 'true'::jsonb, updated_at = now()
 where key in (
   'payment_selector_enabled',
   'ride_booking_enabled', 'ride_tracking_enabled', 'ride_chat_enabled', 'ride_rating_enabled',
   'ship_booking_enabled', 'ship_tracking_enabled', 'grocery_enabled', 'grocery_tracking_enabled',
   'school_parent_enabled', 'school_tracking_enabled', 'school_captain_enabled',
   'captain_pin_enabled', 'captain_trip_enabled', 'captain_vehicle_enabled',
   'captain_stats_enabled', 'captain_withdraw_enabled', 'captain_dashboard_enabled'
 )
   and value is distinct from 'true'::jsonb;

update public.app_settings
   set value = 'false'::jsonb, updated_at = now()
 where key in ('tier_logic_enabled', 'font_customization_enabled')
   and value is distinct from 'false'::jsonb;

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

-- The single global row is superseded by the per-service one.
delete from public.app_settings where key = 'service_fee';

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
