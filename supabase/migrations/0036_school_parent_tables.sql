-- ═══════════════════════════════════════════════════════════════════════════
-- 0036_school_parent_tables.sql — Step 9: parent screens, absence and the run
-- ═══════════════════════════════════════════════════════════════════════════
-- 0027 created `students`, `school_routes` and `school_invoices` for the
-- booking flow. Step 9 adds what the parent and captain screens actually read:
--
--   students            + medical, pickup point, emergency contacts and `line_id`
--   school_subscriptions + matron contact (the adult the guardian calls)
--   absence_reports     one notice per child per day, replaceable
--   school_attendance   the captain's marks for today's run
--   parent_messages     the guardian ↔ matron thread of one line
--
-- Why `students.line_id` and not `route_id`: a guardian buys a seat on a
-- `school_subscriptions` row, and that row already carries the school, the
-- schedule, the price and the captain. `route_id` (0027) stays for the
-- admin-managed `school_routes`, which is a different, reusable timetable.
--
-- Idempotent: every column is `if not exists`, every table `if not exists`,
-- policies are dropped before they are recreated, and the unique keys the
-- client upserts on are declared explicitly.
--
-- ⚠️ Not applied to the project yet: see DEBT-014 / DEBT-018.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── students: the fields the registration screen collects ──────────────────
alter table public.students add column if not exists blood_type text;
alter table public.students add column if not exists medical_notes text;
alter table public.students add column if not exists pickup_address text not null default '';
alter table public.students add column if not exists pickup_lat double precision not null default 0;
alter table public.students add column if not exists pickup_lng double precision not null default 0;
alter table public.students add column if not exists entrance_photo_url text;
alter table public.students
  add column if not exists emergency_contacts jsonb not null default '[]'::jsonb;
alter table public.students
  add column if not exists line_id uuid references public.school_subscriptions (id) on delete set null;

-- ── the line's matron, so the guardian has someone to call ──────────────────
alter table public.school_subscriptions add column if not exists matron_name text;
alter table public.school_subscriptions add column if not exists matron_phone text;
alter table public.school_subscriptions add column if not exists captain_phone text;
alter table public.school_routes add column if not exists matron_name text;
alter table public.school_routes add column if not exists matron_phone text;

-- ── absence notices ────────────────────────────────────────────────────────
create table if not exists public.absence_reports (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id) on delete cascade,
  guardian_id uuid not null references public.users (id) on delete cascade,
  date date not null,
  reason text not null default 'sick'
    check (reason in ('sick', 'travel', 'emergency', 'other')),
  notes text,
  notify_school boolean not null default true,
  notify_matron boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (student_id, date)
);

