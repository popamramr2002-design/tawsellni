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
