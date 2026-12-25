-- The codes page has to know which way a code was meant to leave.
--
-- `otp_requests.channel` is 'whatsapp' or 'sms' (0001_schema), and the page reads
-- the queue through `admin_manual_otp_pending()`, which never returned it — so
-- the copy could only guess, and it guessed WhatsApp.
--
-- An OUT column is part of a function's return type, and `create or replace`
-- cannot change it, so the function is dropped and recreated. The grants are
-- re-issued below: dropping the function takes them with it.

drop function if exists public.admin_manual_otp_pending();

create or replace function public.admin_manual_otp_pending()
returns table (
  id uuid,
  phone text,
  code text,
  channel text,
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
           o.channel,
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
  'Live manual OTP requests, newest first, with the plain code for the owner to send, and the channel it was asked for. Admin only.';

revoke all on function public.admin_manual_otp_pending() from public, anon;
grant execute on function public.admin_manual_otp_pending() to authenticated;
