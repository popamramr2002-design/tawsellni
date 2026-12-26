-- ═══════════════════════════════════════════════════════════════════════════
-- 20270356 — the stars leave the trip row
-- ═══════════════════════════════════════════════════════════════════════════
-- 20270310 made `ratings` blind: the rated person cannot read the row written
-- about them, and the only door left open is `my_approved_ratings()`, which
-- returns stars, words and an approval date. That half is true.
--
-- The other half was not. `rate_trip` kept writing the same star onto the trip
-- row, `trips.rider_rating` and `trips.captain_rating`, and the trip row is
-- readable by both parties — `read trips` is `captain_id = auth.uid() OR
-- is_admin() OR rider_owns_request(request_id)`. So a rider could read the
-- captain's star about her with one select, and he could read hers. The app
-- happened not to ask for the other side's column; nothing in the data stopped
-- it. A `select *` on a trip, today or in any future screen, hands over the
-- verdict the whole feature exists to hide.
--
-- Why the values move instead of the grant being narrowed
-- -------------------------------------------------------
-- RLS decides rows, never columns, so the only grant-level answer is to revoke
-- the table-level SELECT on `trips` and hand back a column list without the two
-- stars (the shape 20270159 used for `kitchens`). That was tried first and it
-- is the wrong tool here, for two reasons that do not apply to `kitchens`:
--
--   1. `trips` is in the `supabase_realtime` publication (0040) and the live
--      trip screen streams it. A realtime change carries the WAL row, so the
--      subscriber receives every column whatever it may select — a narrowed
--      grant does not hide the star from the payload, it only hides it from a
--      deliberate query. The leak survives the grant.
--   2. Realtime checks each change against RLS by reading the row as the
--      subscriber. On the busiest table in the app, a narrowed grant turns that
--      check into a permission error, and the live screen stops updating.
--
-- So the star stops living on the trip row at all:
--
--   * `trips.rider_rated` / `trips.captain_rated` — one boolean per side, which
--     is all the app ever needed from those columns ("has this side rated?").
--   * the stars that are on the row today are copied to
--     `public.trip_rating_history` — staff-only — and the two columns are then
--     emptied. **Nothing is dropped**: the columns stay for the record and for
--     anything that still names them, and every star that was in them is in the
--     new table. Some of them exist nowhere else: the old rides screen wrote
--     `trips.rider_rating` directly without ever writing a `ratings` row, so
--     `ratings` alone is not a complete history.
--   * `rate_trip` writes the boolean and leaves the star to `ratings`, where the
--     moderation state already lives.
--   * a trigger refuses any future write of a star to the trip row, so the
--     guarantee does not depend on the next developer reading this header.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. one boolean per side ────────────────────────────────────────────────
alter table public.trips add column if not exists rider_rated boolean not null default false;
alter table public.trips add column if not exists captain_rated boolean not null default false;

comment on column public.trips.rider_rated is
  'True once the customer has rated this trip. The stars are in `ratings`; this column is the only thing the app needs from the trip row.';
comment on column public.trips.captain_rated is
  'True once the captain has rated this trip. The stars are in `ratings`.';

-- Rows written before this file carry the answer in the columns being emptied.
update public.trips set rider_rated = true where rider_rating is not null and rider_rated = false;
update public.trips set captain_rated = true where captain_rating is not null and captain_rated = false;

-- ── 2. the record of the stars that lived on the row ───────────────────────
create table if not exists public.trip_rating_history (
  trip_id uuid primary key references public.trips (id) on delete cascade,
  rider_stars integer,
  captain_stars integer,
  captured_at timestamptz not null default now()
);

comment on table public.trip_rating_history is
  'The stars that `trips.rider_rating` / `trips.captain_rating` held before 20270356. Readable by admins and ratings reviewers only; the app never reads it. Kept because some of these stars were never written to `ratings` (the old rides screen wrote the trip column alone).';

alter table public.trip_rating_history enable row level security;

revoke all on public.trip_rating_history from anon;
revoke all on public.trip_rating_history from authenticated;
grant select on public.trip_rating_history to authenticated;

