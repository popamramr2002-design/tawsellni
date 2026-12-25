-- 20270247_lost_columns_and_push_triggers.sql
--
-- Production has four columns and six triggers that the record never creates.
--
-- Every one of the triggers is a push or a notification: an OTP arriving, a
-- request cancelled, a trip changing stage, a delivery code minted, a kitchen
-- dispatch alert, a new offer reaching a captain. A database rebuilt from this
-- repository sends NONE of them, and nothing in CI could tell, because the
-- fingerprint compared names and this is the shape of a hand-made object that
-- was never written down. Push works in production because somebody made it work
-- there; the record has never known about it. That is the same shape as
-- `advance_trip` disagreeing with the repo for a day.
--
-- The four columns:
--   trips.proof_uploaded_at                    the proof a captain attached
--   notifications.kind                         what the notification was
--   user_safety_settings.require_delivery_code the switch that makes delivery
--                                              proof required - the column whose
--                                              absence is why advance_trip
--                                              disagreed with production
--   kitchen_orders.customer_name               the name the cook reads
--
-- Everything here is idempotent on purpose. Applied to production it must change
-- nothing; applied to an empty database it must produce production. The bodies
-- are production's own, dumped with pg_get_functiondef, not retyped.

CREATE OR REPLACE FUNCTION public.mint_delivery_code()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
                                        begin
                                          insert into public.delivery_codes (request_id, code)
                                            values (new.id, lpad((floor(random() * 10000))::int::text, 4, '0'))
                                              on conflict (request_id) do nothing;
                                                return new;
                                                end;
                                                $function$;

CREATE OR REPLACE FUNCTION public.trg_requests_notify_cancel()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
                                                                                                                                                                                                                                                                                                                                                                                                                                                             begin
                                                                                                                                                                                                                                                                                                                                                                                                                                                               if new.status = 'cancelled'::public.request_status
                                                                                                                                                                                                                                                                                                                                                                                                                                                                    and old.status is distinct from 'cancelled'::public.request_status then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                        insert into public.notifications (user_id, title, body, payload, kind)
                                                                                                                                                                                                                                                                                                                                                                                                                                                                            select o.captain_id,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       'الطلب اتلغى',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  'الراكب لغى الطلب قبل ما تقبله.',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             jsonb_build_object('request_id', new.id, 'kind', 'request_cancelled'),
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        'request_cancelled'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              from public.offers o
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   where o.request_id = new.id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          and o.status = 'pending'::public.offer_status;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            end if;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              return new;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              end;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              $function$;

CREATE OR REPLACE FUNCTION public.trg_offers_notify_rider()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
                                                         declare
                                                           v_rider uuid;
                                                           begin
                                                             -- `captain_accept_request` inserts an already-accepted offer; the rider is
                                                               -- told about that by the accept path, not here.
                                                                 if new.status <> 'pending'::public.offer_status then
                                                                     return new;
                                                                       end if;

                                                                         select r.rider_id into v_rider from public.requests r where r.id = new.request_id;

                                                                           perform public.notify_user(
                                                                               v_rider,
                                                                                   'offer_new',
                                                                                       'عرض جديد على طلبك',
                                                                                           format('كابتن عرض %s ج.م على طلبك — افتح العروض واختار.', new.price),
                                                                                               jsonb_build_object('request_id', new.request_id, 'offer_id', new.id)
                                                                                                 );
                                                                                                   return new;
                                                                                                   end;
                                                                                                   $function$;

