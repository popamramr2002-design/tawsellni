-- ===========================================================================
-- 20270374 - a food order is delivered with proof, or it is not delivered
-- ===========================================================================
-- set_kitchen_order_status let any member of the kitchen move an order to
-- 'delivered' with nothing behind it: no photo of the handover, no code from the
-- person who took the food. The cook is the party with the least interest in the
-- customer receiving anything, and she could close her own order from her own
-- phone. Rides have required both since 22 December; food orders never have.
--
-- The check lives here and not beside the captain's path because this function
-- is the one door every transition goes through, including the cook's own
-- screen. A guard on the captain's path only would leave her door open.
--
-- The switches are the admin's, then the captain's own setting, through
-- delivery_photo_required() and delivery_code_required() - the same chain
-- advance_trip reads, so one fact has one reader. For an order with no trip yet
-- those functions have no trip to ask about and answer true; here the admin's
-- master answers instead, because a cook delivering alone must not be blocked by
-- a question about a trip that does not exist.
--
-- Two refusals, one per missing thing, each named, so the screen can tell a
-- captain which one he still owes rather than showing a generic error.
--
-- Scoped to the one transition: accepted, preparing, on_the_way and cancelled
-- are untouched, which is what the cook's screen presses all day.

CREATE OR REPLACE FUNCTION public.set_kitchen_order_status(p_order_id uuid, p_status text, p_prep_minutes integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_order public.kitchen_orders%rowtype;
  v_allowed boolean;
  v_prep integer;
  v_longest integer;
  v_trip_id uuid;
  v_need_photo boolean;
  v_need_code boolean;
  v_has_photo boolean;
  v_has_code boolean;
begin
  select * into v_order from public.kitchen_orders where id = p_order_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;
  if not (is_admin() or is_kitchen_member(v_order.kitchen_id)) then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  -- The whole transition table, in one place, so no screen can invent a jump.
  v_allowed := case v_order.status
    when 'pending' then p_status in ('accepted', 'rejected', 'cancelled')
    when 'accepted' then p_status in ('preparing', 'cancelled')
    when 'preparing' then p_status in ('cancelled')
    when 'dispatching' then p_status in ('on_the_way', 'delivered', 'cancelled')
    when 'dispatch_stalled' then p_status in ('on_the_way', 'delivered', 'cancelled')
    when 'on_the_way' then p_status in ('delivered')
    else false
  end;

  if not v_allowed then
    return jsonb_build_object('error', 'invalid_transition', 'from', v_order.status, 'to', p_status);
  end if;

  if p_status = 'delivered' then
    select t.id into v_trip_id
      from public.trips t
     where t.request_id = v_order.request_id
     order by t.created_at desc
     limit 1;

    -- The admin master is the whole answer when there is no trip to ask about.
    v_need_photo := case
      when v_trip_id is null then coalesce(
        (select (value #>> '{}')::boolean from public.app_settings
          where key = 'delivery_photo_required'), true)
      else public.delivery_photo_required(v_trip_id) end;
    v_need_code := case
      when v_trip_id is null then coalesce(
        (select (value #>> '{}')::boolean from public.app_settings
          where key = 'delivery_code_required'), true)
      else public.delivery_code_required(v_trip_id) end;

    v_has_photo := v_trip_id is not null and exists (
      select 1 from public.trips t
       where t.id = v_trip_id and t.proof_photo_url is not null);
    v_has_code := v_order.request_id is not null and exists (
      select 1 from public.delivery_codes c
       where c.request_id = v_order.request_id and c.verified_at is not null);

    if v_need_photo and not v_has_photo then
      return jsonb_build_object(
        'error', 'delivery_photo_missing',
        'order_id', p_order_id,
        'hint', 'a photo of the handover is required before this order is delivered');
    end if;
    if v_need_code and not v_has_code then
      return jsonb_build_object(
        'error', 'delivery_code_missing',
        'order_id', p_order_id,
        'hint', 'the code the receiver gives is required before this order is delivered');
    end if;
  end if;

  if p_status = 'accepted' then
    -- The longest dish on the order, matched on the snapshot's `dish_id` and
    -- scoped to this kitchen so a stale id cannot borrow another kitchen's time.
    select max(d.prep_minutes) into v_longest
      from jsonb_array_elements(v_order.items) as item
      join public.kitchen_dishes d
        on d.id = (item->>'dish_id')::uuid
       and d.kitchen_id = v_order.kitchen_id
     where d.prep_minutes is not null;

    -- Her override, then the longest dish, then her kitchen's number, then the
    -- admin's default, then 45. `nullif(..., 0)` because a kitchen whose
    -- `prep_minutes` is 0 has not set one, and zero minutes is not a promise.
    v_prep := coalesce(
      p_prep_minutes,
      v_longest,
      nullif((select prep_minutes from public.kitchens where id = v_order.kitchen_id), 0),
      nullif((select (value #>> '{}')::integer from public.app_settings
               where key = 'kitchen_prep_default_minutes'
                 and jsonb_typeof(value) = 'number'), 0),
      45
    );

    -- A caller can still send nonsense; the column's check would raise on it, and a
    -- raise inside the accept press looks like a broken button. Clamped, and the
    -- clamp is stated rather than silent: the check above still holds.
    v_prep := least(greatest(v_prep, 1), 240);

    update public.kitchen_orders
       set status = p_status,
           prep_minutes = v_prep,
           ready_at = now() + make_interval(mins => v_prep)
     where id = p_order_id;

    return jsonb_build_object(
      'order_id', p_order_id,
      'status', p_status,
      'prep_minutes', v_prep,
      'ready_at', (select ready_at from public.kitchen_orders where id = p_order_id)
    );
  end if;

  update public.kitchen_orders set status = p_status where id = p_order_id;
  return jsonb_build_object('order_id', p_order_id, 'status', p_status);
end $function$
