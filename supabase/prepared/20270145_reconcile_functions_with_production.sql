-- ═══════════════════════════════════════════════════════════════════════════
-- 20270145_reconcile_functions_with_production.sql — the record follows production
-- ═══════════════════════════════════════════════════════════════════════════
-- PREPARED, NOT APPLIED. See supabase/prepared/README.md.
--
-- The migration replay showed eight functions whose body in production is not
-- the body in the files. In every one of them production is ahead: it carries a
-- guard, a validation or a status check that the file does not. The rule the
-- owner set after that finding is: where the record and the database disagree,
-- the database is what runs, and the record is brought up to it. Never the
-- reverse.
--
-- So this file is production's behaviour, written down. Nothing here is a new
-- decision and nothing here changes what production does — every statement is
-- the definition that is already live, so applying it to production is a no-op
-- and applying it to a fresh database makes the rebuild behave like the
-- database that serves customers.
--
-- The one with a consequence worth naming: `captain_accept_request` checks the
-- woman-only window inside the function. The file's version read a settings
-- column instead, so a database rebuilt from the files could have offered a
-- woman-only request to a man.
-- ═══════════════════════════════════════════════════════════════════════════

-- advance_trip(p_trip_id uuid, p_status trip_status): production's definition, recorded.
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

-- cancel_request(p_request_id uuid, p_reason text): production's definition, recorded.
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

-- captain_accept_request(p_request_id uuid, p_price numeric): production's definition, recorded.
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

