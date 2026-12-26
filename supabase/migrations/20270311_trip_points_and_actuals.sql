-- ═══════════════════════════════════════════════════════════════════════════
-- 20270311 — the ride's own trail, and the two numbers it proves
-- ═══════════════════════════════════════════════════════════════════════════
-- His words, 25 Dec 23:46: «لما الرحلة تخلص، الأدمن يشوف رقمين جنب بعض في كل
-- رحلة: اللي اتقال وقت الطلب ... واللي حصل فعلاً: الكيلومترات والمدة من لحظة
-- قبول الرحلة لحد إنهائها. ... الوقت والمسافة يتسجلوا وقت الحدث نفسه، مش
-- يتحسبوا بعدين من الفرق بين timestamps في الشاشة.»
--
-- What existed: `requests.distance_km` / `requests.duration_min` are written by
-- the app when the order is placed (the map's estimate), and `trips` copies
-- them at accept, so the **estimate** was already recorded at its own moment.
-- The **actual** was recorded nowhere. `trip_locations` is not a trail: it is
-- one row per trip, `upsert`ed in place by the captain's repository, and deleted
-- after 90 days as a single row — the latest position, not the path.
--
-- So this file adds the path, and the two numbers that come off it:
--
--   * `trip_points` — one row per position pulse, written by the captain's app
--     while he is on the trip. Append-only: there is an insert policy and no
--     update or delete policy at all, because this is the record a disputed
--     fare is argued from.
--   * `trip_actual_distance` — haversine over consecutive points, with the two
--     filters that make the number honest rather than doubled: a point whose
--     reported accuracy is worse than 50 m is dropped, and a leg whose implied
--     speed exceeds 150 km/h is a GPS jump and is not counted (the previous good
--     point stays the anchor, so the next real leg is still measured).
--   * `trips.actual_distance_km` and `trips.actual_duration_min`, written once,
--     by a trigger, at the moment `completed_at` is set — not computed in a
--     screen. The duration is `accepted_at → completed_at`, which is what the
--     owner asked for.
--
-- Old trips show empty. There was no trail to compute from, and inventing one
-- from `trip_locations` would print the distance between two points as the
-- distance driven.
--
-- Read access: `is_admin()` or `is_ratings_reviewer()`, and nobody else — not
-- the captain who drove it, not the customer who was in it. A trail of where a
-- person went is not theirs to browse, and the staff flag is the same «الأمن»
-- flag the ratings queue uses.
--
-- Idempotent and re-runnable.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. the trail ───────────────────────────────────────────────────────────
create table if not exists public.trip_points (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips (id) on delete cascade,
  lat double precision not null,
  lng double precision not null,
  ts timestamptz not null default now(),
  accuracy_m double precision
);

comment on table public.trip_points is
  'One row per position pulse while the captain is on the trip (20270311). Append-only: the trail a disputed fare is argued from.';

create index if not exists trip_points_trip_ts_idx
  on public.trip_points (trip_id, ts);

alter table public.trip_points enable row level security;

drop policy if exists "a trip's captain writes its points" on public.trip_points;
create policy "a trip's captain writes its points" on public.trip_points
  for insert with check (
    exists (
      select 1 from public.trips t
       where t.id = trip_id and t.captain_id = auth.uid()
    )
  );

drop policy if exists "staff read trip points" on public.trip_points;
create policy "staff read trip points" on public.trip_points
  for select using (public.is_admin() or public.is_ratings_reviewer());

-- No update and no delete policy on purpose: a trail that can be edited after
-- the fact is not evidence.

revoke all on public.trip_points from anon;

-- ── 2. the two columns the trigger fills ───────────────────────────────────
alter table public.trips add column if not exists actual_distance_km numeric(8, 2);
alter table public.trips add column if not exists actual_duration_min numeric(8, 2);

comment on column public.trips.actual_distance_km is
  'Kilometres driven from accept to finish, summed from trip_points with the accuracy and speed filters (20270311). Null on a trip with no trail.';
comment on column public.trips.actual_duration_min is
  'Minutes from accepted_at to completed_at, written once at completion (20270311).';

-- ── 3. the distance, with the noise filters ────────────────────────────────
create or replace function public.trip_actual_distance(p_trip_id uuid)
returns numeric
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_prev public.trip_points;
  v_row public.trip_points;
  v_points int := 0;
  v_total double precision := 0;
  v_leg double precision;
  v_seconds double precision;
  v_kmh double precision;
  v_earth_km constant double precision := 6371.0088;
begin
  for v_row in
    select *
      from public.trip_points
     where trip_id = p_trip_id
       -- A fix the phone itself says is worse than 50 m is not a position.
       and (accuracy_m is null or accuracy_m <= 50)
     order by ts, id
  loop
    v_points := v_points + 1;
    if v_prev.id is null then
      v_prev := v_row;
      continue;
    end if;

    v_leg := 2 * v_earth_km * asin(sqrt(
             power(sin(radians(v_row.lat - v_prev.lat) / 2), 2)
           + cos(radians(v_prev.lat)) * cos(radians(v_row.lat))
             * power(sin(radians(v_row.lng - v_prev.lng) / 2), 2)));

    v_seconds := greatest(extract(epoch from (v_row.ts - v_prev.ts)), 0);
    v_kmh := case when v_seconds > 0 then v_leg / (v_seconds / 3600.0) else null end;

    -- Faster than 150 km/h is a GPS jump, not this ride: skip the point and keep
    -- the last good one as the anchor, so the next real leg is still measured.
    if v_kmh is not null and v_kmh > 150 then
      continue;
    end if;

    v_total := v_total + v_leg;
    v_prev := v_row;
  end loop;

  -- One point is a place, not a distance. Returning 0 here would print «0 كم»
  -- for a ride whose trail never existed, and a zero is a number someone would
  -- believe; null says there was nothing to measure.
  if v_points < 2 then
    return null;
  end if;

  return round(v_total::numeric, 2);
end $$;

comment on function public.trip_actual_distance(uuid) is
  'Kilometres along one trip''s points: accuracy > 50 m dropped, legs faster than 150 km/h treated as GPS jumps.';

-- ── 4. written once, at the moment the trip finishes ───────────────────────
create or replace function public.trg_trips_set_actuals()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.completed_at is not null and old.completed_at is null then
    new.actual_distance_km := public.trip_actual_distance(new.id);
    new.actual_duration_min := round(
      extract(epoch from (new.completed_at - new.accepted_at)) / 60.0, 2);
  end if;
  return new;
end $$;

drop trigger if exists trips_set_actuals on public.trips;
create trigger trips_set_actuals
  before update on public.trips
  for each row execute function public.trg_trips_set_actuals();

revoke all on function public.trip_actual_distance(uuid) from public;
revoke all on function public.trip_actual_distance(uuid) from anon;
grant execute on function public.trip_actual_distance(uuid) to authenticated;
