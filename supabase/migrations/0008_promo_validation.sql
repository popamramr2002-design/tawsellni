-- Tawsellni — promo validation for the market checkout screen.
create or replace function validate_promo(p_code text, p_subtotal numeric)
returns table (code text, discount numeric, valid boolean, reason text)
language plpgsql security definer set search_path = public as $$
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
  else
    return query select v.code,
      round(greatest(v.amount_off, p_subtotal * v.percent_off / 100.0), 2), true, null::text;
  end if;
end $$;

grant execute on function validate_promo(text, numeric) to authenticated;
