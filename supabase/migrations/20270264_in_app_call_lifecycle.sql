-- ═══════════════════════════════════════════════════════════════════════════
-- in-app call lifecycle — SQL for the database agent
-- ═══════════════════════════════════════════════════════════════════════════
-- Number this yourself and name it in supabase/replay_order.txt in the same
-- commit (docs/REPO_TRAPS.md, trap 1).
--
-- WHY THIS AND NOT A PROVIDER
-- 20270180 built the seam: `call_records` (who called whom, when, how long, no
-- audio and no column for audio) and `start_masked_call()`, which records the
-- attempt and answers «الخدمة مش مفعّلة» because no telephony provider is
-- bought. Nothing in the app calls it.
--
-- This file adds the half an in-app call needs, without a provider and without
-- a phone number: a call is a row that rings, is answered or declined, and ends
-- with its length recorded. The signalling that carries the audio (if the audio
-- path is ever switched on) rides the realtime channel; this file is the record
-- and the permission, not the audio.
--
-- THE RULE IT KEEPS
-- The same rule as the chat: the caller must be a party of the order, the
-- callee must be a party of it, they must be different people, and the order
-- must be live. A call record cannot be invented by a client: rows are written
-- by these functions only, which is why `call_records` has no insert policy.
--
-- Idempotent.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. Start: a call that rings ───────────────────────────────────────────
create or replace function public.start_order_call(
  p_order_kind text,
  p_order_id uuid,
  p_callee uuid
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  caller uuid := auth.uid();
  caller_role text;
  callee_role text;
  open_call public.call_records%rowtype;
  record_id uuid;
begin
  if caller is null then
    return jsonb_build_object('ok', false, 'error', 'not_signed_in');
  end if;

  caller_role := public.order_party_role(p_order_kind, p_order_id, caller);
  callee_role := public.order_party_role(p_order_kind, p_order_id, p_callee);

  if caller_role is null or callee_role is null or caller = p_callee then
    return jsonb_build_object('ok', false, 'error', 'not_a_party');
  end if;

  if not public.order_chat_open(p_order_kind, p_order_id) then
    return jsonb_build_object('ok', false, 'error', 'order_closed');
  end if;

  -- One call at a time per order and caller. A second press is the same call,
  -- not a second ring: two rows would let one of them ring for ever.
  select * into open_call
    from public.call_records c
   where c.order_kind = p_order_kind
     and c.order_id = p_order_id
     and c.caller_id = caller
     and c.callee_id = p_callee
     and c.status in ('requested', 'ringing', 'answered')
   order by c.created_at desc
   limit 1;

  if found then
    return jsonb_build_object('ok', true, 'call_id', open_call.id, 'status', open_call.status, 'reused', true);
  end if;

  insert into public.call_records (
    order_kind, order_id, caller_id, callee_id, caller_role, status, provider
  ) values (
    p_order_kind, p_order_id, caller, p_callee, caller_role, 'ringing', 'in_app'
  )
  returning id into record_id;

  -- The other side has to know it is ringing while the app is open, and a
  -- notification is also the only trace when it is not.
  insert into public.notifications (user_id, title, body, payload)
  values (
    p_callee,
    'مكالمة واردة',
    'حد بيحاول يكلمك على الطلب',
    jsonb_build_object(
      'kind', 'order_call',
      'order_kind', p_order_kind,
      'order_id', p_order_id,
      'call_id', record_id,
      'caller_role', caller_role
    )
  );

  return jsonb_build_object('ok', true, 'call_id', record_id, 'status', 'ringing', 'reused', false);
end;
$$;

comment on function public.start_order_call(text, uuid, uuid) is
  'Starts (or reuses) an in-app call between two parties of one order. Records it as ringing and tells the other side. No provider, no number.';

-- ── 2. Answer, decline, hang up ───────────────────────────────────────────
create or replace function public.answer_order_call(p_call_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  me uuid := auth.uid();
  row_call public.call_records%rowtype;
begin
  select * into row_call from public.call_records where id = p_call_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if row_call.callee_id is distinct from me then
    return jsonb_build_object('ok', false, 'error', 'not_callee');
  end if;
  if row_call.status <> 'ringing' then
    return jsonb_build_object('ok', false, 'error', 'not_ringing', 'status', row_call.status);
  end if;

  update public.call_records
     set status = 'answered', started_at = now()
   where id = p_call_id;

  return jsonb_build_object('ok', true, 'call_id', p_call_id, 'status', 'answered');
end;
$$;

create or replace function public.end_order_call(
  p_call_id uuid,
  p_status text default 'ended'
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  me uuid := auth.uid();
  row_call public.call_records%rowtype;
  final_status text;
  length_seconds integer;
begin
  -- declined and missed belong to the person who did not pick up; ended belongs
  -- to either party. A caller cannot record that the other side declined.
  if p_status not in ('ended', 'declined', 'missed', 'failed') then
    return jsonb_build_object('ok', false, 'error', 'bad_status');
  end if;

  select * into row_call from public.call_records where id = p_call_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if me is null or (row_call.caller_id is distinct from me and row_call.callee_id is distinct from me) then
    return jsonb_build_object('ok', false, 'error', 'not_a_party');
  end if;
  if row_call.status in ('ended', 'declined', 'missed', 'failed') then
    return jsonb_build_object('ok', true, 'call_id', p_call_id, 'status', row_call.status, 'already', true);
  end if;

  if p_status in ('declined', 'missed') and row_call.callee_id is distinct from me then
    return jsonb_build_object('ok', false, 'error', 'not_callee');
  end if;

  final_status := case
    when p_status = 'ended' and row_call.status <> 'answered' then 'missed'
    else p_status
  end;

  length_seconds := case
    when row_call.started_at is null then 0
    else greatest(0, extract(epoch from (now() - row_call.started_at))::integer)
  end;

  update public.call_records
     set status = final_status,
         ended_at = now(),
         duration_seconds = length_seconds
   where id = p_call_id;

  return jsonb_build_object(
    'ok', true,
    'call_id', p_call_id,
    'status', final_status,
    'duration_seconds', length_seconds
  );
end;
$$;

comment on function public.answer_order_call(uuid) is
  'The callee picks up. Only the callee, only while it is ringing.';
comment on function public.end_order_call(uuid, text) is
  'Ends a call and records how long it lasted. Declined and missed are the callee''s to say, never the caller''s.';

revoke execute on function public.start_order_call(text, uuid, uuid) from anon;
revoke execute on function public.answer_order_call(uuid) from anon;
revoke execute on function public.end_order_call(uuid, text) from anon;
grant execute on function public.start_order_call(text, uuid, uuid) to authenticated;
grant execute on function public.answer_order_call(uuid) to authenticated;
grant execute on function public.end_order_call(uuid, text) to authenticated;

-- ── 3. The app has to hear the ring ───────────────────────────────────────
-- A table outside the publication accepts the subscription and stays silent
-- (the trap 0051_offers_realtime.sql wrote down). `call_records` was created
-- after that lesson and never added.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = 'call_records'
     )
  then
    alter publication supabase_realtime add table public.call_records;
  end if;
end $$;
