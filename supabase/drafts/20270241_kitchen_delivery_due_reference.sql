-- DRAFT — the database half of the captain's order number. The database agent
-- owns this surface; it is here so the two changes land together.
--
-- `kitchen_delivery_view` hands the captain an order id and nothing a person can
-- say out loud, so the screen printed a prefix of the uuid — «طلب رقم order-» on
-- the first render. `kitchen_orders.reference` already exists (`K-0008`), and
-- this read is the one the screen already calls for the money, so it returns the
-- reference and the day beside it. One round trip, no new function.

create or replace function public.kitchen_delivery_due(p_request_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_order   public.kitchen_orders%rowtype;
  v_captain uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('error', 'not_signed_in');
  end if;

  select t.captain_id into v_captain
    from public.trips t
   where t.request_id = p_request_id
   limit 1;

  if not public.is_admin() and (v_captain is null or v_captain <> auth.uid()) then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_order
    from public.kitchen_orders o
   where o.request_id = p_request_id
   limit 1;

  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;

  return jsonb_build_object(
    'total', v_order.total,
    'paid_amount', v_order.paid_amount,
    -- The money in his hand. Never `total`.
    'due_amount', v_order.due_amount,
    'due_method', v_order.due_method,
    -- The number he quotes on the phone, and the day, for an order written
    -- before the column existed. Null is a real answer: the screen names the
    -- kitchen instead of inventing an order number.
    'reference', v_order.reference,
    'created_at', v_order.created_at
  );
end $$;

revoke all on function public.kitchen_delivery_due(uuid) from public, anon;
grant execute on function public.kitchen_delivery_due(uuid) to authenticated;
