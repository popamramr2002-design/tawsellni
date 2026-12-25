-- ═══════════════════════════════════════════════════════════════════════════
-- 20270297_one_event_one_message.sql — a person told twice, and a party told
-- nothing
-- ═══════════════════════════════════════════════════════════════════════════
-- Two defects left over from 20270295, both in the same family: a notification
-- is not only about who receives it, it is about how many times and whether it
-- arrives at all.
--
-- ── 1. An admin cancel told the captain twice ──────────────────────────────
-- `admin_cancel_request` cancelled the request, then the trip, then inserted
-- its own «الإدارة لغت الرحلة اللي كنت ماسكها». Cancelling the trip fires
-- `trg_trips_notify_stage`, which had already told the captain «الرحلة اتلغت» —
-- so one event, two rows on one phone. A captain who learns to ignore
-- notifications is the same failure as a captain who gets none.
--
-- The explicit insert is removed and the trip trigger becomes the single writer
-- for a cancelled trip, with the words the admin path used to say. **It could
-- never have been the only message**: the insert was guarded by `v_captain is
-- not null`, and `v_captain` is selected from the same trips update that fires
-- the trigger — so whenever the insert ran, the trigger had already spoken.
-- Dropping it can only remove the duplicate, never lose the message.
--
-- ── 2. The cook was never told her order was cancelled ─────────────────────
-- `kitchen_order_notify` wrote the kitchen a row when an order arrived and the
-- customer a row when it was accepted or closed. Cancellation wrote nothing, to
-- anybody. Food could be cooking for an order that no longer existed.
--
-- The cancelled case now reaches **every member of that kitchen**, and it is
-- written as an instruction with a deadline rather than as a fact: stop cooking
-- now, or do not start. The money sentence is read out of the same rows the
-- refund uses (`20270239`): what the customer actually paid, capped at
-- `paid_amount`, split half to her when she had accepted and all back to him
-- when she had not. It is computed here, per order, rather than stated as a
-- rule, because the true answer depends on where in the order the cancellation
-- landed — before she accepted, after she accepted, or after the food left.
--
-- And the same gap on the other side: when an admin cancels a customer's order,
-- the customer hears it from this trigger too.
--
-- Verification: parsed with libpg_query and terminated; the trip trigger was run
-- against a real PostgreSQL for all six stage cases (20270297 is the fix, and
-- the run is recorded in the branch), and the kitchen branch is covered by
-- behaviour.sql assertion 15.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1a. The admin cancel stops writing its own row ─────────────────────────
-- Everything else about this function is 20270273's own text.
create or replace function public.admin_cancel_request(
  p_request_id uuid,
  p_reason text default null
) returns void
language plpgsql security definer set search_path to public as $$
declare
  v_request public.requests;
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into v_request from public.requests where id = p_request_id for update;
  if v_request.id is null then
    raise exception 'REQUEST_NOT_FOUND';
  end if;

  if v_request.status not in ('completed', 'cancelled') then
    update public.requests
       set status = 'cancelled',
           cancel_reason = coalesce(p_reason, cancel_reason),
           updated_at = now()
     where id = p_request_id;
  end if;

  update public.offers
     set status = 'rejected'
   where request_id = p_request_id
     and status = 'pending';

  -- The trip, not only the request. `delivered` is included on purpose: a
  -- delivered trip whose request is being cancelled still holds the captain's
  -- one-live-ride slot until it is closed.
  --
  -- No notification is written here. This update fires `trg_trips_notify_stage`,
  -- which tells the captain and the rider once each with the words below; the
  -- insert that used to sit here was a second row for the same event, and it
  -- could only ever fire when this update had already fired the trigger.
  update public.trips
     set status = 'cancelled',
         cancel_reason = coalesce(p_reason, cancel_reason),
         updated_at = now()
   where request_id = p_request_id
     and completed_at is null
     and status in ('accepted', 'arriving', 'arrived', 'started', 'delivered');
end $$;

comment on function public.admin_cancel_request(uuid, text) is
  'Admin-side cancel: the request, its pending offers and its open trips go together. '
  'The cancellation messages come from trg_trips_notify_stage, one row each (20270297). '
  'cancel_request stays the rider path and still refuses anyone who is not the rider.';

revoke all on function public.admin_cancel_request(uuid, text) from public;

-- ── 1b. The trip trigger is the single writer, with the admin's words ──────
-- 20270247's body, unchanged in every branch except the one that had no idea
-- who the actor was: when an admin cancels, both sides are told and the words
-- name the admin instead of saying «الرحلة اتلغت» to a man who was driving it.
create or replace function public.trg_trips_notify_stage()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_rider uuid;
  v_actor uuid := auth.uid();
  v_net numeric;
  v_admin boolean;
