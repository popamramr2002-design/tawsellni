-- ═══════════════════════════════════════════════════════════════════════════
-- 20270147_cancel_guest_request.sql — a signed-out rider can cancel their ride
-- ═══════════════════════════════════════════════════════════════════════════
-- The client has called `cancel_request` for guests since the guest flow was
-- written, and `20270117` revoked anon from that function. The call was denied
-- and the repository swallowed the error, so a guest tapped cancel, saw
-- "تم إلغاء الرحلة", and the ride stayed live.
--
-- Granting anon `cancel_request` is not the fix: it takes a request id and
-- cancels it, so the public key would cancel anyone's ride. This function is
-- the guest-only door:
--   * it refuses any row that is not a guest row (rider_id is null and a
--     guest_phone is present), so it can never touch a signed-in rider's ride;
--   * it refuses any status where cancelling is not a legitimate move;
--   * it returns whether it cancelled, so the screen can say what happened
--     instead of guessing.
-- The work itself is `cancel_request`'s, unchanged: status, offers, trip.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.cancel_guest_request(
  p_request_id uuid,
  p_reason text default ''
)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_status public.request_status;
  v_is_guest boolean;
begin
  select r.status,
         (r.rider_id is null and r.guest_phone is not null)
    into v_status, v_is_guest
    from public.requests r
   where r.id = p_request_id;

  if v_status is null then
    return false;                       -- no such request
  end if;
  if not coalesce(v_is_guest, false) then
    return false;                       -- a signed-in rider's row: not this door
  end if;
  if v_status not in ('searching', 'offered', 'accepted') then
    return false;                       -- already finished, already cancelled, or on the road
  end if;

  perform public.cancel_request(p_request_id, coalesce(p_reason, ''));
  return true;
end;
$$;

revoke all on function public.cancel_guest_request(uuid, text) from public;
grant execute on function public.cancel_guest_request(uuid, text) to anon, authenticated, service_role;

comment on function public.cancel_guest_request(uuid, text) is
  'Cancels a guest request by id and returns whether it did. Refuses non-guest '
  'rows and statuses where cancellation is not legitimate (20270147).';
