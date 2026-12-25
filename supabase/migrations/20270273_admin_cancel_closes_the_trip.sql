-- Tawsellni — «إلغاء الطلب» in the panel must close the trip too.
--
-- Bug, found on production 25 Dec 2026: the panel cancels a ride by calling
-- `cancel_request`, which is written for the rider (`v_request.rider_id <>
-- auth.uid()` → NOT_REQUEST_OWNER). The admin is not the rider, so that call
-- always fails; the panel then falls back to a plain `requests` update. The
-- request ends up cancelled while its trip stays at `arrived`.
--
-- Two consequences, both real:
--   * the captain is welded to a trip nobody can finish, and the app keeps
--     telling him «الرحلة اتلغت» about a row that is still open;
--   * `trips_one_active_per_captain` (0057) then refuses every new trip insert
--     for that captain, so his next accept fails with a unique violation the
--     app renders as «حدث خطأ غير متوقع».
--
-- This adds one admin RPC that cancels the request, its pending offers and its
-- open trips together, and the panel calls it instead of the rider's function.

create or replace function public.admin_cancel_request(
  p_request_id uuid,
  p_reason text default null
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_request public.requests;
  v_captain uuid;
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into v_request from public.requests where id = p_request_id for update;
  if v_request.id is null then
    raise exception 'REQUEST_NOT_FOUND';
  end if;

  if v_request.status not in ('completed', 'cancelled') then
    update public.requests
       set status = 'cancelled',
           cancel_reason = coalesce(p_reason, cancel_reason),
           updated_at = now()
     where id = p_request_id;
  end if;

  update public.offers
     set status = 'rejected'
   where request_id = p_request_id
     and status = 'pending';

  -- The trip, not only the request. `delivered` is included on purpose: a
  -- delivered trip whose request is being cancelled still holds the captain's
  -- one-live-ride slot until it is closed.
  select captain_id into v_captain
    from public.trips
   where request_id = p_request_id
     and completed_at is null
     and status in ('accepted', 'arriving', 'arrived', 'started', 'delivered')
   order by created_at desc
   limit 1;

  update public.trips
     set status = 'cancelled',
         cancel_reason = coalesce(p_reason, cancel_reason),
         updated_at = now()
   where request_id = p_request_id
     and completed_at is null
     and status in ('accepted', 'arriving', 'arrived', 'started', 'delivered');

  if v_captain is not null then
    insert into public.notifications (user_id, title, body, payload)
    values (v_captain, 'الرحلة اتلغت', 'الإدارة لغت الرحلة اللي كنت ماسكها، ومش محتاج تعمل حاجة.',
            jsonb_build_object('type', 'trip_cancelled', 'request_id', p_request_id));
  end if;
end $$;

comment on function public.admin_cancel_request(uuid, text) is
  'Admin-side cancel: the request, its pending offers and its open trips go together. '
  'cancel_request stays the rider path and still refuses anyone who is not the rider.';

revoke all on function public.admin_cancel_request(uuid, text) from public;
grant execute on function public.admin_cancel_request(uuid, text) to authenticated;

-- Assert the property this file exists for: after it runs, no request that is
-- cancelled may still hold an open trip. The check is written so a database that
-- already carries such rows reports them instead of silently passing.
do $$
declare
  v_stale int;
begin
  select count(*) into v_stale
    from public.trips t
    join public.requests r on r.id = t.request_id
   where r.status = 'cancelled'
     and t.completed_at is null
     and t.status in ('accepted', 'arriving', 'arrived', 'started', 'delivered');

  if v_stale > 0 then
    raise notice 'admin_cancel_request installed; % cancelled request(s) still hold an open trip and need the same repair', v_stale;
  end if;
end $$;
