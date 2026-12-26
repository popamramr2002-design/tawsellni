-- 20270344_order_moderation_functions.sql
--
-- The three moves the admin asked for, in one place: رفض before the order is
-- taken, إلغاء after it started, and إرجاع للتعديل while it waits for the
-- customer. Each one needs a written reason and a party to carry it, each one
-- records itself in `order_moderation_actions` (20270343), and each one tells
-- the customer in their own language.
--
-- The money and the closing stay where they already live: a ride is cancelled
-- through `admin_cancel_request`, a kitchen order through
-- `admin_stop_kitchen_order`, so a cancelled order still has one definition and
-- one refund path. This function decides *which* move is allowed and writes the
-- record; it does not re-implement either.
--
-- `customer_resume_order` is the other half: an order sent back resumes where it
-- was once the customer changes what he was told to change. Only its own owner
-- can resume it, and only from `returned`.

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
      update public.shipments set status = 'cancelled' where id = p_order_id;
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

comment on function public.admin_moderate_order(text, uuid, text, text, text) is
  'The admin''s three moves on any order: reject before it is taken, cancel after it started, send back for modification. A reason is required, the customer is told, and the move is recorded with the party who carries it.';

create or replace function public.customer_resume_order(
  p_kind text,
  p_order_id uuid
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_owner  uuid;
  v_status text;
  v_back   text;
begin
  if p_kind not in ('ride', 'shipment', 'kitchen', 'grocery') then
    raise exception 'unknown_kind:%', p_kind using errcode = '22023';
  end if;

  if p_kind = 'ride' then
    select rider_id, status::text into v_owner, v_status from public.requests where id = p_order_id for update;
  elsif p_kind = 'shipment' then
    select rider_id, status into v_owner, v_status from public.shipments where id = p_order_id for update;
  elsif p_kind = 'kitchen' then
    select user_id, status into v_owner, v_status from public.kitchen_orders where id = p_order_id for update;
  else
    select user_id, status into v_owner, v_status from public.grocery_orders where id = p_order_id for update;
  end if;

  if v_owner is null or v_owner <> auth.uid() then
    raise exception 'not_your_order' using errcode = '42501';
  end if;
  if v_status <> 'returned' then
    raise exception 'not_returned:%', v_status using errcode = '22023';
  end if;

  select previous_status into v_back
    from public.order_moderation_actions
   where order_kind = p_kind and order_id = p_order_id and action = 'send_back'
   order by created_at desc limit 1;

  v_back := coalesce(nullif(v_back, 'returned'), case p_kind when 'ride' then 'searching' else 'pending' end);

  if p_kind = 'ride' then
    update public.requests set status = v_back::public.request_status, updated_at = now() where id = p_order_id;
  elsif p_kind = 'shipment' then
    update public.shipments set status = v_back where id = p_order_id;
  elsif p_kind = 'kitchen' then
    update public.kitchen_orders set status = v_back, updated_at = now() where id = p_order_id;
  else
    update public.grocery_orders set status = v_back where id = p_order_id;
  end if;

  return jsonb_build_object('kind', p_kind, 'id', p_order_id, 'status', v_back);
end;
$$;

comment on function public.customer_resume_order(text, uuid) is
  'The customer''s half of «إرجاع للتعديل»: his own order, only while it is returned, goes back to the status it had before the admin sent it back.';

-- The list marks an order whose customer wrote something abusive, without the
-- panel opening every order. The words come from `order_abuse_words` in the
-- panel, and the match happens here so the rule has one home: the panel asks
-- which of the orders on this page are marked, in one call.
create or replace function public.abusive_order_ids(
  p_kind text,
  p_ids uuid[]
) returns uuid[]
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  with words as (
    select lower(btrim(word)) as word
      from public.app_settings s,
           jsonb_array_elements_text(case when jsonb_typeof(s.value) = 'array' then s.value else '[]'::jsonb end) as word
     where s.key = 'order_abuse_words'
       and btrim(word) <> ''
  ),
  texts as (
    select r.id, lower(coalesce(r.notes, '')) as body
      from public.requests r
     where p_kind = 'ride' and r.id = any(p_ids)
    union all
    select s.id, lower(coalesce(s.notes, '')) as body
      from public.shipments s
     where p_kind = 'shipment' and s.id = any(p_ids)
    union all
    select k.id, lower(coalesce(k.notes, '')) as body
      from public.kitchen_orders k
     where p_kind = 'kitchen' and k.id = any(p_ids)
    union all
    select g.id, lower(coalesce(g.notes, '')) as body
      from public.grocery_orders g
     where p_kind = 'grocery' and g.id = any(p_ids)
  )
  select coalesce(array_agg(distinct t.id), '{}'::uuid[])
    from texts t
   where exists (select 1 from words w where t.body like '%' || w.word || '%');
$$;

comment on function public.abusive_order_ids(text, uuid[]) is
  'Which of these orders carry abusive words in the customer''s own notes, read from the panel''s order_abuse_words list. One call per page, so the list marks them without opening each order.';