begin
  if new.status is not distinct from old.status then
    return new;
  end if;

  select r.rider_id into v_rider from public.requests r where r.id = new.request_id;

  if new.status = 'arriving' then
    perform public.notify_user(
      v_rider, 'trip_arriving', 'الكابتن في الطريق إليك',
      'تتبّع الكابتن على الخريطة لحد ما يوصل.',
      jsonb_build_object('request_id', new.request_id, 'trip_id', new.id)
    );

  elsif new.status = 'arrived' then
    perform public.notify_user(
      v_rider, 'trip_arrived', 'الكابتن وصل نقطة الالتقاء',
      'أعطه رمز الرحلة الظاهر في شاشة التتبع قبل الانطلاق.',
      jsonb_build_object('request_id', new.request_id, 'trip_id', new.id)
    );

  elsif new.status = 'started' then
    perform public.notify_user(
      v_rider, 'trip_started', 'بدأت الرحلة',
      'كود التسليم ظهر في شاشة التتبع — هتديه للكابتن عند الوصول.',
      jsonb_build_object('request_id', new.request_id, 'trip_id', new.id)
    );

  elsif new.status = 'delivered' then
    perform public.notify_user(
      v_rider, 'trip_delivered', 'تم التسليم',
      'قيّم الكابتن وساعدنا نحسّن الخدمة.',
      jsonb_build_object('request_id', new.request_id, 'trip_id', new.id)
    );

  elsif new.status = 'completed' then
    -- `complete_trip` writes the ledger; this row only points at it.
    v_net := coalesce(new.final_price, 0) - coalesce(new.commission_amount, 0);
    perform public.notify_user(
      new.captain_id, 'trip_completed', 'اتقفلت الرحلة',
      format('صافي أرباح الرحلة %s ج.م اتسجل في سجلك.', round(v_net, 2)),
      jsonb_build_object('request_id', new.request_id, 'trip_id', new.id)
    );

  elsif new.status = 'cancelled' then
    -- Who cancelled: the rider's own `cancel_request`, the captain's
    -- `advance_trip('cancelled')`, an admin in the panel, or a function with no
    -- caller at all. auth.uid() still carries the caller inside the
    -- security-definer functions, so the actor can be named.
    if v_actor is not distinct from v_rider then
      perform public.notify_user(
        new.captain_id, 'trip_cancelled', 'الراكب لغى الرحلة',
        coalesce(new.cancel_reason, 'الرحلة اتلغت من ناحية الراكب.'),
        jsonb_build_object('request_id', new.request_id, 'trip_id', new.id)
      );

    elsif v_actor is not distinct from new.captain_id then
      perform public.notify_user(
        v_rider, 'trip_cancelled', 'الكابتن لغى الرحلة',
        coalesce(new.cancel_reason, 'الرحلة اتلغت من ناحية الكابتن.'),
        jsonb_build_object('request_id', new.request_id, 'trip_id', new.id)
      );

    else
      -- The platform. One row each, and the words say who did it when the
      -- record knows, because «الرحلة اتلغت» to a captain who was driving it
      -- leaves him wondering whether he did something.
      v_admin := v_actor is not null and exists (
        select 1 from public.users u where u.id = v_actor and u.role = 'admin'
      );

      perform public.notify_user(
        v_rider, 'trip_cancelled',
        case when v_admin then 'الإدارة لغت رحلتك' else 'الرحلة اتلغت' end,
        coalesce(nullif(btrim(new.cancel_reason), ''),
                 case when v_admin then 'الإدارة لغت الرحلة. لو محتاج تعرف السبب كلّم الدعم.'
                      else 'الرحلة اتلغت.' end),
        jsonb_build_object('request_id', new.request_id, 'trip_id', new.id)
      );

      perform public.notify_user(
        new.captain_id, 'trip_cancelled',
        case when v_admin then 'الإدارة لغت الرحلة اللي كنت ماسكها' else 'الرحلة اتلغت' end,
        coalesce(nullif(btrim(new.cancel_reason), ''),
                 case when v_admin then 'مش محتاج تعمل حاجة.'
                      else 'الرحلة اتلغت.' end),
        jsonb_build_object('request_id', new.request_id, 'trip_id', new.id)
      );
    end if;
  end if;

  return new;
end;
$function$;

comment on function public.trg_trips_notify_stage() is
  'One row per stage change to the person the stage concerns. A cancelled trip tells the other side by name, '
  'and a platform cancellation tells both sides once each with the admin named (20270297).';

