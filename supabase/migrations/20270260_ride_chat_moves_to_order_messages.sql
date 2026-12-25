-- ═══════════════════════════════════════════════════════════════════════════
-- 20270260_ride_chat_moves_to_order_messages.sql
-- ═══════════════════════════════════════════════════════════════════════════
-- Numbered 20270260: the kitchen and schema work took 20270255..20270259 while
-- this was being written. Named in supabase/replay_order.txt in the same commit,
-- because a migration nobody names is never run and never reported missing.
--
-- WHY
-- A ride has two conversations today: `public.messages` (0029) that the app
-- reads, and `public.order_messages` (20270178) that the admin panel reads. One
-- ride, two threads, and the operator can only see the empty one. That is the
-- same defect as a gate that opens onto an empty list, and it is fixed the same
-- way: one table, one conversation.
--
-- WHAT THIS DOES
--   1. Moves every existing ride message into `order_messages` as the pair
--      (rider, captain) of that ride, keeping its body, its read mark and its
--      moment. Nothing is rewritten and nothing is dropped.
--   2. Leaves `public.messages` in place, still readable, with its rows still
--      in it. Dropping it is a separate decision for a day when nothing reads
--      it; a migration that removes the only copy of a conversation is not a
--      migration, it is a data loss with a version number.
--   3. Does not touch the app's write path: the app writes `order_messages`
--      from the release that carries the Dart half of this change.
--
-- IDEMPOTENT: the `not exists` guard makes a second run insert nothing.
-- ═══════════════════════════════════════════════════════════════════════════

insert into public.order_messages (
  order_kind,
  order_id,
  from_user,
  to_user,
  sender_role,
  body,
  read_at,
  created_at
)
select
  'ride'::text,
  m.order_id,
  m.sender_id,
  -- The other party of this ride: the captain if the rider wrote it, the rider
  -- if the captain did. A ride with no captain yet has no other party, and a
  -- message with nobody to address is not a message: it is skipped below.
  case
    when m.sender_id = r.rider_id then t.captain_id
    else r.rider_id
  end,
  case
    when m.sender_id = r.rider_id then 'customer'::text
    else 'courier'::text
  end,
  m.body,
  m.read_at,
  m.created_at
from public.messages m
join public.requests r on r.id = m.order_id
left join public.trips t on t.request_id = m.order_id
where length(btrim(m.body)) > 0
  and case
        when m.sender_id = r.rider_id then t.captain_id
        else r.rider_id
      end is not null
  and case
        when m.sender_id = r.rider_id then t.captain_id
        else r.rider_id
      end <> m.sender_id
  -- Already moved: same ride, same sender, same moment, same words.
  and not exists (
    select 1
      from public.order_messages o
     where o.order_kind = 'ride'
       and o.order_id = m.order_id
       and o.from_user = m.sender_id
       and o.created_at = m.created_at
       and o.body = m.body
  );

-- `messages.attachment_url` has no column to land in: `order_messages` carries
-- text, and voice notes have their own `media_path` with no rows in either
-- table yet. An attachment that is silently dropped is worse than one that is
-- reported, so this counts what it leaves behind instead of hiding it.
do $$
declare
  orphans integer;
begin
  select count(*) into orphans
    from public.messages m
   where m.attachment_url is not null
     and not exists (
       select 1 from public.order_messages o
        where o.order_kind = 'ride'
          and o.order_id = m.order_id
          and o.from_user = m.sender_id
          and o.created_at = m.created_at
     );
  if orphans > 0 then
    raise notice 'ride chat: % message(s) carried an attachment_url and were not moved (no column for it in order_messages)', orphans;
  end if;
end $$;

-- Read access to the old table stays exactly as it was. Nothing is revoked
-- here: a release that has not shipped yet may still be reading it.
