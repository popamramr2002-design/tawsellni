-- ═══════════════════════════════════════════════════════════════════════════
-- 20270207_kitchen_health_certificate_deadline.sql — the certificate gets a
-- date, and the number of days lives in the panel
-- ═══════════════════════════════════════════════════════════════════════════
-- `20270205` added `health_certificate_due_at` and nothing wrote it, so the
-- deadline was a column that could only ever be null. Approval writes it now.
--
-- The number of days is a row, not a constant: every other number in this
-- product lives in `app_settings` where the operator can change it without a
-- release, and a deadline a home cook is judged by is exactly that kind of
-- number. Thirty is the starting value, not a rule.
--
-- Nothing here refuses an order. Whether an overdue certificate stops a kitchen
-- is the owner's decision; this file only makes lateness visible.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

insert into public.app_settings (key, value)
values (
  'kitchen_health_certificate_days',
  jsonb_build_object(
    'days', 30,
    'value_type', 'number',
    'category', 'kitchens',
    'label_ar', 'مدة مهلة الشهادة الصحية (أيام)',
    'min', 0,
    'max', 365
  )
)
on conflict (key) do nothing;

-- Read through the same jsonb guard as every other settings reader: the rows are
-- not uniformly shaped, and a bare cast pastes clean and fails forever.
create or replace function public.kitchen_health_certificate_days()
returns integer
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    (
      select (s.value ->> 'days')::int
        from public.app_settings s
       where s.key = 'kitchen_health_certificate_days'
         and jsonb_typeof(s.value -> 'days') = 'number'
    ),
    30
  );
$$;

revoke all on function public.kitchen_health_certificate_days() from public, anon;
grant execute on function public.kitchen_health_certificate_days() to authenticated;

create or replace function public.set_health_certificate_deadline()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  -- Only on the transition into approved, and never over a date already set: a
  -- second approval must not push a woman's deadline further out.
  if new.status = 'approved'
     and coalesce(old.status, '') <> 'approved'
     and new.health_certificate_due_at is null then
    new.health_certificate_due_at :=
      now() + make_interval(days => public.kitchen_health_certificate_days());
  end if;
  return new;
end $$;

drop trigger if exists trg_health_certificate_deadline on public.kitchen_applications;
create trigger trg_health_certificate_deadline
  before update on public.kitchen_applications
  for each row
  execute function public.set_health_certificate_deadline();

-- Applications approved before this file have no deadline. They are given one
-- from today rather than from their approval date, because a deadline already
-- passed on arrival is not a deadline, it is a punishment for our own gap.
update public.kitchen_applications
   set health_certificate_due_at =
         now() + make_interval(days => public.kitchen_health_certificate_days())
 where status = 'approved'
   and health_certificate_due_at is null;
