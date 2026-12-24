-- 09_kitchen_no_ride_pin_and_closes_at.sql — two small independent files, in one
-- paste
--
-- Neither depends on the other, and neither depends on 169-171. They are together
-- only so this is one paste instead of two.
--
--   §1  20270172  a kitchen order has no rider, so it has no ride PIN to verify
--   §2  20270173  «مفتوح لحد 11:00 م» — the open half of the clock
--
-- Order matters only in one direction: §2 needs `20270166` (the hours table and
-- its two functions), which is file 05 of the seven you already have. §1 needs
-- nothing beyond the `requests` table.
--
-- ── What is proven, and what is not ────────────────────────────────────────
--
-- Both files are **syntax-checked only**. Neither has ever been executed against
-- a database. The replay that proved the ten kitchen migrations ran in CI on a
-- branch, and these two were written after it. So read them as unproven until a
-- replay or a run says otherwise.
--
-- What that means in practice, if something goes wrong:
--
--   §1 is a `before insert` trigger on `public.requests`, narrowed to
--   `new.variant = 'kitchen'`, plus a scoped repair of kitchen rows already in
--   flight. If it fails, it fails at creation and nothing else is touched. If it
--   succeeds and is wrong, the symptom is a ride request that stops demanding a
--   PIN — which cannot happen here, because the trigger's `when` clause is the
--   only thing that decides, and it names the variant. To undo it:
--   `drop trigger kitchen_request_no_ride_pin on public.requests;`
--
--   §2 adds one function, then drops and recreates `kitchen_cards` and
--   `my_kitchens` to carry one more column. A failure between the drop and the
--   create would leave the storefront without its card view, which is the one
--   failure worth avoiding: if the run stops after `drop view kitchen_cards` and
--   before `create view`, re-run §2 on its own, because the create is the next
--   statement. Both objects are recreated with their grants in the same file.
--
-- Nothing here is wrapped in a transaction, for the same reason as 08: a failure
-- in §2 must not roll back §1.
--
-- ── Run it once ────────────────────────────────────────────────────────────
--
-- §1's trigger is dropped first if it exists, so a second run is harmless. §2
-- drops and recreates both objects, also harmless. Re-running the whole file is
-- safe; the note above about a stopped run is the only case that needs a hand.

-- ==========================================================================
-- §1  20270172_kitchen_no_ride_pin.sql
-- ==========================================================================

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

-- ==========================================================================
-- §2  20270173_kitchen_closes_at.sql
-- ==========================================================================

-- 20270173_kitchen_closes_at.sql — «مفتوح لحد 11:00 م»
--
-- 20270166 gave the storefront a clock that answers two questions: is she open
-- (`kitchen_open_now`) and when does she open next (`kitchen_opens_next_at`). A
-- closed kitchen therefore reads «مقفول دلوقتي — يفتح بكرة 6:00 م». An open one
-- reads nothing at all, which is the half of the sentence a customer standing on
-- the card actually needs before he starts choosing food: whether he has time.
--
-- One function and one column, from the same rules the other two already use:
--
--   * `kitchen_closes_next_at` — the next instant her window shuts, in the same
--     Cairo wall clock the open check reads. An overnight window (closes_at <=
--     opens_at, rule 2 of 20270166) closes on the *next* calendar day, which is
--     the one case a naive `date + closes_at` gets wrong: a 18:00-02:00 kitchen
--     would report a close that is already nine hours in the past.
--   * `kitchen_cards.closes_next_at` — the customer's projection carries it, and
--     `my_kitchens.closes_next_at` gives her panel the same number, because the
--     two screens disagreeing about her own hours is the defect 20270171 fixed
--     for opening time.
--
-- Both views/functions are dropped and recreated rather than replaced: the
-- column order changes, and `create or replace view` cannot add a column.
-- Grants are reissued below for exactly that reason — a recreated object
-- inherits the schema default ACL, and the default is not what we want for one
-- deployment window.
--
-- Degrading: the app reads the column as optional. Against a database without
-- this file the card and her panel show no closing time, exactly as tonight.
--
-- Depends on 20270166 (the hours table and its two functions) and 20270171
-- (`my_kitchens` as it currently stands). Verification: syntax check only — this
-- file is committed as a file and is applied by the database owner.

-- ── 1. When does she shut? ─────────────────────────────────────────────────
-- Only today and tomorrow are candidates: the next close is at most one window
-- away, and a window is at most a day plus its overnight tail.
create or replace function public.kitchen_closes_next_at(p_kitchen_id uuid)
returns timestamptz
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with t as (
    select now() as ts, (now() at time zone 'Africa/Cairo') as local_now
  ),
  candidate as (
    select (
      (t.local_now::date + d.day_offset) + h.closes_at
      -- An overnight window shuts on the following calendar day. Without this a
      -- 18:00-02:00 kitchen reports a close that has already happened.
      + case when h.closes_at <= h.opens_at then interval '1 day' else interval '0' end
    ) at time zone 'Africa/Cairo' as closes_ts
      from generate_series(0, 1) as d(day_offset)
      cross join t
      join public.kitchen_hours h
        on h.kitchen_id = p_kitchen_id
       and h.weekday = extract(dow from (t.local_now::date + d.day_offset))::smallint
  )
  select min(c.closes_ts)
    from candidate c
   cross join t
   where c.closes_ts > t.ts;
$$;

revoke all on function public.kitchen_closes_next_at(uuid) from public, anon;
grant execute on function public.kitchen_closes_next_at(uuid) to authenticated, anon;

-- ── 2. What the customer sees ──────────────────────────────────────────────
-- 20270166's view, restated with one more column. Nothing else in the select
-- changes, and the posture is the same: read only, nothing for the public role.
drop view if exists public.kitchen_cards;

create view public.kitchen_cards
with (security_invoker = true) as
select
  k.id,
  k.name,
  k.area,
  k.city,
  k.description,
  k.cover_url,
  k.cook_portrait_url,
  k.photo_urls,
  k.is_open,
  public.kitchen_open_now(k.id) as is_open_now,
  public.kitchen_opens_next_at(k.id) as opens_next_at,
  public.kitchen_closes_next_at(k.id) as closes_next_at,
  k.min_order,
  k.delivery_fee,
  k.service_fee,
  k.prep_minutes,
  k.sort_order,
  k.created_at
from public.kitchens k
where k.status = 'active';

revoke all on public.kitchen_cards from public;
revoke all on public.kitchen_cards from anon, authenticated;
grant select on public.kitchen_cards to anon, authenticated;

-- ── 3. What she sees ───────────────────────────────────────────────────────
-- 20270171's function, restated with the same column. Still `security definer`,
-- still scoped to `auth.uid()`, still her own kitchens only.
drop function if exists public.my_kitchens();

create function public.my_kitchens()
returns table (
  kitchen_id uuid,
  name text,
  area text,
  is_open boolean,
  member_role text,
  is_open_now boolean,
  opens_next_at timestamptz,
  closes_next_at timestamptz
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    k.id,
    k.name,
    k.area,
    k.is_open,
    m.role,
    public.kitchen_open_now(k.id),
    public.kitchen_opens_next_at(k.id),
    public.kitchen_closes_next_at(k.id)
  from public.kitchen_members m
  join public.kitchens k on k.id = m.kitchen_id
  where m.user_id = auth.uid()
  order by k.name;
$$;

revoke all on function public.my_kitchens() from public, anon;
grant execute on function public.my_kitchens() to authenticated;