-- captain_collect_cod(p_shipment_id uuid): production's definition, recorded.
CREATE OR REPLACE FUNCTION public.captain_collect_cod(p_shipment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_captain_id uuid := auth.uid();
  v_shipment public.shipments%rowtype;
  v_fee_percent numeric(5,2);
  v_fee numeric(10,2);
  v_balance numeric(12,2);
  v_cod numeric(10,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
    and payment_status = 'cod_to_carrier'
  for update;

  if not found then
    return jsonb_build_object('error', 'not_cod_or_not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  select coalesce((value #>> '{}')::numeric, 15) into v_fee_percent
  from public.app_settings where key = 'shipment_platform_fee_percent';
  v_fee_percent := coalesce(v_fee_percent, 15);

  v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
  v_fee := round(v_cod * v_fee_percent / 100, 2);

  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  -- The captain is holding the recipient's cash, so the platform commission is
  -- debited from the wallet immediately. A negative balance is a debt the next
  -- top-up clears; it never blocks handing the parcel over.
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

  update public.shipments set
    status = 'delivered',
    payment_status = 'cod_collected',
    platform_fee = v_fee,
    cod_amount = v_cod,
    cod_collected_at = now()
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'تم التسليم', 'delivered', now());

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'cod_collected',
    'cod_amount', v_cod,
    'platform_fee', v_fee,
    'wallet_balance', v_balance
  );
end $function$;

-- rider_confirm_delivery(p_trip_id uuid): production's definition, recorded.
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

-- rate_trip(p_trip_id uuid, p_stars integer, p_comment text): production's definition, recorded.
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

-- captain_accept_shipment(p_shipment_id uuid): production's definition, recorded.
CREATE OR REPLACE FUNCTION public.captain_accept_shipment(p_shipment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
  v_balance numeric(12,2);
  v_grace int;
  v_deadline timestamptz;
  v_cod numeric(10,2);
  v_floor numeric(12,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  v_is_captain := public.is_captain_visible(auth.uid());
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  -- The row lock is what makes two captains tapping «قبول» at the same time
  -- resolvable: the second caller gets `shipment_not_available`, never a
  -- double assignment.
  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and status = 'pending'
    and carrier_id is null
  for update skip locked;

  if not found then
    return jsonb_build_object(
      'error', 'shipment_not_available',
      'message', 'الشحنة غير متاحة أو تم إسنادها بالفعل'
    );
  end if;

  -- A captain without a wallet row gets one so the balance lookup is total.
  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
  from public.wallets where user_id = v_captain_id
  for update;

  select coalesce((value #>> '{}')::int, 30) into v_grace
  from public.app_settings where key = 'shipment_payment_grace_minutes';
  v_grace := coalesce(v_grace, 30);

  select coalesce((value #>> '{}')::numeric, -200) into v_floor
  from public.app_settings where key = 'captain_min_wallet_balance';
  v_floor := coalesce(v_floor, -200);

  if v_balance <= v_floor then
    return jsonb_build_object(
      'error', 'wallet_below_limit',
      'balance', v_balance,
      'floor', v_floor,
      'topup_required', round(greatest(0, -v_balance), 2)
    );
  end if;

  -- COD: the recipient pays the captain, so no wallet movement at acceptance.
  if v_shipment.payment_status = 'cod_to_carrier' or v_shipment.payment_channel = 'cod' then
    v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'cod_to_carrier',
      payment_channel = 'cod',
      cod_amount = v_cod,
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'cod_to_carrier',
      'wallet_balance', v_balance,
      'amount_due', 0,
      'cod_amount', v_cod,
      'grace_until', null
    );
  end if;

  -- Prepaid: the sender has already settled the freight with the platform, so
  -- accepting the parcel moves no money. Before this branch the prepaid channel
  -- fell through to the wallet branch below and charged the captain for a parcel
  -- that was already paid (and turned a zero balance into a grace window).
  if v_shipment.payment_channel = 'prepaid' then
    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'paid_to_platform',
      payment_channel = 'prepaid',
      cod_amount = null,
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'paid_to_platform',
      'wallet_balance', v_balance,
      'amount_due', 0,
      'cod_amount', null,
      'grace_until', null
    );
  end if;

  if v_balance >= v_shipment.price then
    update public.wallets
    set balance = balance - v_shipment.price, updated_at = now()
    where user_id = v_captain_id;

    insert into public.transactions (user_id, type, amount, status, ref, note)
    values (
      v_captain_id,
      'adjustment',
      -v_shipment.price,
      'completed',
      v_shipment.id::text,
      'دفع قيمة شحنة #' || left(v_shipment.id::text, 8)
    );

    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'paid_to_platform',
      payment_channel = 'wallet',
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'paid_to_platform',
      'wallet_balance', v_balance - v_shipment.price,
      'amount_due', 0,
      'cod_amount', null,
      'grace_until', null
    );
  end if;

  -- Not enough balance: assign anyway and give the captain a grace window,
  -- measured from now, that a cron returns to the auction when it lapses.
  v_deadline := now() + make_interval(mins => v_grace);

  update public.shipments set
    carrier_id = v_captain_id,
    status = 'assigned',
    assigned_at = now(),
    payment_status = 'pending',
    payment_channel = 'wallet',
    cancel_reason = null,
    payment_deadline = v_deadline
  where id = v_shipment.id;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'pending',
    'wallet_balance', v_balance,
    'amount_due', v_shipment.price - v_balance,
    'cod_amount', null,
    'grace_until', v_deadline
  );
end $function$;

-- captain_deliver_shipment(p_shipment_id uuid, p_proof_photo_url text): production's definition, recorded.
CREATE OR REPLACE FUNCTION public.captain_deliver_shipment(p_shipment_id uuid, p_proof_photo_url text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  v_is_captain := public.is_captain_visible(auth.uid());
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  if v_shipment.payment_status = 'cod_to_carrier' then
    return jsonb_build_object('error', 'use_cod_collect');
  end if;

  if v_shipment.payment_status <> 'paid_to_platform' then
    return jsonb_build_object('error', 'not_paid');
  end if;

  update public.shipments set
    status = 'delivered',
    proof_photo_url = coalesce(p_proof_photo_url, proof_photo_url)
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'تم التسليم', 'delivered', now());

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'delivered'
  );
end $function$;
