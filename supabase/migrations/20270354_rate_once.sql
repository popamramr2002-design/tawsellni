-- 20270354_rate_once.sql — one rating per side, and it cannot be rewritten
--
-- `rate_trip` already refused a second *ratings row* (the insert conflicts and
-- returns null), but it wrote `trips.rider_rating` / `trips.captain_rating`
-- before that check. So a second call changed the star the app prints while the
-- moderated row stayed as it was: the record said one thing, the trip column
-- said another, and the reviewers never saw the change.
--
-- The guard now runs first, before any write, and says so: RATING_ALREADY_SENT.
-- Nothing else about the function changes — it still writes a pending row and
-- still moves no average.

create or replace function public.rate_trip(p_trip_id uuid, p_stars integer, p_comment text default null::text)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_trip trips;
  v_request requests;
  v_to uuid;
  v_rating uuid;
begin
  if p_stars < 1 or p_stars > 5 then raise exception 'INVALID_STARS'; end if;
  select * into v_trip from trips where id = p_trip_id;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  if v_trip.completed_at is null then raise exception 'TRIP_NOT_DELIVERED'; end if;
  select * into v_request from requests where id = v_trip.request_id;

  if auth.uid() = v_request.rider_id then
    v_to := v_trip.captain_id;
  elsif auth.uid() = v_trip.captain_id then
    v_to := v_request.rider_id;
  else
    raise exception 'NOT_ALLOWED';
  end if;

  -- One rating per side, and it is final. Checked before the star is written,
  -- so a second tap cannot move the number the record shows.
  if exists (
    select 1 from public.ratings r
     where r.trip_id = p_trip_id
       and r.from_user = auth.uid()
  ) then
    raise exception 'RATING_ALREADY_SENT';
  end if;

  if auth.uid() = v_request.rider_id then
    update trips set rider_rating = p_stars where id = p_trip_id;
  else
    update trips set captain_rating = p_stars where id = p_trip_id;
  end if;

  insert into ratings (trip_id, from_user, to_user, stars, comment, status)
  values (p_trip_id, auth.uid(), v_to, p_stars, p_comment, 'pending')
  on conflict (trip_id, from_user) do nothing
  returning id into v_rating;

  if v_rating is null then
    return;
  end if;

  insert into public.notifications (user_id, title, body, payload)
  select u.id,
         'تقييم جديد محتاج مراجعة',
         'تقييم ' || p_stars || ' من 5 على رحلة، مستني اعتماد قبل ما يظهر في أرشيف صاحبه.',
         jsonb_build_object('type', 'rating_pending', 'rating_id', v_rating)
    from public.users u
   where u.role = 'admin' or u.ratings_reviewer = true;
end $function$;

comment on function public.rate_trip(uuid, integer, text) is
  'One rating per side per trip. Writes a pending row, moves no average, and refuses a second write with RATING_ALREADY_SENT.';
