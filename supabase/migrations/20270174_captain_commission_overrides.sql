-- A commission rate that belongs to one captain, for a window he sets.
--
-- «عايز اقدر اعمل خصومات لكباتن معينين يعنى مثلا كباتن عايز اخلى عمولة 0% فى مدة
-- معينة» — a percentage, a start and an end, and when the window closes the
-- captain returns to the normal rate by himself. A discount that has to be
-- switched off by hand is a discount that runs forever.
--
-- The rate is read inside `commission_rate_for()`, which every money path already
-- calls before it freezes `trips.commission_rate` at accept time, so an override
-- lands in one place and nowhere else. `ends_at` null means lifetime, and the
-- panel prints it as «للعمر» rather than leaving a blank field to be guessed at.

begin;

create table if not exists public.captain_commission_overrides (
  captain_id uuid primary key references public.users (id) on delete cascade,
  -- The rate charged while the window is open, in percent of the final price.
  percentage numeric(5, 2) not null,
  starts_at timestamptz not null default now(),
  -- null = lifetime. Not an empty field: the panel shows «للعمر».
  ends_at timestamptz,
  note text,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  constraint captain_commission_overrides_pct_check check (percentage >= 0 and percentage <= 100),
  constraint captain_commission_overrides_window_check check (ends_at is null or ends_at > starts_at)
);

comment on table public.captain_commission_overrides is
  'عمولة خاصة لكابتن معيّن في مدة محددة. ends_at فاضي = للعمر. commission_rate_for() هي اللي بتقراها.';

create index if not exists captain_commission_overrides_window_idx
  on public.captain_commission_overrides (starts_at, ends_at);

alter table public.captain_commission_overrides enable row level security;

drop policy if exists "admins read captain overrides" on public.captain_commission_overrides;
create policy "admins read captain overrides" on public.captain_commission_overrides
  for select using (public.is_admin());

-- A captain may read his own row: the app must be able to tell him his real rate
-- instead of the global setting.
drop policy if exists "a captain reads his own override" on public.captain_commission_overrides;
create policy "a captain reads his own override" on public.captain_commission_overrides
  for select using (captain_id = auth.uid());

drop policy if exists "admins write captain overrides" on public.captain_commission_overrides;
create policy "admins write captain overrides" on public.captain_commission_overrides
  for all using (public.is_admin()) with check (public.is_admin());

grant select on public.captain_commission_overrides to authenticated;
grant insert, update, delete on public.captain_commission_overrides to authenticated;

/**
 * The override in force for a captain right now, or null.
 *
 * "Now" is when the money is decided, and the money is decided when the captain
 * accepts: `commission_rate_for()` is called there and the result is frozen on
 * the trip. A window that opens after the accept does not rewrite a trip that is
 * already priced, which is what keeps a receipt from changing after the fact.
 */
create or replace function public.captain_override_rate(p_captain uuid, p_at timestamptz default now())
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select o.percentage
    from public.captain_commission_overrides o
   where o.captain_id = p_captain
     and o.starts_at <= p_at
     and (o.ends_at is null or o.ends_at > p_at)
   limit 1;
$$;

comment on function public.captain_override_rate(uuid, timestamptz) is
  'نسبة العمولة الخاصة الشغالة للكابتن في اللحظة دي، أو null لو مفيش.';

revoke execute on function public.captain_override_rate(uuid, timestamptz) from anon;

-- The one function every money path calls. The override replaces the base rate
-- and the level discount still comes off it, floored at zero, so a 0% override
-- stays 0% for every level.
create or replace function public.commission_rate_for(p_captain uuid) returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select greatest(
    0,
    coalesce(public.captain_override_rate(p_captain), public.company_commission_rate())
      - public.captain_level_discount(p_captain)
  );
$$;

comment on function public.commission_rate_for(uuid) is
  'نسبة عمولة الكابتن: الخاصة لو فيه مدة شغالة، وإلا نسبة الشركة، ناقص خصم المستوى، وبأرضية صفر.';

-- What the captain's own screen should print. One call, the real number.
create or replace function public.my_commission_rate() returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select public.commission_rate_for(auth.uid());
$$;

comment on function public.my_commission_rate() is
  'نسبة العمولة الفعلية للمستخدم الحالي — اللي شاشته لازم تعرضها بدل نسبة الإعدادات العامة.';

grant execute on function public.my_commission_rate() to authenticated;

commit;