-- ── the captain's attendance marks ─────────────────────────────────────────
create table if not exists public.school_attendance (
  id uuid primary key default gen_random_uuid(),
  line_id uuid not null references public.school_subscriptions (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  date date not null,
  status text not null default 'pending'
    check (status in ('pending', 'picked_up', 'dropped_off', 'absent')),
  marked_by uuid references public.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (student_id, date)
);

-- ── the guardian ↔ matron thread ───────────────────────────────────────────
create table if not exists public.parent_messages (
  id uuid primary key default gen_random_uuid(),
  line_id uuid not null references public.school_subscriptions (id) on delete cascade,
  sender_id uuid not null references public.users (id) on delete cascade,
  sender_name text not null default '',
  body text not null check (length(btrim(body)) > 0),
  created_at timestamptz not null default now()
);

-- ── updated_at triggers (set_updated_at comes from 0001) ───────────────────
drop trigger if exists absence_reports_updated_at on public.absence_reports;
create trigger absence_reports_updated_at
  before update on public.absence_reports
  for each row execute function set_updated_at();

drop trigger if exists school_attendance_updated_at on public.school_attendance;
create trigger school_attendance_updated_at
  before update on public.school_attendance
  for each row execute function set_updated_at();

-- ── Indexes ────────────────────────────────────────────────────────────────
-- Same convention as 0034: every index has a query behind it and a comment.

-- INDEX: idx_absence_reports_student_date
-- Table: public.absence_reports
-- Columns: student_id, date desc
-- Type: Composite B-tree
-- Reason: the absence screen checks the selected day for one child and the
--         dashboard lists the latest notices (AbsenceReportScreen, ParentDashboard).
-- Source: lib/features/school/presentation/absence_report_screen.dart
-- Priority: IMPORTANT
-- Impact: MEDIUM
create index if not exists idx_absence_reports_student_date
  on public.absence_reports (student_id, date desc);

-- INDEX: idx_school_attendance_line_date
-- Table: public.school_attendance
-- Columns: line_id, date
-- Type: Composite B-tree
-- Reason: the captain run reads today's marks for one line in a single query
--         (SchoolRepository.captainRun), and the guardian reads one child's day.
-- Source: lib/features/school/data/school_repository.dart
-- Priority: IMPORTANT
-- Impact: MEDIUM
create index if not exists idx_school_attendance_line_date
  on public.school_attendance (line_id, date);

-- INDEX: idx_parent_messages_line_created
-- Table: public.parent_messages
-- Columns: line_id, created_at
-- Type: Composite B-tree
-- Reason: the chat always loads one line's thread in time order.
-- Source: lib/features/school/data/school_repository.dart (messages)
-- Priority: IMPORTANT
-- Impact: MEDIUM
create index if not exists idx_parent_messages_line_created
  on public.parent_messages (line_id, created_at);

-- INDEX: idx_students_line_active
-- Table: public.students
-- Columns: line_id
-- Type: Partial B-tree
-- Reason: the captain's run list filters students by line and `active`.
-- Source: lib/features/school/data/school_repository.dart (captainRun)
-- Priority: IMPORTANT
-- Impact: MEDIUM
create index if not exists idx_students_line_active
  on public.students (line_id)
  where active;

-- ── RLS ────────────────────────────────────────────────────────────────────
alter table public.absence_reports enable row level security;
alter table public.school_attendance enable row level security;
alter table public.parent_messages enable row level security;

drop policy if exists absence_reports_guardian on public.absence_reports;
create policy absence_reports_guardian on public.absence_reports
  for all to authenticated
  using (guardian_id = auth.uid() or is_admin())
  with check (guardian_id = auth.uid() or is_admin());

drop policy if exists school_attendance_read on public.school_attendance;
create policy school_attendance_read on public.school_attendance
  for select to authenticated
  using (
    is_admin()
    or exists (
      select 1 from public.students s
       where s.id = school_attendance.student_id and s.guardian_id = auth.uid()
    )
    or exists (
      select 1 from public.school_subscriptions l
       where l.id = school_attendance.line_id and l.captain_id = auth.uid()
    )
  );

drop policy if exists school_attendance_write on public.school_attendance;
create policy school_attendance_write on public.school_attendance
  for all to authenticated
  using (
    is_admin()
    or exists (
      select 1 from public.school_subscriptions l
       where l.id = school_attendance.line_id and l.captain_id = auth.uid()
    )
  )
  with check (
    is_admin()
    or exists (
      select 1 from public.school_subscriptions l
       where l.id = school_attendance.line_id and l.captain_id = auth.uid()
    )
  );

drop policy if exists parent_messages_parties on public.parent_messages;
create policy parent_messages_parties on public.parent_messages
  for select to authenticated
  using (
    is_admin()
    or exists (
      select 1 from public.students s
       where s.line_id = parent_messages.line_id and s.guardian_id = auth.uid()
    )
    or exists (
      select 1 from public.school_subscriptions l
       where l.id = parent_messages.line_id and l.captain_id = auth.uid()
    )
  );

drop policy if exists parent_messages_insert on public.parent_messages;
create policy parent_messages_insert on public.parent_messages
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and (
      exists (
        select 1 from public.students s
         where s.line_id = parent_messages.line_id and s.guardian_id = auth.uid()
      )
      or exists (
        select 1 from public.school_subscriptions l
         where l.id = parent_messages.line_id and l.captain_id = auth.uid()
      )
    )
  );

-- ── Paying one invoice ─────────────────────────────────────────────────────
-- The client never sends an amount: the function stamps the row it already
-- owns. It does not move wallet money yet (DEBT-018) — a school invoice paid
-- from the wallet still needs a ledger entry in Phase 12.
create or replace function public.pay_school_invoice(p_invoice uuid, p_method text)
returns public.school_invoices
language plpgsql
security definer
set search_path = public
as $$
declare
  paid public.school_invoices;
begin
  update public.school_invoices
     set status = 'paid',
         paid_at = now(),
         payment_method = coalesce(nullif(btrim(p_method), ''), 'cash')
   where id = p_invoice
     and guardian_id = auth.uid()
     and status <> 'paid'
  returning * into paid;

  if paid.id is null then
    raise exception 'invoice_not_payable' using errcode = 'P0001';
  end if;

  return paid;
end;
$$;

revoke all on function public.pay_school_invoice(uuid, text) from public;
grant execute on function public.pay_school_invoice(uuid, text) to authenticated;

-- ── Verification ───────────────────────────────────────────────────────────
-- Run after applying: expect 3 tables with RLS on, the four idx_* indexes, and
-- the new columns on students / school_subscriptions.
--
-- select tablename, rowsecurity from pg_tables
--  where schemaname = 'public'
--    and tablename in ('students', 'absence_reports', 'school_attendance',
--                      'parent_messages', 'school_subscriptions');
--
-- select indexname from pg_indexes
--  where schemaname = 'public' and indexname like 'idx_%'
--    and indexname in ('idx_absence_reports_student_date',
--                      'idx_school_attendance_line_date',
--                      'idx_parent_messages_line_created',
--                      'idx_students_line_active')
--  order by 1;
--
-- select column_name from information_schema.columns
--  where table_schema = 'public' and table_name = 'students'
--    and column_name in ('blood_type', 'medical_notes', 'pickup_address',
--                        'pickup_lat', 'pickup_lng', 'emergency_contacts', 'line_id');