CREATE OR REPLACE FUNCTION public.trg_trips_notify_stage()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
                                                                                                   declare
                                                                                                     v_rider uuid;
                                                                                                       v_actor uuid := auth.uid();
                                                                                                         v_net numeric;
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
                                                                                                                                                                                                                                                                             -- Who cancelled: the rider's own `cancel_request`, or the captain's
                                                                                                                                                                                                                                                                                 -- `advance_trip('cancelled')`. auth.uid() still carries the caller inside
                                                                                                                                                                                                                                                                                     -- the security-definer functions, so the actor can be named; an admin
                                                                                                                                                                                                                                                                                         -- action falls through to telling both sides.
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
                                                                                                                                                                                                                                                                                                                                                                                   perform public.notify_user(
                                                                                                                                                                                                                                                                                                                                                                                           v_rider, 'trip_cancelled', 'الرحلة اتلغت',
                                                                                                                                                                                                                                                                                                                                                                                                   coalesce(new.cancel_reason, 'الرحلة اتلغت.'),
                                                                                                                                                                                                                                                                                                                                                                                                           jsonb_build_object('request_id', new.request_id, 'trip_id', new.id)
                                                                                                                                                                                                                                                                                                                                                                                                                 );
                                                                                                                                                                                                                                                                                                                                                                                                                       perform public.notify_user(
                                                                                                                                                                                                                                                                                                                                                                                                                               new.captain_id, 'trip_cancelled', 'الرحلة اتلغت',
                                                                                                                                                                                                                                                                                                                                                                                                                                       coalesce(new.cancel_reason, 'الرحلة اتلغت.'),
                                                                                                                                                                                                                                                                                                                                                                                                                                               jsonb_build_object('request_id', new.request_id, 'trip_id', new.id)
                                                                                                                                                                                                                                                                                                                                                                                                                                                     );
                                                                                                                                                                                                                                                                                                                                                                                                                                                         end if;
                                                                                                                                                                                                                                                                                                                                                                                                                                                           end if;

                                                                                                                                                                                                                                                                                                                                                                                                                                                             return new;
                                                                                                                                                                                                                                                                                                                                                                                                                                                             end;
                                                                                                                                                                                                                                                                                                                                                                                                                                                             $function$;

CREATE OR REPLACE FUNCTION public.notify_otp_request_push()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  hook_secret text;
begin
  if new.delivery_mode is distinct from 'manual' then
    return new;
  end if;

  select value into hook_secret from public.admin_push_secrets where key = 'PUSH_WEBHOOK_SECRET';

  perform net.http_post(
    url := 'https://myptlgscewojxsisulwt.supabase.co/functions/v1/notify-otp-request',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-webhook-secret', coalesce(hook_secret, '')
    ),
    body := jsonb_build_object(
      'type', tg_op,
      'table', tg_table_name,
      'schema', tg_table_schema,
      'record', to_jsonb(new),
      'old_record', null
    ),
    timeout_milliseconds := 5000
  );
  return new;
end $function$;

-- The four columns production has and the record never created.
alter table public.trips add column if not exists proof_uploaded_at timestamptz;
alter table public.notifications add column if not exists kind text;
alter table public.user_safety_settings add column if not exists require_delivery_code boolean not null default true;
alter table public.kitchen_orders add column if not exists customer_name text;

-- The six triggers, with production's own definitions.
drop trigger if exists otp_requests_push on public.otp_requests;
create trigger otp_requests_push after insert on public.otp_requests
  for each row execute function notify_otp_request_push();

drop trigger if exists trg_requests_notify_cancel on public.requests;
create trigger trg_requests_notify_cancel after update of status on public.requests
  for each row execute function trg_requests_notify_cancel();

drop trigger if exists trg_requests_delivery_code on public.requests;
create trigger trg_requests_delivery_code after insert on public.requests
  for each row execute function mint_delivery_code();

drop trigger if exists trg_trips_notify_stage on public.trips;
create trigger trg_trips_notify_stage after update of status on public.trips
  for each row execute function trg_trips_notify_stage();

drop trigger if exists trg_offers_notify_rider on public.offers;
create trigger trg_offers_notify_rider after insert on public.offers
  for each row execute function trg_offers_notify_rider();

drop trigger if exists kitchen_dispatch_alerts_push on public.kitchen_dispatch_alerts;
create trigger kitchen_dispatch_alerts_push after insert on public.kitchen_dispatch_alerts
  for each row execute function kitchen_dispatch_alert_push();

-- Two grants production has on `kitchens` and the record does not: the public
-- kitchen list is read before anyone signs in.
grant select on public.kitchens to anon;
grant select on public.kitchens to authenticated;
