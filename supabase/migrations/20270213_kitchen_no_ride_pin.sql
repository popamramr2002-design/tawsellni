-- 20270172_kitchen_no_ride_pin.sql — a kitchen order has no rider, so it has no
-- ride PIN to verify.
--
-- `advance_trip('started')` refuses a trip unless the request verified a ride
-- PIN in the last ten minutes, and it reads the switch as ON when
-- `safety_snapshot->>'require_ride_pin'` is absent (20261217, line 73-86). A
-- kitchen order is dispatched by `dispatch_kitchen_order` (20270108, line 192)
-- with no `safety_snapshot` and no `ride_pin` at all: there is nobody to share a
-- PIN with, because the customer is not in the car. The captain could therefore
-- arrive at the kitchen and never move the trip again — `started_at` would stay
-- null, `delivered` is refused until a trip is `started`, and the food could
-- never be marked collected or delivered.
--
-- The fix is deliberately the narrowest one available:
--
--   * the default stays `true`, so the ride service keeps requiring its PIN;
--   * nothing in the ride path is touched, redefined or re-created;
--   * only a row whose `variant` is 'kitchen' is affected, and only to set the
--     switch it was already going to be read through.
--
-- A trigger rather than a redefinition of `dispatch_kitchen_order`: that function
-- has been replaced five times since it was written (20270108, 20270110,
-- 20270136, 20270137, 20270169), and the newest of those is not applied in
-- production yet. Copying its body here would either resurrect an older version
-- or race a file the owner has not run. A trigger on the insert cannot.

create or replace function public.kitchen_request_has_no_ride_pin()
returns trigger
language plpgsql
as $$
begin
  -- `||` on jsonb replaces the key if it is already there, so a future dispatch
  -- that sets the switch itself is not fought with, only agreed with.
  new.safety_snapshot :=
    coalesce(new.safety_snapshot, '{}'::jsonb) || '{"require_ride_pin": false}'::jsonb;
  return new;
end $$;

comment on function public.kitchen_request_has_no_ride_pin() is
  'A kitchen order has no rider and no ride PIN: the switch that gates '
  'advance_trip(started) is set off at insert.';

drop trigger if exists kitchen_request_no_ride_pin on public.requests;

create trigger kitchen_request_no_ride_pin
  before insert on public.requests
  for each row
  when (new.variant = 'kitchen')
  execute function public.kitchen_request_has_no_ride_pin();

-- Any kitchen order already in flight was inserted before the trigger existed
-- and carries no switch, so the same ten-minute PIN check is still standing
-- between a captain and his own delivery. This repairs those rows and nothing
-- else: a kitchen request whose switch is already off is not rewritten, and no
-- other variant is read, let alone written.
update public.requests
   set safety_snapshot =
         coalesce(safety_snapshot, '{}'::jsonb) || '{"require_ride_pin": false}'::jsonb
 where variant = 'kitchen'
   and coalesce(safety_snapshot ->> 'require_ride_pin', 'true') <> 'false';
