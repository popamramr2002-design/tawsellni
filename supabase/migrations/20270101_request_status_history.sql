-- 20270101: unified order status — add 'failed' and log every transition.
-- Stage 1 / item 1: every request status change is recorded (who/when/from/to).

do $$ begin
  alter type request_status add value if not exists 'failed';
exception when duplicate_object then null; end $$;

create table if not exists public.request_status_history (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.requests(id) on delete cascade,
  from_status request_status,
  to_status request_status not null,
  changed_by uuid references public.users(id),
  reason text,
  created_at timestamptz not null default now()
);
create index if not exists request_status_history_request_idx
  on public.request_status_history (request_id, created_at desc);

alter table public.request_status_history enable row level security;
drop policy if exists request_status_history_read on public.request_status_history;
create policy request_status_history_read on public.request_status_history
  for select using (
    exists (select 1 from public.requests r where r.id = request_id and r.rider_id = auth.uid())
    or exists (select 1 from public.trips t where t.request_id = request_id and t.captain_id = auth.uid())
    or is_admin()
  );

create or replace function public.log_request_status_change()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (tg_op = 'UPDATE' and old.status is distinct from new.status) then
    insert into public.request_status_history (request_id, from_status, to_status, changed_by)
    values (new.id, old.status, new.status, auth.uid());
  end if;
  return new;
end $$;

drop trigger if exists trg_log_request_status on public.requests;
create trigger trg_log_request_status
  after update of status on public.requests
  for each row execute function public.log_request_status_change();
