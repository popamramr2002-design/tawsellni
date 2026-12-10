-- 20261206_requests_guest_rider.sql
-- «الحجز لشخص آخر»: the rider books for a friend/family member and the captain
-- gets that person's name and number instead of the account holder's.
-- Both columns are optional: a normal booking leaves them null.

alter table public.requests
  add column if not exists guest_name text,
  add column if not exists guest_phone text;

comment on column public.requests.guest_name is
  'Name of the person travelling when the booking is not for the account holder';
comment on column public.requests.guest_phone is
  'Phone of the person travelling; shown to the captain for this request only';
