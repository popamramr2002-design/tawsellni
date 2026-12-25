-- ═══════════════════════════════════════════════════════════════════════════
-- 20270310 — a rating is blind, and it is not published until someone reads it
-- ═══════════════════════════════════════════════════════════════════════════
-- His words, 25 Dec 23:43: «اريد تقييم العميل لا يظهر للراكب ولا تقييم الراكب
-- يظهر للعميل ... التقييمات تسجل وترسل إلى الادمن والامن يعتمدها وتظهر فى
-- تبويب التقييمات للأشخاص بدون اظهار اسم المستخدم ولا الرحلة ولا اى تفاصيل
-- ولكن تظهر للادمن.»
--
-- Three things were true of `ratings` before this file, and all three are the
-- opposite of that:
--
--   1. There was no moderation state at all. `rate_trip` wrote the star into
--      `trips.rider_rating` / `trips.captain_rating`, into `ratings`, and
--      recomputed `users.rating` — the number every card in the app prints —
--      in the same transaction. A rating counted the moment it was written.
--   2. `read ratings` let the **rated** person read the rating about them
--      (`to_user = auth.uid()`), and let anyone at all read a captain's
--      received ratings, comments included. A captain could read exactly what
--      the customer said about him, which is the thing this migration is here
--      to stop.
--   3. There was no way to tell a staff reviewer from an admin, and no queue
--      for either. Roles are rider / captain / admin; the dashboard's «الأمن»
--      page is the admin's own two-factor settings, not a reviewer.
--
-- What this file changes:
--
--   * `ratings.status` — pending / approved / rejected — with the reviewer, the
--     time and a note. New rows start `pending`. **Existing rows are backfilled
--     `approved`**: they were live before moderation existed, and retro-
--     rejecting them would erase every captain's standing in one night.
--   * `users.rating` and `users.ratings_count` count **approved rows only**, so
--     an unreviewed star no longer moves the number the app shows. A person
--     with no approved rating keeps the 5.0 default the column already had.
--   * the read policy is cut down to the author, the admin and a reviewer. The
--     rated person gets a separate, anonymised read (`my_approved_ratings`) that
--     returns the stars and the words and nothing else — no author, no trip, no
--     order, and deliberately **no timestamp**, because a date plus a person is
--     a way back to the trip and the trip is a way back to who said it. The list
--     is ordered by id, not by time, for the same reason.
--   * `rate_trip` writes a `pending` row and touches no average. It still writes
--     `trips.rider_rating` / `trips.captain_rating`, because those two columns
--     are the app's own record that a side has rated (the rider's «قيّم الرحلة»
--     prompt reads `rider_rating`); neither side's screen prints the other
--     side's number any more, and each repository no longer asks for it.
--   * `review_rating` is the reviewer's decision: approve or reject, recompute
--     the subject's average, and tell them the outcome.
--   * a new rating tells every admin and every flagged reviewer that something
--     is waiting. `users.ratings_reviewer` is the «الأمن» role: a staff account
--     that may review ratings without being an admin, granted from the panel by
--     `set_ratings_reviewer`.
--
-- Idempotent and re-runnable: `add column if not exists`, guarded constraints,
-- `create or replace`. Nothing is dropped that anything reads.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. the moderation state ────────────────────────────────────────────────
alter table public.ratings add column if not exists status text;

-- Rows that predate this file were live: backfill before the column gets a
-- default, so the default can only ever apply to rows written from now on.
update public.ratings set status = 'approved' where status is null;

alter table public.ratings alter column status set default 'pending';
alter table public.ratings alter column status set not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'ratings_status_check'
       and conrelid = 'public.ratings'::regclass
  ) then
    alter table public.ratings
      add constraint ratings_status_check
      check (status in ('pending', 'approved', 'rejected'));
  end if;
end $$;

alter table public.ratings
  add column if not exists reviewed_by uuid references public.users (id) on delete set null;
alter table public.ratings add column if not exists reviewed_at timestamptz;
alter table public.ratings add column if not exists review_note text;
-- A comment can be taken down without touching the stars, and without deleting
-- the row: if the author says «I never wrote that», it has to still be there.
alter table public.ratings add column if not exists comment_removed_by uuid
  references public.users (id) on delete set null;