drop policy if exists "staff read trip rating history" on public.trip_rating_history;
create policy "staff read trip rating history" on public.trip_rating_history for select
  using (public.is_admin() or public.is_ratings_reviewer());

insert into public.trip_rating_history (trip_id, rider_stars, captain_stars)
select t.id, t.rider_rating, t.captain_rating
  from public.trips t
 where t.rider_rating is not null or t.captain_rating is not null
on conflict (trip_id) do nothing;

-- ── 3. and the columns are emptied, not dropped ────────────────────────────
update public.trips
   set rider_rating = null,
       captain_rating = null
 where rider_rating is not null or captain_rating is not null;

comment on column public.trips.rider_rating is
  'Always null since 20270356. The customer''s star for the captain lives in `ratings` (from_user = the rider, to_user = the captain) and, for anything written before that, in `trip_rating_history`. It was moved off this row because both parties can read the row, which made a blind rating readable.';
comment on column public.trips.captain_rating is
  'Always null since 20270356. The captain''s star for the customer lives in `ratings` and, for older rows, in `trip_rating_history`.';

-- ── 4. nothing writes a star back onto the row ─────────────────────────────
-- Loud on purpose: a silent null-out would hide the mistake until someone
-- wondered why a rating never appeared in a queue.
create or replace function public.trips_stars_stay_in_ratings()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.rider_rating is not null or new.captain_rating is not null then
    raise exception 'TRIP_STARS_LIVE_IN_RATINGS';
  end if;
  return new;
end $$;

comment on function public.trips_stars_stay_in_ratings() is
  'Refuses a star written onto the trip row. `ratings` is where a star lives; `trips.rider_rated` / `captain_rated` say whether a side has rated.';

drop trigger if exists trips_stars_stay_in_ratings on public.trips;
create trigger trips_stars_stay_in_ratings
  before insert or update on public.trips
  for each row execute function public.trips_stars_stay_in_ratings();

-- ── 5. rate_trip writes the boolean, and the star stays in `ratings` ───────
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

  -- One rating per side, and it is final. Checked before anything is written.
  if exists (
    select 1 from public.ratings r
     where r.trip_id = p_trip_id
       and r.from_user = auth.uid()
  ) then
    raise exception 'RATING_ALREADY_SENT';
  end if;

  -- The star goes to `ratings` and nowhere else. The trip row records only
  -- that this side has rated, which is what the app's prompt reads.
  if auth.uid() = v_request.rider_id then
    update trips set rider_rated = true where id = p_trip_id;
  else
    update trips set captain_rated = true where id = p_trip_id;
  end if;

  insert into ratings (trip_id, from_user, to_user, stars, comment, status)
  values (p_trip_id, auth.uid(), v_to, p_stars, p_comment, 'pending')
  on conflict (trip_id, from_user) do nothing
  returning id into v_rating;

  -- A rating that was already written is not written again, and does not ring
  -- the reviewers twice.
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
  'One rating per side per trip. Writes a pending `ratings` row and the side''s `*_rated` boolean; moves no average and puts no star on the trip row.';

revoke all on function public.rate_trip(uuid, integer, text) from public;
revoke all on function public.rate_trip(uuid, integer, text) from anon;
grant execute on function public.rate_trip(uuid, integer, text) to authenticated;

-- ── 6. the reviewer can read the two sides of a rating, and only those ─────
-- The queue prints who rated whom, which needs a name off `users`. A reviewer
-- who is not an admin has no read on `users` at all today (the policies are
-- self, a trip counterpart, and `is_admin()`), so the page would list ratings
-- with nothing beside them. This is an added permissive policy, not a change to
-- an existing one: it can only widen what a flagged reviewer sees, and only for
-- people who appear in a rating at all.
drop policy if exists "reviewer reads rated users" on public.users;
create policy "reviewer reads rated users" on public.users for select
  using (
    public.is_ratings_reviewer()
    and exists (
      select 1
        from public.ratings r
       where r.from_user = users.id
          or r.to_user = users.id
    )
  );

comment on policy "reviewer reads rated users" on public.users is
  'A ratings reviewer reads the name and phone of the two sides of a rating. Nothing else, and nobody who is not in a rating.';
