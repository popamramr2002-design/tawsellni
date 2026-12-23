-- ═══════════════════════════════════════════════════════════════════════════
-- 20270141_record_drifted_functions.sql — two functions production has and the
-- record does not
-- ═══════════════════════════════════════════════════════════════════════════
-- The migration replay found these: `notify_user(uuid, text, text, text, jsonb)`
-- and `attach_trip_proof(uuid, text)` are live and in use, and no migration in
-- this repository creates either of them. 20270112 and 20270117 only revoke
-- execute on them, which is how the gap stayed invisible: the files that mention
-- them assume they exist.
--
-- They were created directly in production and the creator was never committed.
-- This file records them exactly as production has them, read from the live
-- database on 2026-12-23. Nothing about their behaviour is invented, and no
-- existing migration is edited: a file that was applied differently in
-- production than in the repository is a fact about production, and rewriting
-- it would hide the one thing the replay exists to find.
-- ═══════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.notify_user(p_user uuid, p_kind text, p_title text, p_body text, p_payload jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
                          declare
                            v_enabled boolean;
                            begin
                              if p_user is null then
                                  return;
                                    end if;

                                      -- Absent row, absent key, or an explicit true all mean "deliver"; only an
                                        -- explicit false silences this kind.
                                          select (kinds ->> p_kind)::boolean
                                              into v_enabled
                                                  from public.user_notification_prefs
                                                     where user_id = p_user;

                                                       if v_enabled is false then
                                                           return;
                                                             end if;

                                                               insert into public.notifications (user_id, title, body, payload, kind)
                                                                 values (
                                                                     p_user,
                                                                         p_title,
                                                                             p_body,
                                                                                 coalesce(p_payload, '{}'::jsonb) || jsonb_build_object('kind', p_kind),
                                                                                     p_kind
                                                                                       );
                                                                                       end;
                                                                                       $function$;

CREATE OR REPLACE FUNCTION public.attach_trip_proof(p_trip_id uuid, p_proof_path text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
                                                                                                                                           declare
                                                                                                                                             v_uid uuid := auth.uid();
                                                                                                                                               v_trip public.trips;
                                                                                                                                               begin
                                                                                                                                                 if v_uid is null then
                                                                                                                                                     return jsonb_build_object('ok', false, 'code', 'unauthorized');
                                                                                                                                                       end if;

                                                                                                                                                         select * into v_trip from public.trips where id = p_trip_id for update;
                                                                                                                                                           if v_trip.id is null then
                                                                                                                                                               return jsonb_build_object('ok', false, 'code', 'trip_not_found');
                                                                                                                                                                 end if;
                                                                                                                                                                   if not (v_trip.captain_id = v_uid or public.is_admin()) then
                                                                                                                                                                       return jsonb_build_object('ok', false, 'code', 'forbidden');
                                                                                                                                                                         end if;
                                                                                                                                                                           if v_trip.status not in ('started', 'delivered') then
                                                                                                                                                                               return jsonb_build_object('ok', false, 'code', 'trip_not_started');
                                                                                                                                                                                 end if;
                                                                                                                                                                                   if p_proof_path is null or btrim(p_proof_path) = '' then
                                                                                                                                                                                       return jsonb_build_object('ok', false, 'code', 'proof_required');
                                                                                                                                                                                         end if;
                                                                                                                                                                                           -- The object must live under the caller's own folder, so one captain cannot
                                                                                                                                                                                             -- attach another captain's photo.
                                                                                                                                                                                               if position(v_uid::text || '/' in p_proof_path) <> 1 then
                                                                                                                                                                                                   return jsonb_build_object('ok', false, 'code', 'proof_path_invalid');
                                                                                                                                                                                                     end if;

                                                                                                                                                                                                       update public.trips
                                                                                                                                                                                                            set proof_photo_url = p_proof_path,
                                                                                                                                                                                                                     proof_uploaded_at = coalesce(proof_uploaded_at, now()),
                                                                                                                                                                                                                              updated_at = now()
                                                                                                                                                                                                                                 where id = p_trip_id
                                                                                                                                                                                                                                   returning * into v_trip;

                                                                                                                                                                                                                                     return jsonb_build_object('ok', true, 'code', 'ok',
                                                                                                                                                                                                                                                                 'proof_photo_url', v_trip.proof_photo_url);
                                                                                                                                                                                                                                                                 end;
                                                                                                                                                                                                                                                                 $function$;
