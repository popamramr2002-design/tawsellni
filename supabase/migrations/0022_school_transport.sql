-- School transport: monthly seats that take a student to school in a van or a
-- private car, on fixed weekdays and times. A guardian books a seat, an admin
-- approves it and a verified captain claims the line.
--
-- Pricing lives in the app (lib/features/school/domain/entities/school_models.dart):
--   perDay = (22 + 3 × extra km beyond 5) × sedan factor 1.3 × round-trip 1.8
--   monthly = max(850, perDay × days per week × 4 weeks)
-- The guardian sees the full breakdown before sending the request.

-- ---------- served schools ----------
create table if not exists public.schools (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  area text not null,
  address text not null,
  lat double precision not null,
  lng double precision not null,
  stages jsonb not null default '[]'::jsonb,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create unique index if not exists schools_name_area_key
  on public.schools (lower(name), lower(area));

insert into public.schools (name, area, address, lat, lng, stages) values
  ('مدرسة النيل الدولية', 'المعادي', 'شارع 9، المعادي، القاهرة', 29.9603, 31.2569, '["ابتدائي","إعدادي"]'),
  ('مدرسة المستقبل للغات', 'مدينة نصر', 'عباس العقاد، مدينة نصر، القاهرة', 30.0511, 31.3437, '["حضانة","ابتدائي"]'),
  ('أكاديمية النخبة', 'المهندسين', 'شارع جامعة الدول، المهندسين، الجيزة', 30.0561, 31.2001, '["ابتدائي","إعدادي","ثانوي"]'),
  ('مدارس الأندلس', 'مصر الجديدة', 'شارع الميرغني، مصر الجديدة، القاهرة', 30.0918, 31.3236, '["ابتدائي"]'),
  ('مدرسة النور الابتدائية', 'فيصل', 'شارع الملك فيصل، الجيزة', 30.0079, 31.1763, '["ابتدائي"]'),
  ('مدارس سيتي الدولية', 'التجمع الخامس', 'الحي الأول، التجمع الخامس، القاهرة الجديدة', 30.0074, 31.4803, '["حضانة","ابتدائي","إعدادي"]')
on conflict do nothing;

alter table public.schools enable row level security;

drop policy if exists "schools readable by signed in users" on public.schools;
create policy "schools readable by signed in users" on public.schools
  for select to authenticated using (true);

drop policy if exists "admins manage schools" on public.schools;
create policy "admins manage schools" on public.schools
  for all using (is_admin()) with check (is_admin());

-- ---------- monthly seats ----------
do $$ begin
  create type school_subscription_status as enum ('pending', 'active', 'paused', 'cancelled');
exception when duplicate_object then null; end $$;

create table if not exists public.school_subscriptions (
  id uuid primary key default gen_random_uuid(),
  guardian_id uuid not null references public.users (id) on delete cascade,
  guardian_name text not null,
  guardian_phone text not null,
  child_name text not null,
  child_grade text not null,
  school_id uuid not null references public.schools (id) on delete restrict,
  school_name text not null,
  school_area text not null,
  pickup_address text not null,
  pickup_lat double precision not null,
  pickup_lng double precision not null,
  distance_km numeric(6, 2) not null default 0,
  vehicle text not null check (vehicle in ('van', 'sedan')),
  days smallint[] not null check (array_length(days, 1) between 1 and 6),
  morning_time text not null,
  return_time text,
  round_trip boolean not null default true,
  monthly_price numeric(10, 2) not null check (monthly_price >= 0),
  payment_method text not null default 'cash' check (payment_method in ('cash', 'wallet')),
  starts_on date not null default current_date,
  status school_subscription_status not null default 'pending',
  captain_id uuid references public.users (id) on delete set null,
  captain_name text,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists school_subscriptions_guardian_idx
  on public.school_subscriptions (guardian_id, created_at desc);
create index if not exists school_subscriptions_captain_idx
  on public.school_subscriptions (captain_id, status);
create index if not exists school_subscriptions_open_idx
  on public.school_subscriptions (status, created_at desc)
  where captain_id is null;

alter table public.school_subscriptions enable row level security;

drop policy if exists "guardians and captains read school seats" on public.school_subscriptions;
create policy "guardians and captains read school seats" on public.school_subscriptions
  for select to authenticated
  using (
    guardian_id = auth.uid()
    or captain_id = auth.uid()
    or (captain_id is null and status in ('pending', 'active'))
    or is_admin()
  );

drop policy if exists "guardians create own school seats" on public.school_subscriptions;
create policy "guardians create own school seats" on public.school_subscriptions
  for insert to authenticated
  with check (
    guardian_id = auth.uid()
    and status = 'pending'
    and captain_id is null
  );

drop policy if exists "guardians update own school seats" on public.school_subscriptions;
create policy "guardians update own school seats" on public.school_subscriptions
  for update using (guardian_id = auth.uid()) with check (guardian_id = auth.uid());

drop policy if exists "admins manage school seats" on public.school_subscriptions;
create policy "admins manage school seats" on public.school_subscriptions
  for all using (is_admin()) with check (is_admin());

-- ---------- a captain claims a free line ----------
create or replace function public.accept_school_line(p_line uuid)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_row school_subscriptions;
  v_name text;
begin
  if current_role_of(auth.uid()) <> 'captain' then
    raise exception 'captain_only' using errcode = '42501';
  end if;
  select * into v_row from school_subscriptions where id = p_line for update;
  if not found then
    raise exception 'not_found';
  end if;
  if v_row.captain_id is not null then
    raise exception 'already_taken';
  end if;
  if v_row.status not in ('pending', 'active') then
    raise exception 'line_closed';
  end if;
  select name into v_name from users where id = auth.uid();
  update school_subscriptions
     set captain_id = auth.uid(),
         captain_name = coalesce(v_name, 'كابتن توصّلني'),
         status = 'active',
         updated_at = now()
   where id = p_line;
end $$;

grant execute on function public.accept_school_line(uuid) to authenticated;