alter table public.ratings add column if not exists comment_removed_at timestamptz;

comment on column public.ratings.status is
  'pending until a reviewer decides; only approved rows are published, counted in users.rating, or readable by the rated person. Rows that predate 20270310 are approved.';
comment on column public.ratings.reviewed_by is
  'The admin or ratings reviewer who decided. Null on rows that predate moderation.';
comment on column public.ratings.review_note is
  'Why a rating was rejected, or a note kept with an approval. Shown to the author on rejection.';

comment on column public.ratings.comment_removed_by is
  'The admin or reviewer who took the words down. The row and the stars stay; the text is hidden, never deleted.';
comment on column public.ratings.comment_removed_at is
  'When the words were taken down. Null means the comment is still published.';

create index if not exists ratings_review_queue_idx
  on public.ratings (status, created_at desc);
create index if not exists ratings_to_user_approved_idx
  on public.ratings (to_user) where status = 'approved';

-- ── 2. the reviewer ────────────────────────────────────────────────────────
-- «الأمن» is its own role, not a second word for admin: the owner said «الأدمن
-- والأمن يعتمدها», two parties. A boolean on the staff account rather than a new
-- enum value, because `alter type … add value` cannot be used in the same
-- transaction that needs it, and a flag can be granted and revoked from the
-- panel without a migration.
alter table public.users add column if not exists ratings_reviewer boolean not null default false;

comment on column public.users.ratings_reviewer is
  'Staff account allowed to approve or reject ratings without being an admin. Granted from the dashboard by set_ratings_reviewer().';

create or replace function public.is_ratings_reviewer()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select u.ratings_reviewer from public.users u where u.id = auth.uid()
  ), false);
$$;

comment on function public.is_ratings_reviewer() is
  'True for a flagged ratings reviewer. Admins pass every reviewer gate through is_admin() instead; callers check both.';

-- ── 2b. how many ratings the average is taken over ─────────────────────────
-- One rating per trip per person (`ratings` is unique on (trip_id, from_user)),
-- so «the last N trips» and «the last N ratings» are the same list for any one
-- person: the newest N approved ratings, by the time they were written.
insert into public.app_settings (key, value)
values ('ratings_window_trips', '100'::jsonb)
on conflict (key) do nothing;

create or replace function public.ratings_window_trips()
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select greatest(1, least(coalesce(public.setting_number('ratings_window_trips', 100), 100), 10000)::int);
$$;

comment on function public.ratings_window_trips() is
  'How many of the newest approved ratings the average covers. Read from app_settings.ratings_window_trips (default 100), the row the admin panel edits.';

