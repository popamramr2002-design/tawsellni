-- The platform's per-service fee, as a panel row rather than a constant in the
-- app. `service_fee_for(p_service, p_fallback)` has always read
-- `app_settings.service_fees`; the row was simply never created in production,
-- so every service fell through to its caller's fallback and طازة's zero fee
-- was an accident of that fallback rather than a setting anyone chose.
--
-- The keys are the service codes the app reads (`ServiceFees.forService`), not
-- the service_type codes the ride tables use: the app looks up `ride`,
-- `delivery_agent`, `ship`, `grocery` and `school`, and maps the vehicle and
-- order codes onto those itself (`market` -> `grocery`, `scooter` -> `ride`,
-- `parcel` and `freight` -> `ship`, `inside_city` and `intercity` -> `ride`).
-- A row written in the other vocabulary reads as absent to the app and every
-- service silently keeps its shipped fallback. 20270124 seeds the same five
-- keys; this row is the same shape so the two never disagree.
--
-- The numbers: rides 3 and طازة 0 are the owner's. شحن stays at the 5 the
-- shipping calculator already charges — he has not said that one moves, and a
-- fee nobody asked to change is not a fee to change.

insert into public.app_settings (key, value, value_type, category, label_ar, description_ar, min_value, max_value, is_public)
values (
  'service_fees',
  '{"ride":3,"delivery_agent":0,"ship":5,"grocery":0,"school":0}'::jsonb,
  'json',
  'pricing',
  'رسوم الخدمة لكل خدمة',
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
