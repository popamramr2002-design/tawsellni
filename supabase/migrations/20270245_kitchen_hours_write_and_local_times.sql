-- 20270245_kitchen_hours_write_and_local_times.sql
--
-- Two things, one story: she can tell the app when she cooks, and the storefront
-- can say when she stops.
--
-- 1. `kitchen_hours` has RLS on with exactly one policy — SELECT for a member —
--    so nothing could ever write a row: the grants exist and the policy refuses.
--    No kitchen in production has a single hour, which is why every card still
--    says «مفتوح النهارده»: a day-level state over an empty table. Her settings
--    screen cannot save hours either, so the write path is the blocker, not the
--    form. `set_kitchen_hours` is that path: security definer, member-checked,
--    replaces the week in one call so a half-saved week is impossible.
--
-- 2. The card needs to say a *time*, and the zone belongs to the kitchen, not to
--    the phone reading it. A customer in Dubai must see «مفتوح لحد 11:00 م» for a
--    kitchen in فيصل, because that is when a cook stops cooking. The app has no
--    IANA conversion (no `timezone` package, and `intl` formats in the device
--    zone), so the conversion happens here, in the one place that already knows
--    Cairo — and only the conversion. The column is a `timestamp without time
--    zone` holding wall-clock, so the client formats it like any other time with
--    the app's own formatter. No `to_char`: presentation is not the database's.
--
--    `today_local` is the third column because «يفتح بكرة» must be honest. The
--    client compares two naive dates — equal is today, +1 is tomorrow, anything
--    else is a day name — with no zone arithmetic and no guessing what today is
--    from the phone's clock. Without it a kitchen closed until Friday would be
--    announced as opening tomorrow.
--
-- Degrading: every new column is nullable. A database without this file leaves
-- the app on tonight's wording rather than crashing it.

-- ── 1. She can set her week ────────────────────────────────────────────────
create or replace function public.set_kitchen_hours(
  p_kitchen_id uuid,
  p_hours jsonb
)
returns integer
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_row jsonb;
  v_count integer := 0;
  v_seen smallint[] := '{}';
  v_weekday smallint;
begin
  -- Membership, not ownership: a manager she added can set her hours too, and
  -- the check is the same one the read policy uses.
  if not public.is_kitchen_member(p_kitchen_id) then
    raise exception 'not a member of this kitchen' using errcode = '42501';
  end if;

  if p_hours is null or jsonb_typeof(p_hours) <> 'array' then
    raise exception 'hours must be a json array' using errcode = '22023';
  end if;

  -- Read every row before deleting anything: a bad row halfway through must not
  -- leave her with a week that is half old and half new.
  for v_row in select * from jsonb_array_elements(p_hours) loop
    v_weekday := (v_row->>'weekday')::smallint;
    if v_weekday is null or v_weekday < 0 or v_weekday > 6 then
      raise exception 'weekday must be 0..6, got %', v_row->>'weekday'
        using errcode = '22023';
    end if;
    if v_weekday = any (v_seen) then
      raise exception 'weekday % appears twice', v_weekday using errcode = '22023';
    end if;
    if (v_row->>'opens_at') is null or (v_row->>'closes_at') is null then
      raise exception 'weekday % needs both opens_at and closes_at', v_weekday
        using errcode = '22023';
    end if;
    -- Casting here rather than in the insert, so a malformed time fails before
    -- the delete below runs.
    perform (v_row->>'opens_at')::time, (v_row->>'closes_at')::time;
    v_seen := v_seen || v_weekday;
  end loop;

  delete from public.kitchen_hours where kitchen_id = p_kitchen_id;

  for v_row in select * from jsonb_array_elements(p_hours) loop
    insert into public.kitchen_hours (kitchen_id, weekday, opens_at, closes_at)
    values (
      p_kitchen_id,
      (v_row->>'weekday')::smallint,
      (v_row->>'opens_at')::time,
      (v_row->>'closes_at')::time
    );
    v_count := v_count + 1;
  end loop;

  return v_count;
end
$function$;

revoke all on function public.set_kitchen_hours(uuid, jsonb) from public;
revoke all on function public.set_kitchen_hours(uuid, jsonb) from anon;
grant execute on function public.set_kitchen_hours(uuid, jsonb) to authenticated;

-- ── 2. The card can say when, in the kitchen's clock ───────────────────────
-- Recreated, not replaced: `create or replace view` cannot add a column.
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
  -- Cairo wall-clock, no offset: the client formats it and never converts it.
  public.kitchen_opens_next_at(k.id) at time zone 'Africa/Cairo'
    as opens_next_at_local,
  public.kitchen_closes_next_at(k.id) at time zone 'Africa/Cairo'
    as closes_next_at_local,
  (now() at time zone 'Africa/Cairo')::date as today_local,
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