-- ── 2. The kitchen hears that its order died ───────────────────────────────
-- 20270238's body, with one branch added. The instruction is written as an
-- instruction: what to stop doing, and what happens to the money, read from the
-- same rows the refund reads.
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
  v_actor  uuid := auth.uid();
  v_member record;
  v_accepted boolean;
  v_paid   numeric;
  v_share  numeric;
  v_what   text;
  v_money  text;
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
    elsif new.status = 'cancelled' and old.status is distinct from 'cancelled' then
      -- ── the order died: tell the kitchen what to do, and the money ──────
      v_accepted := old.status <> 'pending';

      -- What the customer actually paid on this order: his own balance-moving
      -- debit, capped at what the order says was prepaid. The same two numbers
      -- `kitchen_cancel_order` refunds from (20270239), so the sentence here
      -- and the credit there cannot disagree.
      select least(
               coalesce((
                 select sum(-t.amount) from public.transactions t
                  where t.user_id = new.user_id
                    and t.affects_balance
                    and t.amount < 0
                    and t.ref like 'kitchen_order:' || new.id::text || '%'
               ), 0),
               coalesce(new.paid_amount, 0)
             )
        into v_paid;

      -- Her half when she had accepted, nothing when she had not. The customer's
      -- half takes the rounding, exactly as the refund does.
      v_share := case when v_accepted then v_paid - round(v_paid / 2.0, 2) else 0 end;

      v_what := case
        when old.status = 'pending'
          then 'اتلغى قبل ما تقبليه. مفيش حاجة تتطبخ.'
        when old.status in ('accepted', 'preparing')
          then 'اتلغى قبل ما يخرج. وقّفي التحضير دلوقتي — الأكل مش هيتبعت.'
        else
          'اتلغى وهو في الطريق. متطبخيش حاجة تانية عليه.'
      end;

      v_money := case
        when v_share > 0
          then ' ونصيب المطبخ من العربون ' || round(v_share, 2)::text || ' ج فضل معاك.'
        when v_paid > 0
          then ' والعربون (' || round(v_paid, 2)::text || ' ج) رجع للعميل كله.'
        else
          ' ومفيش عربون اتدفع على الطلب ده، فمفيش فلوس هتتحاسب عليها.'
      end;

      v_title := case
        when old.status = 'pending' then 'طلب اتلغى قبل القبول'
        when old.status in ('accepted', 'preparing') then 'طلب اتلغى — وقّفي التحضير'
        else 'طلب اتلغى وهو في الطريق'
      end;

      -- Every member of that kitchen, not only the owner: the one cooking may
      -- not be the one who signed up.
      for v_member in
        select m.user_id from public.kitchen_members m where m.kitchen_id = new.kitchen_id
      loop
        insert into public.notifications (user_id, kind, title, body, payload)
        values (
          v_member.user_id,
          'kitchen_order_cancelled',
          v_title,
          'طلب #' || v_ref || ' ' || v_what || v_money,
          jsonb_build_object('kind', 'kitchen_order_cancelled',
                             'kitchen_order_id', new.id,
                             'kitchen_id', new.kitchen_id,
                             'was_accepted', v_accepted,
                             'cook_share', round(v_share, 2))
        );
      end loop;

      -- And the customer, when it was not the customer who cancelled: an admin
      -- in the panel can cancel her order, and she was otherwise told nothing.
      if new.user_id is not null
         and v_actor is not null
         and v_actor <> new.user_id then
        insert into public.notifications (user_id, kind, title, body, payload)
        values (
          new.user_id,
          'kitchen_order_cancelled',
          'طلبك اتلغى',
          'طلب #' || v_ref || ' اتلغى من ناحية الإدارة.' ||
            case when v_paid > 0
                 then ' والعربون (' || round(round(v_paid / 2.0, 2), 2)::text || ' ج) رجع لمحفظتك.'
                 else '' end,
          jsonb_build_object('kind', 'kitchen_order_cancelled',
                             'kitchen_order_id', new.id,
                             'kitchen_id', new.kitchen_id)
        );
      end if;

      -- The push, on the same hook as every other kitchen row: best effort, and
      -- the rows above are the record.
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
            'user_id', new.user_id,
            'kind', 'kitchen_order_cancelled',
            'title', v_title,
            'body', 'طلب #' || v_ref || ' اتلغى',
            'order_id', new.id
          ),
          headers := '{"Content-Type": "application/json"}'::jsonb
        );
      exception when others then
        null;
      end;

      return new;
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

comment on function public.kitchen_order_notify() is
  'Tells the cook a new order arrived, the customer when the kitchen accepts and when the order closes, '
  'and every member of the kitchen when the order is cancelled — with what to stop doing and what happens to the deposit (20270297).';
