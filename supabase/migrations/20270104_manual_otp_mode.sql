-- Manual WhatsApp OTP — the owner sends the code himself, with no messaging
-- provider at all.
--
-- While `app_settings.manual_otp_enabled` is true, `request-otp` stops calling
-- Meta: it stores the pending request (phone + a fresh 4-digit code) and answers
-- the app with «request received». The owner opens the dashboard page
-- «أكواد الدخول», reads the code and taps once to open WhatsApp on the driver's
-- number with the code pre-filled, then marks the row as sent. `verify-otp`
-- accepts that code through exactly the same hashed row it already checks, so
-- the session it returns is the automatic one.
--
-- The switch is off by default. With it off nothing in the automatic path
-- changes: `request-otp` never reads these columns and `verify-otp` never
-- distinguishes a manual row from an automatic one.
--
-- Idempotent: safe to run more than once.

-- ---------- 1. pending-request columns ----------
alter table public.otp_requests
  add column if not exists delivery_mode text not null default 'auto',
  add column if not exists manual_code text,
  add column if not exists manual_sent_at timestamptz,
  add column if not exists manual_sent_by uuid references public.users (id) on delete set null;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'otp_requests_delivery_mode_check') then
    alter table public.otp_requests
      add constraint otp_requests_delivery_mode_check
      check (delivery_mode in ('auto', 'manual'));
  end if;
end $$;

comment on column public.otp_requests.delivery_mode is
  'auto = the Edge Function delivered the code (Meta/SMS); manual = it is waiting for the owner to send it.';

comment on column public.otp_requests.manual_code is
  'Plain 4-digit code, set only on manual rows so the owner can read it in the dashboard. '
  'otp_requests stays revoked from anon/authenticated (0055) and RLS stays on with no policy, '
  'so this column is reachable only through the service role and the two admin RPCs below. '
  'The row dies with the 10-minute expiry and 0045 prunes the table after 7 days.';

comment on column public.otp_requests.manual_sent_at is
  'When the owner marked the request as sent in the dashboard. NULL = still waiting.';

-- The dashboard reads the newest manual rows only; this keeps that cheap.
create index if not exists otp_manual_pending_idx
  on public.otp_requests (created_at desc)
  where delivery_mode = 'manual' and consumed_at is null;

-- ---------- 2. the switch ----------
-- One row, read by `request-otp` (service role) on every request and by the
-- dashboard page. Off by default: a project that has never opened the page runs
-- the automatic Meta path exactly as before.
insert into public.app_settings (key, value, value_type, category, label_ar, description_ar, is_public)
values (
  'manual_otp_enabled',
  'false'::jsonb,
  'boolean',
  'security',
  'إرسال أكواد الدخول يدويًا عبر واتساب',
  'مفتوح = طلب الدخول يتخزّن هنا وأنت تبعت الكود بنفسك من واتساب. مقفول = الإرسال التلقائي عبر Meta كما هو.',
  false
)
on conflict (key) do nothing;

-- ---------- 3. dashboard RPCs ----------
-- `otp_requests` carries no policy on purpose (0055), so the dashboard cannot
-- read it with the publishable key. These two functions are the only window, and
-- both answer only to an admin (`is_admin()` also enforces the 0047 2FA window).

create or replace function public.admin_manual_otp_pending()
returns table (
  id uuid,
  phone text,
  code text,
  created_at timestamptz,
  expires_at timestamptz,
  sent_at timestamptz,
  attempts int
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    -- Not an error: the dashboard renders an empty list instead of a message
    -- that would tell a non-admin the table exists.
    return;
  end if;

  return query
    select o.id,
           o.phone,
           o.manual_code,
           o.created_at,
           o.expires_at,
           o.manual_sent_at,
           o.attempts
      from public.otp_requests o
     where o.delivery_mode = 'manual'
       and o.consumed_at is null
       and o.expires_at > now()
     order by o.created_at desc
     limit 50;
end $$;

comment on function public.admin_manual_otp_pending() is
  'Live manual OTP requests, newest first, with the plain code for the owner to send. Admin only.';

create or replace function public.admin_manual_otp_mark_sent(p_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  updated int;
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  update public.otp_requests
     set manual_sent_at = now(),
         manual_sent_by = auth.uid()
   where id = p_id
     and delivery_mode = 'manual'
     and consumed_at is null;

  get diagnostics updated = row_count;
  return updated > 0;
end $$;

comment on function public.admin_manual_otp_mark_sent(uuid) is
  'Stamps the request the owner just sent over WhatsApp. Admin only.';

revoke all on function public.admin_manual_otp_pending() from public, anon;
revoke all on function public.admin_manual_otp_mark_sent(uuid) from public, anon;
grant execute on function public.admin_manual_otp_pending() to authenticated;
grant execute on function public.admin_manual_otp_mark_sent(uuid) to authenticated;
