-- 20270345_order_moderation_outcome.sql
--
-- «رفض» and «إلغاء» end an order in the same row state, `cancelled`, and that is
-- right underneath: one definition of a cancelled order, one refund path. But he
-- reads the list, not the record, and to him an order he refused before anybody
-- took it is «مرفوض», while one he stopped after it started is «ملغي». Two
-- words on the screen, one row in the database.
--
-- So the word comes from the recorded action, not from a second status: this
-- function answers which move ended this order, to the order's own owner and to
-- an admin, and nobody else.

create or replace function public.order_moderation_outcome(
  p_kind text,
  p_order_id uuid
) returns text
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_owner  uuid;
  v_action text;
begin
  if p_kind = 'ride' then
    select rider_id into v_owner from public.requests where id = p_order_id;
  elsif p_kind = 'shipment' then
    select rider_id into v_owner from public.shipments where id = p_order_id;
  elsif p_kind = 'kitchen' then
    select user_id into v_owner from public.kitchen_orders where id = p_order_id;
  elsif p_kind = 'grocery' then
    select user_id into v_owner from public.grocery_orders where id = p_order_id;
  elsif p_kind = 'school' then
    select guardian_id into v_owner from public.school_invoices where id = p_order_id;
  else
    raise exception 'unknown_kind:%', p_kind using errcode = '22023';
  end if;

  if v_owner is null then
    return null;
  end if;

  if not (public.is_admin() or v_owner = auth.uid()) then
    raise exception 'not_your_order' using errcode = '42501';
  end if;

  select action into v_action
    from public.order_moderation_actions
   where order_kind = p_kind and order_id = p_order_id
   order by created_at desc
   limit 1;

  return v_action;
end;
$$;

comment on function public.order_moderation_outcome(text, uuid) is
  'Which admin move ended or paused this order — reject, cancel or send_back — for the order''s own owner and for an admin. The list and the app turn it into «مرفوض» or «ملغي» without a second status.';