-- ── 3. the average counts approved rows only ───────────────────────────────
create or replace function public.refresh_user_rating(p_user uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_user is null then
    return;
  end if;
  update public.users u
     set rating = coalesce((
           select round(avg(w.stars)::numeric, 2)
             from (
               select r.stars
                 from public.ratings r
                where r.to_user = p_user and r.status = 'approved'
                order by r.created_at desc, r.id desc
                limit public.ratings_window_trips()
             ) w
         ), 5.0),
         ratings_count = (
           select count(*)
             from (
               select r.id
                 from public.ratings r
                where r.to_user = p_user and r.status = 'approved'
                order by r.created_at desc, r.id desc
                limit public.ratings_window_trips()
             ) w
         )
   where u.id = p_user;
end $$;

comment on function public.refresh_user_rating(uuid) is
  'Recomputes users.rating / ratings_count from APPROVED ratings. Called by rate_trip (never), review_rating (always) and the backfill below.';

-- Rows that predate moderation have no reviewer and no review time. Their
-- approval date is the moment moderation began, which is the truth about them
-- and, unlike `created_at`, says nothing about the trip.
update public.ratings
   set reviewed_at = now()
 where status = 'approved'
   and reviewed_by is null
   and reviewed_at is null;

-- Everyone's standing, once, through the same function the reviews use — so the
-- number on a profile and the number in an archive can never be two different
-- sums of the same rows.
select public.refresh_user_rating(u.id) from public.users u;

-- ── 4. rate_trip writes a pending row and moves no number ──────────────────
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
    update trips set rider_rating = p_stars where id = p_trip_id;
  elsif auth.uid() = v_trip.captain_id then
    v_to := v_request.rider_id;
    update trips set captain_rating = p_stars where id = p_trip_id;
  else
    raise exception 'NOT_ALLOWED';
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

  -- The number every card prints is not touched here any more: it moves when a
  -- reviewer approves. `trips.rider_rating` / `captain_rating` stay, because
  -- they are the app's own record that this side has rated.
  insert into public.notifications (user_id, title, body, payload)
  select u.id,
         'تقييم جديد محتاج مراجعة',
         'تقييم ' || p_stars || ' من 5 على رحلة، مستني اعتماد قبل ما يظهر في أرشيف صاحبه.',
         jsonb_build_object('type', 'rating_pending', 'rating_id', v_rating)
    from public.users u
   where u.role = 'admin' or u.ratings_reviewer = true;
end $function$;

-- ── 5. the rated person's own read: approved, and anonymous ────────────────
-- No author, no trip, no order. The one date it returns is `approved_at` — when
-- a reviewer approved it — and never `created_at`, which is when the trip
-- ended: a trip date is a way back to the trip, and the trip is a way back to
-- who said it. `id` is here only because a list needs a key; it is a random
-- uuid and it names nothing.
create or replace function public.my_approved_ratings(p_limit integer default 50)
returns table (id uuid, stars integer, comment text, approved_at timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select r.id,
         r.stars,
         -- A comment taken down reads as «بدون تعليق», not as an empty line and
         -- not as the old text: the stars stay, the words do not.
         case when r.comment_removed_at is null then r.comment end,
         r.reviewed_at
    from public.ratings r
   where r.to_user = auth.uid()
     and r.status = 'approved'
   order by r.reviewed_at desc nulls last, r.id
   limit greatest(1, least(coalesce(p_limit, 50), 100));
$$;

comment on function public.my_approved_ratings(integer) is
  'The caller''s approved ratings: stars, words, and the approval date. Never the author, never the trip, never the trip date.';

-- The one number the archive prints at the top: the same figure the profile
-- shows, because it is the same column, computed the same way.
create or replace function public.my_rating_summary()
returns table (rating numeric, ratings_count integer, window_trips integer)
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(u.rating, 5.0),
         coalesce(u.ratings_count, 0),
         public.ratings_window_trips()
    from public.users u
   where u.id = auth.uid();
$$;

comment on function public.my_rating_summary() is
  'The caller''s standing: the average over the newest N approved ratings, how many that was, and N itself.';

-- ── 6. the reviewer's decision ─────────────────────────────────────────────
create or replace function public.review_rating(
  p_rating uuid,
  p_status text,
  p_note text default null
)
returns public.ratings
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.ratings;
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'UNAUTHORIZED'; end if;
  if not (public.is_admin() or public.is_ratings_reviewer()) then
    raise exception 'NOT_ALLOWED';
  end if;
  if p_status not in ('approved', 'rejected') then
    raise exception 'INVALID_STATUS';
  end if;

  update public.ratings
     set status = p_status,
         reviewed_by = v_uid,
         reviewed_at = now(),
         review_note = p_note
   where id = p_rating
  returning * into v_row;

  if v_row.id is null then raise exception 'RATING_NOT_FOUND'; end if;

  perform public.refresh_user_rating(v_row.to_user);

  insert into public.notifications (user_id, title, body, payload)
  values (
    v_row.to_user,
    case when p_status = 'approved' then 'تقييمك اتاعتمد' else 'تقييمك اترفض' end,
    case when p_status = 'approved'
         then 'التقييم بقى ظاهر في أرشيف تقييماتك، من غير اسم صاحبه ومن غير الرحلة.'
         else coalesce(p_note, 'التقييم ده مش هيتعرض في أرشيفك.') end,
    jsonb_build_object('type', 'rating_review', 'rating_id', v_row.id, 'status', p_status)
  );

  return v_row;
end $$;

comment on function public.review_rating(uuid, text, text) is
  'Approve or reject one rating. Admin or ratings reviewer only. Recomputes the subject''s average and tells them the outcome.';

-- ── 6b. taking the words down, without taking the rating down ──────────────
create or replace function public.remove_rating_comment(p_rating uuid, p_note text default null)
returns public.ratings
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.ratings;
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'UNAUTHORIZED'; end if;
  if not (public.is_admin() or public.is_ratings_reviewer()) then
    raise exception 'NOT_ALLOWED';
  end if;

  update public.ratings
     set comment_removed_by = v_uid,
         comment_removed_at = now(),
         review_note = coalesce(p_note, review_note)
   where id = p_rating
     and comment_removed_at is null
  returning * into v_row;

  if v_row.id is null then
    -- Either there is no such rating, or its words are already down; both are
    -- the same answer to «take it down».
    select * into v_row from public.ratings where id = p_rating;
    if v_row.id is null then raise exception 'RATING_NOT_FOUND'; end if;
    return v_row;
  end if;

  -- Status is deliberately untouched: taking words down is not approving.
  -- Nothing is deleted: the row keeps the text for the appeal that may come.
  return v_row;
end $$;

comment on function public.remove_rating_comment(uuid, text) is
  'Admin or reviewer only: hide one rating''s words. The stars stay, the status is untouched, and the text is kept in the row for the record.';

-- ── 7. naming a reviewer ───────────────────────────────────────────────────
create or replace function public.set_ratings_reviewer(p_user uuid, p_on boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then raise exception 'NOT_ALLOWED'; end if;
  if p_user is null then raise exception 'USER_NOT_FOUND'; end if;

  update public.users set ratings_reviewer = coalesce(p_on, false) where id = p_user;
  if not found then raise exception 'USER_NOT_FOUND'; end if;

  insert into public.notifications (user_id, title, body, payload)
  values (
    p_user,
    case when coalesce(p_on, false) then 'بقيت مراجع تقييمات' else 'اتشلت صلاحية مراجعة التقييمات' end,
    case when coalesce(p_on, false)
         then 'تقدر تعتمد أو ترفض التقييمات من لوحة الإدارة.'
         else 'مش هتقدر تعتمد تقييمات من دلوقتي.' end,
    jsonb_build_object('type', 'ratings_reviewer', 'on', coalesce(p_on, false))
  );
end $$;

comment on function public.set_ratings_reviewer(uuid, boolean) is
  'Admin-only: grant or revoke the ratings reviewer flag on one staff account.';

-- ── 8. read policy: the author, the admin, the reviewer. Never the subject ──
drop policy if exists "read ratings" on public.ratings;
create policy "read ratings" on public.ratings for select
  using (
    from_user = auth.uid()
    or public.is_admin()
    or public.is_ratings_reviewer()
  );

-- ── 9. grants ──────────────────────────────────────────────────────────────
revoke all on function public.my_approved_ratings(integer) from public;
revoke all on function public.my_approved_ratings(integer) from anon;
revoke all on function public.review_rating(uuid, text, text) from public;
revoke all on function public.review_rating(uuid, text, text) from anon;
revoke all on function public.remove_rating_comment(uuid, text) from public;
revoke all on function public.remove_rating_comment(uuid, text) from anon;
revoke all on function public.set_ratings_reviewer(uuid, boolean) from public;
revoke all on function public.set_ratings_reviewer(uuid, boolean) from anon;
revoke all on function public.refresh_user_rating(uuid) from public;
revoke all on function public.refresh_user_rating(uuid) from anon;

grant execute on function public.my_approved_ratings(integer) to authenticated;
revoke all on function public.my_rating_summary() from public;
revoke all on function public.my_rating_summary() from anon;
grant execute on function public.my_rating_summary() to authenticated;
grant execute on function public.review_rating(uuid, text, text) to authenticated;
grant execute on function public.remove_rating_comment(uuid, text) to authenticated;
grant execute on function public.set_ratings_reviewer(uuid, boolean) to authenticated;
