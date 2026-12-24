-- ═══════════════════════════════════════════════════════════════════════════
-- 20270180_masked_call_seam.sql — the record and the seam, no provider
-- ═══════════════════════════════════════════════════════════════════════════
-- A masked call between the parties on an order runs until somebody hangs up
-- («يفضل ان تترك مفتوحة لحين انتهاء المكالمة»). There is no timer.
--
-- The provider is a purchase, not a design decision: nothing is opened or paid
-- without his approval, so this file does NOT build against Twilio or anybody
-- else. It builds the seam — one function whose body answers «الخدمة مش مفعّلة»
-- until a key exists — and the record the call leaves behind.
--
-- The record is the fact, never the content: who called whom, when, how long.
-- **No audio, and no column for audio.** A recorded phone call between a
-- customer and a captain is a different product with different obligations; if
-- he ever wants it, that is his explicit decision, not something that arrives
-- with a migration.
--
-- Idempotent.
-- ═══════════════════════════════════════════════════════════════════════════

create table if not exists public.call_records (
  id uuid primary key default gen_random_uuid(),
  order_kind text not null
    check (order_kind in ('ride', 'kitchen', 'shipment', 'grocery', 'school')),
  order_id uuid not null,
  caller_id uuid references public.users (id) on delete set null,
  callee_id uuid references public.users (id) on delete set null,
  caller_role text check (caller_role in ('customer', 'cook', 'courier', 'support')),
  status text not null default 'requested'
    check (status in ('requested', 'no_provider', 'ringing', 'answered', 'declined', 'missed', 'ended', 'failed')),
  started_at timestamptz,
  ended_at timestamptz,
  duration_seconds integer check (duration_seconds is null or duration_seconds >= 0),
  provider text,
  provider_call_id text,
  created_at timestamptz not null default now()
);

create index if not exists call_records_order_idx
  on public.call_records (order_kind, order_id, created_at desc);

comment on table public.call_records is
  'The fact of a masked call: who called whom on which order, when, and how long. No audio, and no column for audio — recording a call is a separate decision nobody has made.';

alter table public.call_records enable row level security;

drop policy if exists "call records: party or admin read" on public.call_records;
create policy "call records: party or admin read" on public.call_records
  for select to authenticated
  using (public.is_admin() or caller_id = auth.uid() or callee_id = auth.uid());

-- No insert policy: rows are written by start_masked_call() only, so the caller
-- cannot invent a record of a call that never happened.
grant select on public.call_records to authenticated;

create or replace function public.start_masked_call(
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

  -- A call belongs to a live order, like writing in its chat.
  if not public.order_chat_open(p_order_kind, p_order_id) then
    return jsonb_build_object('ok', false, 'error', 'order_closed');
  end if;

  insert into public.call_records (order_kind, order_id, caller_id, callee_id, caller_role, status)
  values (p_order_kind, p_order_id, caller, p_callee, caller_role, 'no_provider')
  returning id into record_id;

  -- The seam. Replace this body when a provider is chosen and paid for; nothing
  -- above or below it changes.
  return jsonb_build_object(
    'ok', false,
    'error', 'provider_not_configured',
    'message', 'الخدمة مش مفعّلة',
    'call_id', record_id
  );
end;
$$;

comment on function public.start_masked_call(text, uuid, uuid) is
  'The seam for a masked call between two parties of an order. Records the attempt and answers «الخدمة مش مفعّلة» until a provider is chosen. Replace the body only.';

revoke execute on function public.start_masked_call(text, uuid, uuid) from anon;
grant execute on function public.start_masked_call(text, uuid, uuid) to authenticated;
