-- 20270171_my_kitchens_clock.sql — her own panel reads the same clock the
-- customer does
--
-- 20270166 gave the storefront a clock (`kitchen_open_now`,
-- `kitchen_opens_next_at`) and left `my_kitchens()` returning the bare switch.
-- So the one screen she opens every evening could not say what her own week
-- says: a customer standing on a closed kitchen's card read «مقفول دلوقتي —
-- يفتح بكرة 6:00 م» while she read «مفتوح النهاردة» and could not tell why no
-- order was arriving.
--
-- Two columns added, both read-only, both from the same two functions the
-- storefront already uses. There is no second definition of open in this file.
--
-- What does not change: the function stays `security definer`, stays scoped to
-- `auth.uid()`, still returns only the kitchens she is a member of, and still
-- carries `area` and never the street — the pickup point lives in
-- `kitchen_pickup`, which has no policy for a cook.
--
-- The return type changes, so `create or replace` cannot carry it: the function
-- is dropped and recreated, and both grants are reissued below, because a
-- dropped function takes its grants with it and an unrevoked default would hand
-- execute to `public` for one deployment window.
--
-- Degrading: the app reads both columns as optional. Against a database without
-- this file her panel shows the switch alone, exactly as it does tonight.
--
-- Depends on 20270166 (both functions). Verification: syntax check only — this
-- file is committed as a file and is applied by the database owner.

drop function if exists public.my_kitchens();

create function public.my_kitchens()
returns table (
  kitchen_id uuid,
  name text,
  area text,
  is_open boolean,
  member_role text,
  is_open_now boolean,
  opens_next_at timestamptz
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
    public.kitchen_opens_next_at(k.id)
  from public.kitchen_members m
  join public.kitchens k on k.id = m.kitchen_id
  where m.user_id = auth.uid()
  order by k.name;
$$;

revoke all on function public.my_kitchens() from public, anon;
grant execute on function public.my_kitchens() to authenticated;
