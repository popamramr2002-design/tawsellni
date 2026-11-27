-- Phase A — Step 3: school transport grows from "one seat request" (0022) into
-- routes, students and invoices.
--
--   school_routes  — a captain's morning/evening line for one school
--   students       — a guardian's children, one row each
--   school_invoices— monthly / quarterly / annual billing per student
-- prices on `schools` are the catalogue values the invoice service reads.

-- ---------- school profile extras ----------
alter table public.schools add column if not exists logo_url text;
alter table public.schools add column if not exists phone text;
alter table public.schools
  add column if not exists monthly_price numeric(10, 2) not null default 0;
alter table public.schools
  add column if not exists quarterly_price numeric(10, 2) not null default 0;
alter table public.schools
  add column if not exists annual_price numeric(10, 2) not null default 0;
alter table public.schools
  add column if not exists sibling_discount_second numeric(5, 2) not null default 10;
alter table public.schools
  add column if not exists sibling_discount_third numeric(5, 2) not null default 15;
alter table public.schools
  add column if not exists registration_fee numeric(10, 2) not null default 0;

-- ---------- routes ----------
create table if not exists public.school_routes (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id) on delete cascade,
  name text not null,
  direction text not null default 'both'
    check (direction in ('morning', 'evening', 'both')),
  days smallint[] not null default '{0,1,2,3,4}'
    check (array_length(days, 1) between 1 and 7),
  departure_time text not null default '07:00',
  return_time text,
  captain_id uuid references public.users (id) on delete set null,
  vehicle text not null default 'van' check (vehicle in ('van', 'sedan')),
  seats int not null default 4 check (seats >= 0),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists school_routes_school_idx
  on public.school_routes (school_id, active);
create index if not exists school_routes_captain_idx
  on public.school_routes (captain_id);

drop trigger if exists school_routes_updated_at on public.school_routes;
create trigger school_routes_updated_at
  before update on public.school_routes
  for each row execute function set_updated_at();

-- ---------- students ----------
create table if not exists public.students (
  id uuid primary key default gen_random_uuid(),
  guardian_id uuid not null references public.users (id) on delete cascade,
  school_id uuid not null references public.schools (id) on delete restrict,
  route_id uuid references public.school_routes (id) on delete set null,
  name text not null,
  grade text not null,
  birth_date date,
  gender text check (gender in ('male', 'female')),
  photo_url text,
  notes text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists students_guardian_idx
  on public.students (guardian_id, active);
create index if not exists students_school_idx
  on public.students (school_id, active);

drop trigger if exists students_updated_at on public.students;
create trigger students_updated_at
  before update on public.students
  for each row execute function set_updated_at();

-- ---------- invoices ----------
create table if not exists public.school_invoices (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id) on delete cascade,
  guardian_id uuid not null references public.users (id) on delete cascade,
  school_id uuid not null references public.schools (id) on delete restrict,
  period text not null default 'monthly'
    check (period in ('monthly', 'quarterly', 'annual')),
  amount numeric(10, 2) not null default 0 check (amount >= 0),
  discount numeric(10, 2) not null default 0 check (discount >= 0),
  total numeric(10, 2) not null default 0 check (total >= 0),
  status text not null default 'pending'
    check (status in ('pending', 'paid', 'overdue', 'cancelled', 'refunded')),
  due_date date not null default current_date,
  paid_at timestamptz,
  payment_method text not null default 'cash',
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists school_invoices_guardian_idx
  on public.school_invoices (guardian_id, status, due_date);
create index if not exists school_invoices_student_idx
  on public.school_invoices (student_id, created_at desc);

-- ---------- RLS: parent sees their children, admin everything, captain the assigned ----------
alter table public.school_routes enable row level security;
alter table public.students enable row level security;
alter table public.school_invoices enable row level security;

drop policy if exists "routes readable by signed in users" on public.school_routes;
create policy "routes readable by signed in users" on public.school_routes
  for select to authenticated
  using (active = true or captain_id = auth.uid() or is_admin());

drop policy if exists "captains manage their routes" on public.school_routes;
create policy "captains manage their routes" on public.school_routes
  for update to authenticated
  using (captain_id = auth.uid() or is_admin())
  with check (captain_id = auth.uid() or is_admin());

drop policy if exists "admins manage routes" on public.school_routes;
create policy "admins manage routes" on public.school_routes
  for all using (is_admin()) with check (is_admin());

drop policy if exists "guardians read their students" on public.students;
create policy "guardians read their students" on public.students
  for select to authenticated
  using (
    guardian_id = auth.uid()
    or is_admin()
    or exists (
      select 1 from public.school_routes r
       where r.school_id = students.school_id and r.captain_id = auth.uid()
    )
  );

drop policy if exists "guardians create their students" on public.students;
create policy "guardians create their students" on public.students
  for insert to authenticated with check (guardian_id = auth.uid());

drop policy if exists "guardians update their students" on public.students;
create policy "guardians update their students" on public.students
  for update to authenticated
  using (guardian_id = auth.uid() or is_admin())
  with check (guardian_id = auth.uid() or is_admin());

drop policy if exists "guardians read their invoices" on public.school_invoices;
create policy "guardians read their invoices" on public.school_invoices
  for select to authenticated
  using (guardian_id = auth.uid() or is_admin());

drop policy if exists "admins manage invoices" on public.school_invoices;
create policy "admins manage invoices" on public.school_invoices
  for all using (is_admin()) with check (is_admin());
