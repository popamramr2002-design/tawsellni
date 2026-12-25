-- DRAFT — not a migration. It needs the database agent's review before it runs,
-- because the usage-limit half changes a money rule and that agent owns it.
--
-- Why: `validate_promo(p_code, p_subtotal)` hardcodes the grocery rule
-- (`applicable_to not in ('all','grocery')`). The kitchen cart called it through
-- the grocery repository, which sent `p_service: 'grocery'`; the function had no
-- such parameter and PostgREST drops a body key the function does not take, so
-- the key was silently ignored and every code was judged as a grocery code.
-- Production has only the two-argument function (verified against
-- /rest/v1/rpc/validate_promo: two arguments answer, three answer only because
-- the third is dropped, four return PGRST202 naming `(p_code, p_subtotal)`).
--
-- So: one function that knows what it is pricing, and a reason that names the
-- service instead of always saying «طازة».

begin;

-- A default-argument function cannot coexist with the two-argument one: a call
-- with two arguments would be ambiguous. Drop the old signature, then create
-- the new one with the same first two parameters so every existing caller
-- (`place_grocery_order`, `place_market_order`, the app) keeps working.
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
  v_used int;
begin
  if p_service not in ('grocery', 'kitchen', 'rides', 'shipping', 'school') then
    -- A caller that does not name a real service is a bug, not a customer, and
    -- it must not be priced as if it were the grocery.
    raise exception 'validate_promo: unknown service %', p_service;
  end if;

  select * into v from promo_codes
   where upper(promo_codes.code) = upper(p_code) and active;
  if v.id is null then
    return query select p_code, 0::numeric, false, 'الكود غير صحيح';
  elsif v.expires_at is not null and v.expires_at < now() then
    return query select v.code, 0::numeric, false, 'انتهت صلاحية الكود';
  elsif p_subtotal < v.min_order then
    return query select v.code, 0::numeric, false,
      'الحد الأدنى للطلب ' || v.min_order::text || ' جنيه';
  elsif v.applicable_to not in ('all', p_service) then
    return query select v.code, 0::numeric, false,
      case p_service
        when 'kitchen' then 'الكود لا ينطبق على طلبات أكل البيت'
        else 'الكود لا ينطبق على طلبات طازة'
      end;
  else
    -- The limit was counted over `grocery_orders` alone, so «limited to 50
    -- uses» was unlimited on food. This is the half the database agent owns:
    -- confirm the table and column names for kitchen orders before this runs.
    if v.usage_limit is not null then
      select count(*) into v_used
        from grocery_orders g
       where upper(g.coupon_code) = upper(v.code);
      if p_service = 'kitchen' then
        select v_used + count(*) into v_used
          from kitchen_orders k
         where upper(k.coupon_code) = upper(v.code);
      end if;
      if v_used >= v.usage_limit then
        return query select v.code, 0::numeric, false, 'انتهى حد استخدام الكود';
      end if;
    end if;
    return query select v.code,
      round(greatest(v.amount_off, p_subtotal * v.percent_off / 100.0), 2), true, null::text;
  end if;
end $function$;

grant execute on function public.validate_promo(text, numeric, text) to authenticated;

commit;
