-- 20270348_order_moderation_reason_on_the_row.sql
--
-- A pending parcel had no admin cancel at all: the panel's order dialog drew the
-- cancel button for rides only, and the one cancel that exists in the database
-- (`courier_cancel_shipment`) belongs to the courier and, for a parcel nobody has
-- taken, releases it back to the list rather than cancelling it. So a parcel that
-- should not exist could not be stopped by anybody once the rider's own window
-- closed.
--
-- The moderation move from 20270344 already reaches a parcel — it refuses one
-- that has started, cancels a pending one through the same single path, records
-- the reason and tells the customer. What it did not do is put the reason on the
-- parcel's own row, which is where a cancelled ride keeps it and where whoever
-- opens the parcel later looks first. That is the whole of this migration.
--
-- Grocery orders have no reason column of their own, so for them the reason lives
-- in `order_moderation_actions` and in the customer's notice, and nowhere else.

create or replace function public.admin_moderate_order(
  p_kind text,
  p_order_id uuid,
  p_action text,
  p_reason text,
  p_blamed_party text default 'none'
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_reason   text := btrim(coalesce(p_reason, ''));
  v_min      int;
  v_blame    text := coalesce(nullif(btrim(p_blamed_party), ''), 'none');
  v_owner    uuid;
  v_status   text;
  v_after    text;
  v_not_started boolean;
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  if p_kind not in ('ride', 'shipment', 'kitchen', 'grocery', 'school') then
    raise exception 'unknown_kind:%', p_kind using errcode = '22023';
  end if;
  if p_action not in ('reject', 'cancel', 'send_back') then
    raise exception 'unknown_action:%', p_action using errcode = '22023';
  end if;
  if v_blame not in ('customer', 'captain', 'kitchen', 'none') then
    raise exception 'unknown_blamed_party:%', v_blame using errcode = '22023';
  end if;

  select coalesce(((value #>> '{}')::int), 4) into v_min
    from public.app_settings where key = 'order_moderation_reason_min_chars';
  v_min := coalesce(v_min, 4);

  -- A reason that reaches the customer cannot be empty or a single word.
  if length(v_reason) < v_min then
    raise exception 'reason_required:%', v_min using errcode = '22023';
  end if;

  -- ── Read the order this move is about, locked, and find its owner ─────────
  if p_kind = 'ride' then
    select rider_id, status::text into v_owner, v_status
      from public.requests where id = p_order_id for update;
    v_not_started := v_status in ('draft', 'searching', 'offered', 'pending');
  elsif p_kind = 'shipment' then
    select rider_id, status into v_owner, v_status
      from public.shipments where id = p_order_id for update;
    v_not_started := v_status = 'pending';
  elsif p_kind = 'kitchen' then
    select user_id, status into v_owner, v_status
      from public.kitchen_orders where id = p_order_id for update;
    v_not_started := v_status = 'pending';
  elsif p_kind = 'grocery' then
    select user_id, status into v_owner, v_status
      from public.grocery_orders where id = p_order_id for update;
    v_not_started := v_status = 'pending';
  else
    select guardian_id, status into v_owner, v_status
      from public.school_invoices where id = p_order_id for update;
    v_not_started := v_status = 'pending';
  end if;

  if v_owner is null and v_status is null then
    raise exception 'order_not_found:%', p_order_id using errcode = 'P0002';
  end if;

  if v_status in ('completed', 'delivered', 'closed', 'cancelled', 'refunded', 'rejected', 'returned') then
    raise exception 'already_closed:%', v_status using errcode = '22023';
  end if;

  if p_action = 'reject' and not v_not_started then
    -- «رفض» is the move before anybody took the order. Once a captain or a cook
    -- has it, the move is إلغاء, because money and a person's time are involved.
    raise exception 'already_started:%', v_status using errcode = '22023';
  end if;

  if p_action = 'send_back' and p_kind = 'school' then
    raise exception 'send_back_not_supported:school' using errcode = '22023';
  end if;

  -- ── Do the move ──────────────────────────────────────────────────────────
  if p_action in ('reject', 'cancel') then
    v_after := 'cancelled';
    if p_kind = 'ride' then
      perform public.admin_cancel_request(p_order_id, v_reason);
    elsif p_kind = 'kitchen' then
      perform public.admin_stop_kitchen_order(p_order_id, v_reason);
    elsif p_kind = 'shipment' then
      -- The row carries the reason, the way a cancelled ride carries it in
      -- `requests.cancel_reason`: whoever opens the parcel later reads why it
      -- stopped, without joining the record.
      update public.shipments
         set status = 'cancelled', cancel_reason = v_reason
       where id = p_order_id;
    elsif p_kind = 'grocery' then
      update public.grocery_orders set status = 'cancelled' where id = p_order_id;
    else
      update public.school_invoices set status = 'cancelled' where id = p_order_id;
    end if;
  else
    v_after := 'returned';
    if p_kind = 'ride' then
      update public.requests set status = 'returned', updated_at = now() where id = p_order_id;
    elsif p_kind = 'shipment' then
      update public.shipments set status = 'returned' where id = p_order_id;
    elsif p_kind = 'kitchen' then
      update public.kitchen_orders set status = 'returned', updated_at = now() where id = p_order_id;
    else
      update public.grocery_orders set status = 'returned' where id = p_order_id;
    end if;
  end if;

  -- ── The customer hears it, with the reason, in words ─────────────────────
  if v_owner is not null then
    perform public.notify_user(
      v_owner,
      'order_moderation',
      case p_action
        when 'reject' then 'طلبك اترفض'
        when 'cancel' then 'طلبك اتلغى'
        else 'طلبك رجع للتعديل'
      end,
      case p_action
        when 'send_back' then v_reason || ' — عدّل اللي مطلوب والطلب هيكمل.'
        else v_reason
      end,
      jsonb_build_object('order_kind', p_kind, 'order_id', p_order_id, 'action', p_action, 'blamed_party', v_blame)
    );
  end if;

  insert into public.order_moderation_actions
    (order_kind, order_id, action, reason, blamed_party, previous_status, status_after)
  values
    (p_kind, p_order_id, p_action, v_reason, v_blame, v_status, v_after);

  return jsonb_build_object(
    'kind', p_kind, 'id', p_order_id, 'action', p_action,
    'previous_status', v_status, 'status', v_after, 'blamed_party', v_blame
  );
end;
$$;
