-- ═══════════════════════════════════════════════════════════════════════════
-- 20270238_kitchen_order_notifications.sql — the cook hears about the order
-- ═══════════════════════════════════════════════════════════════════════════
-- A new kitchen order told nobody. The cook learned about it from a cron job that
-- runs once a minute (`kitchen-order-awaiting-acceptance`), which is acceptable as
-- a backstop and not as the only way she finds out she has food to cook. The
-- customer heard nothing at all when the kitchen accepted.
--
-- This writes the durable `notifications` row on the three moments that matter —
-- the order arrives, she accepts, the order closes — and then, if the push hook
-- is configured, posts it. The row is the record; the push is the courtesy. A
-- missing hook URL or secret is not an error: the row still lands, and the panel
-- and the app still read it.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.kitchen_order_notify()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_owner  uuid;
  v_url    text;
  v_secret text;
  v_title  text;
  v_body   text;
  v_kind   text;
  v_to     uuid;
  v_ref    text;
begin
  v_ref := coalesce(new.reference, left(new.id::text, 6));

  if tg_op = 'INSERT' then
    select m.user_id into v_owner
      from public.kitchen_members m
     where m.kitchen_id = new.kitchen_id
     order by (m.role = 'owner') desc, m.created_at
     limit 1;

    if v_owner is null then
      return new;
    end if;

    v_to    := v_owner;
    v_kind  := 'kitchen_order_new';
    v_title := 'طلب جديد';
    v_body  := 'عندك طلب جديد #' || v_ref || ' بقيمة ' || coalesce(new.total, 0)::text || ' جنيه';

  elsif tg_op = 'UPDATE' then
    if new.status = 'accepted' and old.status is distinct from 'accepted' then
      v_to    := new.user_id;
      v_kind  := 'kitchen_order_accepted';
      v_title := 'المطبخ قبل طلبك';
      v_body  := 'طلبك #' || v_ref || ' اتقبل وهيبدأ التحضير';
    elsif new.status = 'closed' and old.status is distinct from 'closed' then
      v_to    := new.user_id;
      v_kind  := 'kitchen_order_closed';
      v_title := 'طلبك اتقفل';
      v_body  := 'طلبك #' || v_ref || ' خلص — شكراً لطلبك';
    else
      return new;
    end if;
  else
    return new;
  end if;

  if v_to is null then
    return new;
  end if;

  insert into public.notifications (user_id, kind, title, body, payload)
  values (v_to, v_kind, v_title, v_body,
          jsonb_build_object('order_id', new.id, 'reference', new.reference));

  -- The push, on the same hook the dispatch alert uses, and failing closed on the
  -- same two missing pieces. No URL or no secret means no push, not a failed order.
  select value #>> '{}' into v_url from public.app_settings where key = 'kitchen_dispatch_hook_url';
  if v_url is null or btrim(v_url) = '' then
    return new;
  end if;
  select value into v_secret from public.admin_push_secrets where key = 'PUSH_WEBHOOK_SECRET';
  if v_secret is null or btrim(v_secret) = '' then
    return new;
  end if;

  begin
    perform net.http_post(
      url := v_url,
      body := jsonb_build_object(
        'secret', v_secret,
        'user_id', v_to,
        'kind', v_kind,
        'title', v_title,
        'body', v_body,
        'order_id', new.id
      ),
      headers := '{"Content-Type": "application/json"}'::jsonb
    );
  exception when others then
    -- The row above is the record. A push that fails must never fail an order.
    null;
  end;

  return new;
end;
$function$;

drop trigger if exists trg_kitchen_order_notify on public.kitchen_orders;
create trigger trg_kitchen_order_notify
  after insert or update of status on public.kitchen_orders
  for each row execute function public.kitchen_order_notify();

comment on function public.kitchen_order_notify() is
  'Tells the cook a new order arrived, and the customer when the kitchen accepts and when the order closes (20270238). The notifications row is the record; the push to the dispatch hook is best effort.';
