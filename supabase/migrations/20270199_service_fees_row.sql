-- The platform's per-service fee, as a panel row rather than a constant in the
-- app. `service_fee_for(p_service, p_fallback)` has always read
-- `app_settings.service_fees`; the row was simply never created, so every
-- service fell through to its caller's fallback and طازة's zero fee was an
-- accident of that fallback rather than a setting anyone chose.
--
-- The owner's rule, applied here: rides 3, every other service 0. Zero is a
-- number he chose, not a missing value — `service_fee_for` distinguishes the
-- two, because a key that is absent or blank still falls back.
--
-- `service_fee_for` itself is defined in 20270124 and is repeated here so this
-- migration is complete on its own and replay proves the shape the row is
-- written for. The body is identical; the grants are restated because the
-- function is security definer.

insert into public.app_settings (key, value, value_type, category, label_ar, description_ar, min_value, max_value, is_public)
values (
  'service_fees',
  '{"rides":3,"food":0,"grocery":0,"craftsman":0,"tutoring":0,"delivery":0,"market":0,"kitchen_delivery":0,"parcel":0,"freight":0}'::jsonb,
  'json',
  'pricing',
  'رسوم الخدمة',
  'رسم المنصة لكل خدمة، بالجنيه. صفر يعني لا يوجد رسم.',
  0,
  1000,
  true
)
on conflict (key) do update set value = excluded.value, updated_at = now();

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
