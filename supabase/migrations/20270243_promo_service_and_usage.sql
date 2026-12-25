-- 20270243_promo_service_and_usage.sql
--
-- Two defects in `validate_promo`, both of them money, both of them silent.
--
-- 1. The two-argument form — the one `place_kitchen_order` calls — judged every
--    code as a grocery code: `v.applicable_to not in ('all','grocery')`. So a
--    code restricted to groceries was ACCEPTED on a kitchen order, and the
--    kitchen had no way to say "this code is not for me". The three-argument
--    form already took the service; the kitchen path was simply not using it.
--
-- 2. Both forms counted usage against `grocery_orders` only. A code with
--    `usage_limit = 1` could be spent once on groceries and then again, and
--    again, on kitchens, because no kitchen order was ever counted.
--
-- What this does, and why it is safe for the one live code:
--   * The three-argument form becomes the only place the rules live, and its
--     usage count adds kitchen orders to grocery orders.
--   * The two-argument form keeps its signature — an older client that sends no
--     service still resolves — and delegates with the service it can only be
--     asking about, 'kitchen': `place_kitchen_order` is its one caller.
--   * The service test is `is distinct from`, so a null service can no longer
--     slip past it: a code that is not 'all' is refused unless it names the
--     service exactly.
--   * `TAWSEL10` is `applicable_to = 'all'` with `usage_limit` NULL, so neither
--     branch can change what it does. Its behaviour is pinned by ASSERTION 12.
--
-- 3. The service list itself stopped being updated. `applicable_to` allowed
--    all, rides, shipping, grocery and school, and no kitchen: a code could be
--    grocery-only, but a kitchen could never have its own. That is half a rule,
--    so 'kitchen' is added to the check constraint at the end of this file. It
--    is additive — every existing row still satisfies it, and TAWSEL10 stays
--    'all' — and it changes what a code may say, not what any code does.

create or replace function public.validate_promo(p_code text, p_subtotal numeric, p_service text)
returns table (code text, discount numeric, valid boolean, reason text)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v promo_codes;
  v_used int;
begin
  select * into v from promo_codes where upper(promo_codes.code) = upper(p_code) and active;
  if v.id is null then
    return query select p_code, 0::numeric, false, 'الكود غير صحيح';
  elsif v.expires_at is not null and v.expires_at < now() then
    return query select v.code, 0::numeric, false, 'انتهت صلاحية الكود';
  elsif p_subtotal < v.min_order then
    return query select v.code, 0::numeric, false,
      'الحد الأدنى للطلب ' || v.min_order::text || ' جنيه';
  elsif v.applicable_to <> 'all' and v.applicable_to is distinct from p_service then
    return query select v.code, 0::numeric, false,
      'الكود لا ينطبق على هذه الخدمة';
  elsif v.usage_limit is not null then
    -- Every order that carried the code, on either side of the app. Both
    -- tables are counted the same way: a cancelled order still spent the use.
    select (select count(*) from public.grocery_orders g where upper(g.coupon_code) = upper(v.code))
         + (select count(*) from public.kitchen_orders k where upper(k.coupon_code) = upper(v.code))
      into v_used;
    if v_used >= v.usage_limit then
      return query select v.code, 0::numeric, false, 'انتهى حد استخدام الكود';
    end if;
    return query select v.code,
      round(greatest(v.amount_off, p_subtotal * v.percent_off / 100.0), 2), true, null::text;
  else
    return query select v.code,
      round(greatest(v.amount_off, p_subtotal * v.percent_off / 100.0), 2), true, null::text;
  end if;
end $function$;

-- The two-argument form: kept so `place_kitchen_order` and any older client
-- still resolve, and reduced to a delegation so the rules have one home.
create or replace function public.validate_promo(p_code text, p_subtotal numeric)
returns table (code text, discount numeric, valid boolean, reason text)
language sql
security definer
set search_path to 'public'
as $function$
  select * from public.validate_promo(p_code, p_subtotal, 'kitchen');
$function$;

revoke all on function public.validate_promo(text, numeric, text) from public;
revoke all on function public.validate_promo(text, numeric, text) from anon;
grant execute on function public.validate_promo(text, numeric, text) to authenticated;

revoke all on function public.validate_promo(text, numeric) from public;
revoke all on function public.validate_promo(text, numeric) from anon;
grant execute on function public.validate_promo(text, numeric) to authenticated;

-- The service list, completed: a code may now name the kitchen. Same constraint
-- name, so nothing that reads it has to change.
alter table public.promo_codes drop constraint if exists promo_codes_applicable_to_check;
alter table public.promo_codes add constraint promo_codes_applicable_to_check
  check (applicable_to = any (array['all', 'rides', 'shipping', 'grocery', 'school', 'kitchen']));
