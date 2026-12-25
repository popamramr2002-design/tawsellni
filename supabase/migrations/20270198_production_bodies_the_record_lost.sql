-- 20270198_production_bodies_the_record_lost.sql — nine functions, decided one
-- by one against production
-- ═══════════════════════════════════════════════════════════════════════════
-- On 2026-12-25 the record and production were compared with the fingerprint's
-- function bodies normalised, which left ten real differences instead of 41.
-- Each was read on both sides and decided. This file carries the decisions.
--
-- Eight are production's own definition, read with pg_get_functiondef: in each
-- of these production is ahead of the record, and the record's version would
-- undo a fix that is running today.
--
--   advance_trip          requires the delivery photo (PROOF_REQUIRED) and reads
--                         require_delivery_code from the rider's safety snapshot
--   cancel_request        rider_id is distinct from auth.uid(), so a stranger
--                         cannot cancel a guest request; three cancellations in
--                         seven days costs 0.2 of rating
--   captain_accept_request gates on female_only_relaxed + female_only_window_active
--   create_guest_request  returns an explicit column list, not select *
--   get_public_settings   returns key and value only, not every column
--   rate_trip             only the ride's own rider may rate it
--   rider_confirm_delivery lets the captain confirm for a guest rider, and an
--                         admin override
--   company_commission_rate  production's 10::numeric cast
--
-- The ninth is a union, written here rather than captured from either side:
-- `captain_collect_cod`. The record has an idempotent success for a retry and a
-- named not_cod_or_not_yours refusal; production has neither, but it does put
-- `payment_status = 'cod_to_carrier'` on the write itself. Production's version
-- alone answers a retry with an error, so a courier who taps twice sees a
-- failure for work already done. This file keeps the record's answers and adds
-- production's guard.
--
-- `place_grocery_order` is deliberately NOT here: its two settings functions do
-- not exist in production, and what they would return is not what production
-- charges. The note at the end of this file says why.
-- ═══════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.advance_trip(p_trip_id uuid, p_status trip_status)
 RETURNS trips
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
                                                                                       declare
                                                                                         v_uid uuid := auth.uid();
                                                                                           v_now timestamptz := now();
                                                                                             v_trip public.trips;
                                                                                               v_min_ride interval := interval '2 minutes';
                                                                                                 v_require_code boolean;
                                                                                                 begin
                                                                                                   if v_uid is null then
                                                                                                       raise exception 'unauthorized';
                                                                                                         end if;

                                                                                                           select * into v_trip from public.trips where id = p_trip_id for update;
                                                                                                             if not found then
                                                                                                                 raise exception 'TRIP_NOT_FOUND';
                                                                                                                   end if;

                                                                                                                     -- Only the trip's captain (or an admin) drives the trip.
                                                                                                                       if not (v_trip.captain_id = v_uid or public.is_admin()) then
                                                                                                                           raise exception 'FORBIDDEN';
                                                                                                                             end if;

                                                                                                                               if v_trip.status = 'cancelled' then
                                                                                                                                   raise exception 'TRIP_CANCELLED';
                                                                                                                                     end if;
                                                                                                                                       if v_trip.status = 'completed' and p_status <> 'completed'::public.trip_status then
                                                                                                                                           raise exception 'TRIP_ALREADY_FINISHED';
                                                                                                                                             end if;

                                                                                                                                               -- accepted -> arriving
                                                                                                                                                 if p_status = 'arriving' then
                                                                                                                                                     if v_trip.status not in ('accepted', 'arriving') then
                                                                                                                                                           raise exception 'INVALID_TRANSITION'
                                                                                                                                                                   using detail = format('current=%s requested=%s', v_trip.status, p_status);
                                                                                                                                                                       end if;
                                                                                                                                                                           update public.trips
                                                                                                                                                                                  set status = 'arriving',
                                                                                                                                                                                             accepted_at = coalesce(accepted_at, v_now),
                                                                                                                                                                                                        updated_at = v_now
                                                                                                                                                                                                             where id = p_trip_id
                                                                                                                                                                                                                 returning * into v_trip;

                                                                                                                                                                                                                   -- accepted/arriving -> arrived
                                                                                                                                                                                                                     elsif p_status = 'arrived' then
                                                                                                                                                                                                                         if v_trip.status not in ('accepted', 'arriving', 'arrived') then
                                                                                                                                                                                                                               raise exception 'INVALID_TRANSITION'
                                                                                                                                                                                                                                       using detail = format('current=%s requested=%s', v_trip.status, p_status);
                                                                                                                                                                                                                                           end if;
                                                                                                                                                                                                                                               update public.trips
                                                                                                                                                                                                                                                      set status = 'arrived',
                                                                                                                                                                                                                                                                 arrived_at = coalesce(arrived_at, v_now),
                                                                                                                                                                                                                                                                            accepted_at = coalesce(accepted_at, v_now),
                                                                                                                                                                                                                                                                                       updated_at = v_now
                                                                                                                                                                                                                                                                                            where id = p_trip_id
                                                                                                                                                                                                                                                                                                returning * into v_trip;

                                                                                                                                                                                                                                                                                                  -- arrived -> started  (PIN required only if rider enabled require_ride_pin)
                                                                                                                                                                                                                                                                                                    elsif p_status = 'started' then
                                                                                                                                                                                                                                                                                                        if v_trip.status = 'started' then
                                                                                                                                                                                                                                                                                                              return v_trip;
                                                                                                                                                                                                                                                                                                                  end if;
                                                                                                                                                                                                                                                                                                                      if v_trip.status <> 'arrived' then
                                                                                                                                                                                                                                                                                                                            raise exception 'INVALID_TRANSITION'
                                                                                                                                                                                                                                                                                                                                    using detail = format('current=%s requested=%s', v_trip.status, p_status);
                                                                                                                                                                                                                                                                                                                                        end if;
                                                                                                                                                                                                                                                                                                                                            if coalesce((
                                                                                                                                                                                                                                                                                                                                                      select (r.safety_snapshot->>'require_ride_pin')::boolean
                                                                                                                                                                                                                                                                                                                                                                  from public.requests r
                                                                                                                                                                                                                                                                                                                                                                             where r.id = v_trip.request_id
                                                                                                                                                                                                                                                                                                                                                                                     ), true) then
                                                                                                                                                                                                                                                                                                                                                                                           if not exists (
                                                                                                                                                                                                                                                                                                                                                                                                   select 1 from public.requests r
                                                                                                                                                                                                                                                                                                                                                                                                            where r.id = v_trip.request_id
                                                                                                                                                                                                                                                                                                                                                                                                                       and r.ride_pin_verified_at is not null
                                                                                                                                                                                                                                                                                                                                                                                                                                  and r.ride_pin_verified_at > v_now - interval '10 minutes'
                                                                                                                                                                                                                                                                                                                                                                                                                                        ) then
                                                                                                                                                                                                                                                                                                                                                                                                                                                raise exception 'PIN_NOT_VERIFIED';
                                                                                                                                                                                                                                                                                                                                                                                                                                                      end if;
                                                                                                                                                                                                                                                                                                                                                                                                                                                          end if;

                                                                                                                                                                                                                                                                                                                                                                                                                                                              update public.trips
                                                                                                                                                                                                                                                                                                                                                                                                                                                                     set status = 'started',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                started_at = coalesce(started_at, v_now),
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           updated_at = v_now
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                where id = p_trip_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    returning * into v_trip;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        update public.requests
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               set status = 'in_progress',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          ride_pin_verified_at = null
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               where id = v_trip.request_id;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 -- started -> delivered  (0073: a photo AND the rider's code, both verified)
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   elsif p_status = 'delivered' then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       if v_trip.status = 'delivered' or v_trip.completed_at is not null then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             return v_trip;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 end if;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     if v_trip.status <> 'started' then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           raise exception 'INVALID_TRANSITION'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   using detail = format('current=%s requested=%s', v_trip.status, p_status);
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       end if;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           if v_trip.started_at is null or v_now - v_trip.started_at < v_min_ride then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 raise exception 'TOO_EARLY_TO_COMPLETE';
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     end if;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         if v_trip.proof_photo_url is null or btrim(v_trip.proof_photo_url) = '' then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               raise exception 'PROOF_REQUIRED'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       using hint = 'attach the delivery photo with attach_trip_proof first';
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           end if;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               -- 0075: the code is optional per rider. The snapshot frozen at booking
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   -- wins; a request that never wrote one (market orders, older rows) falls
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       -- back to the rider's live switch, then to required.
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           v_require_code := coalesce(
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 (
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         select (r.safety_snapshot ->> 'require_delivery_code')::boolean
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   from public.requests r
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            where r.id = v_trip.request_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  ),
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        (
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                select s.require_delivery_code
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          from public.user_safety_settings s
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    join public.requests r on r.rider_id = s.user_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             where r.id = v_trip.request_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   ),
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         true
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             );
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 if v_require_code and not exists (
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       select 1 from public.delivery_codes c
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              where c.request_id = v_trip.request_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       and c.verified_at is not null
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                and c.verified_at > v_now - interval '10 minutes'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    ) then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          raise exception 'DELIVERY_CODE_NOT_VERIFIED'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  using hint = 'the rider''s code must pass verify_delivery_code first';
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      end if;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          update public.trips
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 set status = 'delivered',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            completed_at = coalesce(completed_at, v_now),
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       updated_at = v_now
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            where id = p_trip_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                returning * into v_trip;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    update public.requests
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           set status = 'completed'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                where id = v_trip.request_id;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    -- Single use: a second delivery on the same request needs a fresh code.
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        update public.delivery_codes
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               set verified_at = null
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    where request_id = v_trip.request_id;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      -- any live stage -> cancelled
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        elsif p_status = 'cancelled' then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            if v_trip.status in ('completed', 'cancelled') then
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  raise exception 'TRIP_ALREADY_FINISHED';
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      end if;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          update public.trips
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 set status = 'cancelled',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            cancel_reason = coalesce(cancel_reason, 'cancelled'),
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       updated_at = v_now
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            where id = p_trip_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                returning * into v_trip;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    update public.requests
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           set status = 'cancelled'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                where id = v_trip.request_id;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  else
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      raise exception 'INVALID_STATUS'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            using detail = format('requested=%s', p_status);
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              end if;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                return v_trip;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                end;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                $function$;

CREATE OR REPLACE FUNCTION public.cancel_request(p_request_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_request public.requests;
  v_recent int;
begin
  select * into v_request from public.requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.rider_id is distinct from auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;
  if v_request.status in ('completed', 'cancelled') then return; end if;

  update public.requests set status = 'cancelled' where id = p_request_id;
  update public.offers set status = 'rejected' where request_id = p_request_id and status = 'pending';
  update public.trips
     set cancel_reason = p_reason,
         status = 'cancelled',
         updated_at = now()
   where request_id = p_request_id
     and completed_at is null;

  if v_request.rider_id is not null then
    select count(*) into v_recent from public.requests
     where rider_id = auth.uid() and status = 'cancelled'
       and created_at > now() - interval '7 days';
    if v_recent >= 3 then
      update public.users set rating = greatest(1, rating - 0.2) where id = auth.uid();
    end if;
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.captain_accept_request(p_request_id uuid, p_price numeric DEFAULT NULL::numeric)
 RETURNS trips
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
                                                                                                                                                                                                                                              declare
                                                                                                                                                                                                                                                v_request requests;
                                                                                                                                                                                                                                                  v_trip trips;
                                                                                                                                                                                                                                                    v_price numeric;
                                                                                                                                                                                                                                                      v_verified boolean;
                                                                                                                                                                                                                                                        v_captain_is_female boolean;
                                                                                                                                                                                                                                                          v_female_only boolean;
                                                                                                                                                                                                                                                            v_balance numeric(12,2);
                                                                                                                                                                                                                                                              v_floor numeric(12,2);
                                                                                                                                                                                                                                                              begin
                                                                                                                                                                                                                                                                select docs_verified, is_female_verified
                                                                                                                                                                                                                                                                    into v_verified, v_captain_is_female
                                                                                                                                                                                                                                                                        from captain_profiles where user_id = auth.uid();
                                                                                                                                                                                                                                                                          if not coalesce(v_verified, false) then raise exception 'DOCS_NOT_APPROVED'; end if;

                                                                                                                                                                                                                                                                            insert into public.wallets (user_id, balance)
                                                                                                                                                                                                                                                                              values (auth.uid(), 0)
                                                                                                                                                                                                                                                                                on conflict (user_id) do nothing;

                                                                                                                                                                                                                                                                                  select balance into v_balance
                                                                                                                                                                                                                                                                                      from public.wallets where user_id = auth.uid();

                                                                                                                                                                                                                                                                                        select coalesce((value #>> '{}')::numeric, -200) into v_floor
                                                                                                                                                                                                                                                                                            from public.app_settings where key = 'captain_min_wallet_balance';
                                                                                                                                                                                                                                                                                              v_floor := coalesce(v_floor, -200);

                                                                                                                                                                                                                                                                                                if v_balance <= v_floor then
                                                                                                                                                                                                                                                                                                    raise exception 'WALLET_BELOW_LIMIT'
                                                                                                                                                                                                                                                                                                          using detail = format('balance=%s floor=%s topup_required=%s',
                                                                                                                                                                                                                                                                                                                                      v_balance, v_floor, round(greatest(0, -v_balance), 2)),
                                                                                                                                                                                                                                                                                                                                                  hint = 'Top up your wallet to receive new orders.';
                                                                                                                                                                                                                                                                                                                                                    end if;

                                                                                                                                                                                                                                                                                                                                                      select * into v_request from requests where id = p_request_id for update;
                                                                                                                                                                                                                                                                                                                                                        if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
                                                                                                                                                                                                                                                                                                                                                          if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

                                                                                                                                                                                                                                                                                                                                                            -- Honour a future scheduled_at: do not let a captain accept early.
                                                                                                                                                                                                                                                                                                                                                              if v_request.scheduled_at is not null and v_request.scheduled_at > now() then
                                                                                                                                                                                                                                                                                                                                                                  raise exception 'REQUEST_NOT_DUE'
                                                                                                                                                                                                                                                                                                                                                                        using detail = format('scheduled_at=%s', v_request.scheduled_at),
                                                                                                                                                                                                                                                                                                                                                                                    hint = 'هذه الرحلة مجدولة لوقت لاحق.';
                                                                                                                                                                                                                                                                                                                                                                                      end if;

                                                                                                                                                                                                                                                                                                                                                                                        -- 0076: the window and her per-ride choice, read from the locked row so the
                                                                                                                                                                                                                                                                                                                                                                                          -- answer cannot change between this check and the update below.
                                                                                                                                                                                                                                                                                                                                                                                            v_female_only := (not coalesce(v_request.female_only_relaxed, false))
                                                                                                                                                                                                                                                                                                                                                                                                               and public.female_only_window_active(v_request.rider_id);

                                                                                                                                                                                                                                                                                                                                                                                                                 if v_female_only and not coalesce(v_captain_is_female, false) then
                                                                                                                                                                                                                                                                                                                                                                                                                     raise exception 'female_driver_required'
                                                                                                                                                                                                                                                                                                                                                                                                                           using hint = 'الراكبة تفضل سائقة. هذه الرحلة غير متاحة لك.',
                                                                                                                                                                                                                                                                                                                                                                                                                                       detail = 'FEMALE_DRIVER_ONLY';
                                                                                                                                                                                                                                                                                                                                                                                                                                         end if;

                                                                                                                                                                                                                                                                                                                                                                                                                                           v_price := coalesce(p_price, nullif(v_request.rider_price, 0), v_request.suggested_price);

                                                                                                                                                                                                                                                                                                                                                                                                                                             update requests set status = 'accepted' where id = p_request_id;
                                                                                                                                                                                                                                                                                                                                                                                                                                               update offers set status = 'rejected' where request_id = p_request_id and status = 'pending';

                                                                                                                                                                                                                                                                                                                                                                                                                                                 insert into offers (request_id, captain_id, price, status)
                                                                                                                                                                                                                                                                                                                                                                                                                                                   values (p_request_id, auth.uid(), v_price, 'accepted')
                                                                                                                                                                                                                                                                                                                                                                                                                                                     on conflict (request_id, captain_id) do update set price = excluded.price, status = 'accepted';

                                                                                                                                                                                                                                                                                                                                                                                                                                                       insert into trips (request_id, captain_id, final_price, commission_rate, distance_km, duration_min)
                                                                                                                                                                                                                                                                                                                                                                                                                                                         values (p_request_id, auth.uid(), v_price, commission_rate_for(auth.uid()),
                                                                                                                                                                                                                                                                                                                                                                                                                                                                   v_request.distance_km, v_request.duration_min)
                                                                                                                                                                                                                                                                                                                                                                                                                                                                     returning * into v_trip;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                       insert into notifications (user_id, title, body, payload)
                                                                                                                                                                                                                                                                                                                                                                                                                                                                         values (v_request.rider_id, 'تم قبول طلبك', 'كابتن في الطريق إليك',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   jsonb_build_object('trip_id', v_trip.id, 'type', 'trip_accepted'));
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     return v_trip;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     end $function$;

-- `create_guest_request` returns a different shape in production (a TABLE of
-- named columns) than the record's version (setof requests), and PostgreSQL
-- refuses `create or replace` across a return-type change. It has to be dropped
-- first, and its execute grants restored afterwards: the drop takes the ACL with
-- it, and the signed-out booking screen calls this function.
drop function if exists public.create_guest_request(jsonb);

CREATE OR REPLACE FUNCTION public.create_guest_request(p_payload jsonb)
 RETURNS TABLE(id uuid, status request_status, tier text, pickup_lat double precision, pickup_lng double precision, pickup_address text, drop_lat double precision, drop_lng double precision, drop_address text, stops_json jsonb, distance_km numeric, duration_min numeric, suggested_price numeric, rider_price numeric, payment_method text, ride_pin text, scheduled_at timestamp with time zone, created_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_id uuid;
  v_phone text := nullif(regexp_replace(coalesce(p_payload->>'guest_phone',''), '\D', '', 'g'), '');
  v_name  text := nullif(btrim(coalesce(p_payload->>'guest_name','')), '');
begin
  if v_name is null or length(v_name) < 3 then raise exception 'GUEST_NAME_REQUIRED'; end if;
  if v_phone is null or v_phone !~ '^01[0-9]{9}$' then raise exception 'GUEST_PHONE_INVALID'; end if;

  insert into public.requests (
    rider_id, service_type_id, variant, pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address, stops_json, trip_mode, notes,
    distance_km, duration_min, suggested_price, rider_price, scheduled_at,
    status, payment_method, tier, safety_snapshot, ride_pin, idempotency_key,
    guest_name, guest_phone
  ) values (
    null,
    (p_payload->>'service_type_id')::uuid,
    p_payload->>'variant',
    (p_payload->>'pickup_lat')::double precision,
    (p_payload->>'pickup_lng')::double precision,
    p_payload->>'pickup_address',
    (p_payload->>'drop_lat')::double precision,
    (p_payload->>'drop_lng')::double precision,
    p_payload->>'drop_address',
    coalesce(p_payload->'stops_json', '[]'::jsonb),
    coalesce(nullif(p_payload->>'trip_mode','')::trip_mode, 'one_way'::trip_mode),
    p_payload->>'notes',
    -- Both are NOT NULL on `requests` and the client does not send duration
    -- at all (it only ever reads it back), so an explicit NULL here aborted
    -- every guest booking with 23502 before the row was written.
    coalesce((p_payload->>'distance_km')::numeric, 0),
    coalesce((p_payload->>'duration_min')::numeric, 0),
    (p_payload->>'suggested_price')::numeric,
    (p_payload->>'rider_price')::numeric,
    (p_payload->>'scheduled_at')::timestamptz,
    coalesce(nullif(p_payload->>'status','')::request_status, 'searching'::request_status),
    coalesce(p_payload->>'payment_method', 'cash'),
    coalesce(p_payload->>'tier', 'intra'),
    coalesce(p_payload->'safety_snapshot', '{}'::jsonb),
    p_payload->>'ride_pin',
    p_payload->>'idempotency_key',
    v_name, v_phone
  ) returning requests.id into v_id;

  return query
    select r.id, r.status, r.tier, r.pickup_lat, r.pickup_lng, r.pickup_address,
           r.drop_lat, r.drop_lng, r.drop_address, r.stops_json, r.distance_km,
           r.duration_min, r.suggested_price, r.rider_price, r.payment_method,
           r.ride_pin, r.scheduled_at, r.created_at
      from public.requests r
     where r.id = v_id;
end $function$;

-- A freshly created function is executable by PUBLIC by default, and
-- production's ACL has no PUBLIC grant on this one. Restoring the grants above
-- without this revoke would hand every role on the platform the right to create
-- guest requests, which is wider than production has ever been.
revoke execute on function public.create_guest_request(jsonb) from public;
grant execute on function public.create_guest_request(jsonb) to anon, authenticated, service_role;

-- `get_public_settings` returns `setof app_settings` in the record and a
-- two-column TABLE in production, so `create or replace` cannot cross it.
drop function if exists public.get_public_settings();

CREATE OR REPLACE FUNCTION public.get_public_settings()
 RETURNS TABLE(key text, value jsonb)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select key, value from public.app_settings where is_public = true;
$function$;

-- Restored after the drop. Production grants PUBLIC here, unlike
-- create_guest_request, so the ACL is reproduced exactly.
grant execute on function public.get_public_settings() to public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.rate_trip(p_trip_id uuid, p_stars integer, p_comment text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_trip trips;
  v_request requests;
  v_to uuid;
begin
  if p_stars < 1 or p_stars > 5 then raise exception 'INVALID_STARS'; end if;
  select * into v_trip from trips where id = p_trip_id;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  if v_trip.completed_at is null then raise exception 'TRIP_NOT_DELIVERED'; end if;
  select * into v_request from requests where id = v_trip.request_id;

  if auth.uid() = v_request.rider_id then
    v_to := v_trip.captain_id;
    update trips set rider_rating = p_stars where id = p_trip_id;
  elsif auth.uid() = v_trip.captain_id then
    v_to := v_request.rider_id;
    update trips set captain_rating = p_stars where id = p_trip_id;
  else
    raise exception 'NOT_ALLOWED';
  end if;

  insert into ratings (trip_id, from_user, to_user, stars, comment)
  values (p_trip_id, auth.uid(), v_to, p_stars, p_comment)
  on conflict (trip_id, from_user) do nothing;

  update users set
    rating = round((
      select avg(stars)::numeric from ratings where to_user = v_to
    ), 2),
    ratings_count = (select count(*) from ratings where to_user = v_to)
  where id = v_to;
end $function$;

CREATE OR REPLACE FUNCTION public.rider_confirm_delivery(p_trip_id uuid)
 RETURNS trips
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_trip public.trips;
  v_rider uuid;
begin
  select * into v_trip from public.trips where id = p_trip_id for update;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  select rider_id into v_rider from public.requests where id = v_trip.request_id;
  if not (v_rider = auth.uid() or (v_rider is null and v_trip.captain_id = auth.uid()) or public.is_admin()) then raise exception 'NOT_REQUEST_OWNER'; end if;

  update public.trips
     set completed_at = coalesce(completed_at, now()),
         status = 'completed',
         updated_at = now()
   where id = p_trip_id
  returning * into v_trip;
  update public.requests set status = 'completed' where id = v_trip.request_id;
  return v_trip;
end;
$function$;

CREATE OR REPLACE FUNCTION public.company_commission_rate()
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.setting_number('commission_rides', 10::numeric);
$function$;

create or replace function public.captain_collect_cod(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_shipment public.shipments%rowtype;
  v_fee_percent numeric(5,2);
  v_fee numeric(10,2);
  v_balance numeric(12,2);
  v_cod numeric(10,2);
  v_updated integer;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_cod_or_not_yours');
  end if;

  -- Idempotent retry: an already-collected COD shipment is a success.
  if v_shipment.status = 'delivered' and v_shipment.payment_status = 'cod_collected' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'cod_collected',
      'cod_amount', v_shipment.cod_amount,
      'platform_fee', v_shipment.platform_fee,
      'idempotent', true
    );
  end if;

  if v_shipment.payment_status <> 'cod_to_carrier' then
    return jsonb_build_object('error', 'not_cod_or_not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  -- Pickup must happen before delivery.
  if v_shipment.status not in ('picked_up', 'in_transit', 'out_for_delivery') then
    return jsonb_build_object('error', 'not_picked_up');
  end if;

  select coalesce((value #>> '{}')::numeric, 15) into v_fee_percent
  from public.app_settings where key = 'shipment_platform_fee_percent';
  v_fee_percent := coalesce(v_fee_percent, 15);

  v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
  v_fee := round(v_cod * v_fee_percent / 100, 2);

  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  update public.wallets
  set balance = balance - v_fee, updated_at = now()
  where user_id = v_captain_id
  returning balance into v_balance;

  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_captain_id,
    'commission',
    -v_fee,
    'completed',
    v_shipment.id::text,
    'عمولة منصة على شحنة COD #' || left(v_shipment.id::text, 8)
  );

  -- The guard production added: the row is only closed while it is still
  -- waiting for the cash. The check above decides what the CALLER is told; this
  -- decides what the WRITE does, so two calls racing cannot both close it.
  update public.shipments set
    status = 'delivered',
    payment_status = 'cod_collected',
    platform_fee = v_fee,
    cod_amount = v_cod,
    cod_collected_at = now()
  where id = v_shipment.id
    and payment_status = 'cod_to_carrier';

  get diagnostics v_updated = row_count;
  if v_updated = 0 then
    -- Somebody else closed it between the lock and the write: report it as the
    -- success it is rather than debiting a second commission.
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'cod_collected',
      'idempotent', true
    );
  end if;

  if not exists (
    select 1 from public.shipment_checkpoints
    where shipment_id = v_shipment.id and status = 'delivered'
  ) then
    insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
    values (v_shipment.id, 'تم التسليم', 'delivered', now());
  end if;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'cod_collected',
    'cod_amount', v_cod,
    'platform_fee', v_fee,
    'wallet_balance', v_balance
  );
end $$;

-- ── Not in this file: place_grocery_order ──────────────────────────────────
-- The record's version reads the delivery fee from grocery_delivery_fee() and
-- the service fee from service_fee_for('grocery', 0); production hardcodes 15
-- and 3. Neither function exists in production, so they would have to be created
-- first, and what they would return is not what production charges:
--   grocery_delivery_fee()  returns 15, but only because it takes the FIRST
--     active zone from market_zones, and the six zones carry 15, 15, 18, 18, 20,
--     20. A customer in فيصل would pay 15 where the zone says 20.
--   service_fee_for('grocery', 0)  returns 0: app_settings has no 'service_fees'
--     row at all, so it falls through to its fallback.
-- Switching would change what customers pay — the grocery service fee would go
-- from 3 to 0. That is the owner's decision, not a migration's.
