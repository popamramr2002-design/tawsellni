-- ═══════════════════════════════════════════════════════════════════════════
-- 20270295_notifications_only_to_the_parties.sql — an event tells the people in it
-- ═══════════════════════════════════════════════════════════════════════════
-- His words, 25 Dec 19:11: «في شاشة الإشعارات لا أريد إشعارات لا تخص المستخدم —
-- مثلاً مستخدم ألغى طلب قبل قبول المستخدم الحالي، إذن من الطبيعي ألا يُرسل
-- إشعار إلى المستخدم الحالي بأن مستخدماً آخر ألغى طلباً.»
--
-- The rule he set from it: a notification is born from an event and reaches the
-- parties of that event — the customer who owns the order, the kitchen cooking
-- it, the captain who took it. Nothing broadcast, nobody who was not in it.
--
-- An audit of every producer found one that broke the rule, and only one.
-- `trg_requests_notify_cancel` (the body production actually runs, recorded in
-- 20270247) fired when a request reached `cancelled` and wrote
-- «الراكب لغى الطلب قبل ما تقبله» to **every captain holding a pending offer**.
-- A pending offer is a card on a board, not a commitment: that captain had not
-- taken the request, could not have taken it, and learned that a customer he
-- had never dealt with had cancelled something he had never accepted.
--
-- Two consequences that were not visible from the message alone:
--
--   * Until 20270302 the sweep (`expire_stale_requests`) cancelled requests
--     too, so the same row told captains that *the rider* had cancelled when
--     the rider had done nothing and the platform had timed the request out. A
--     wrong statement, not only a wrong recipient. 20270302 stopped the sweep
--     from cancelling anything, so that sentence is no longer produced — but it
--     was produced for as long as both files were live, and the null-actor guard
--     below is what keeps it from coming back.
--   * It fired for every captain on every request that died, every sweep, for
--     ever. The phone buzzed for strangers.
--
-- The replacement keeps one recipient and one case: **the rider, and only when
-- the platform cancelled and no trip exists to tell them.** A rider who
-- cancelled their own request does not need to be told; the sweep already
-- writes «مفيش حد قبل طلبك»; and a captain who *did* take the request is told
-- by `trg_trips_notify_stage`, which fires on the trip this cancellation closes
-- and speaks about the ride he was actually driving.
--
-- The rows already sent to those captains are removed at the end of this file.
-- He asked for that explicitly: «الإشعارات اللي اتسبق إرسالها غلط تتشال من شاشة
-- الناس، مش نسيبها.» The delete is bounded to the rows this defect produced —
-- a `request_cancelled` row whose recipient has no accepted offer and no trip
-- on that request — so a captain who was in the cancellation keeps his.
--
-- Verification: parsed with libpg_query and terminated; behaviour.sql assertion
-- 14 replays the three cases on a rebuilt database.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.trg_requests_notify_cancel()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_actor uuid := auth.uid();
  v_ref   text;
begin
  if new.status <> 'cancelled'::public.request_status
     or old.status is not distinct from 'cancelled'::public.request_status then
    return new;
  end if;

  -- Who was in this cancellation?
  --
  -- The rider, when the platform cancelled: an admin in the panel, or a
  -- function acting for the platform. The rider is the one person left waiting
  -- on a request that has just died, and nobody else tells them.
  --
  -- Nobody, when the rider cancelled it themselves — they know — and nobody,
  -- when a function with no caller cancelled it: the expiry sweep did exactly
  -- that until 20270302, and it wrote its own row to the same person, so a
  -- second row for one death was the noise this file exists to remove.
  --
  -- The captain is never told here. A captain holding a pending offer was not
  -- in this request; one who took it is told by `trg_trips_notify_stage` on the
  -- trip this cancellation closes.
  if new.rider_id is null or v_actor is null or v_actor = new.rider_id then
    return new;
  end if;

  -- A live trip means the trip trigger is about to tell both sides, in words
  -- about the ride. A second row for one cancellation is the same defect,
  -- smaller. A trip that is already cancelled tells nobody, so that case falls
  -- through to the rider row below rather than going silent.
  if exists (
    select 1 from public.trips t
     where t.request_id = new.id
       and t.status <> 'cancelled'::public.trip_status
  ) then
    return new;
  end if;

  v_ref := left(new.id::text, 6);

  perform public.notify_user(
    new.rider_id,
    'request_cancelled',
    'طلبك اتلغى',
    'طلب #' || v_ref || ' اتلغى من ناحية ' ||
      case
        when exists (select 1 from public.users u where u.id = v_actor and u.role = 'admin')
          then 'الإدارة'
        else 'التطبيق'
      end ||
      coalesce(' — ' || nullif(btrim(new.cancel_reason), ''), '') || '.',
    jsonb_build_object('request_id', new.id, 'kind', 'request_cancelled')
  );

  return new;
end;
$function$;

comment on function public.trg_requests_notify_cancel() is
  'A cancelled request tells the rider, and only when the platform cancelled and no trip will tell them (20270295). '
  'It never tells a captain holding a pending offer: he was not in the request, and a captain who took it is told by trg_trips_notify_stage.';

-- ── the rows already sent to captains who were not in it ───────────────────
-- Bounded on purpose: a `request_cancelled` row whose recipient holds no
-- accepted offer and no trip on that request is a row this defect wrote and
-- nothing else writes. A captain who took the request keeps his row, and a row
-- whose request is gone is left alone rather than guessed at.
do $cleanup$
declare
  v_rows   integer;
  v_people integer;
begin
  -- One predicate, one statement, and the numbers come back from the rows that
  -- actually went: the delete returns them, and the count is of the deletions
  -- rather than of a projection that could disagree with them.
  with victims as (
    select n.id
      from public.notifications n
     where coalesce(n.kind, n.payload ->> 'kind') = 'request_cancelled'
       and (n.payload ->> 'request_id') ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
       and exists (
             select 1 from public.requests r
              where r.id = (n.payload ->> 'request_id')::uuid
                and r.rider_id is distinct from n.user_id
           )
       and not exists (
             select 1 from public.offers o
              where o.request_id = (n.payload ->> 'request_id')::uuid
                and o.captain_id = n.user_id
                and o.status = 'accepted'::public.offer_status
           )
       and not exists (
             select 1 from public.trips t
              where t.request_id = (n.payload ->> 'request_id')::uuid
                and t.captain_id = n.user_id
           )
  ), gone as (
    delete from public.notifications n
     using victims v
     where n.id = v.id
    returning n.user_id
  )
  select count(*), count(distinct user_id) into v_rows, v_people from gone;

  raise notice 'notifications removed: % row(s) across % person(s), every one of them a cancellation its recipient was not in', v_rows, v_people;
end
$cleanup$;
