-- Manual wallet payments: Vodafone Cash / Etisalat Cash transfers with a screenshot,
-- reviewed by an admin before any balance moves. Also stores the wallet number each
-- user wants rewards and withdrawals sent to, and the daily/monthly report RPC.
--
-- No payment gateway and no card data: the platform number is shown in the app, the
-- user transfers manually, uploads the receipt and waits for approval.

-- ---------- payout wallet on the profile ----------
alter table public.users add column if not exists payout_method text;
alter table public.users add column if not exists payout_number text;

-- ---------- admin-managed transfer numbers ----------
insert into public.app_settings (key, value)
values (
  'payments',
  jsonb_build_object(
    'vodafone_number', '01012345678',
    'etisalat_number', '01112345678',
    'min_topup', 50,
    'min_withdrawal', 100,
    'enabled', jsonb_build_array('vodafone_cash', 'etisalat_cash')
  )
)
on conflict (key) do nothing;

-- ---------- request tables ----------
do $$ begin
  create type payment_request_status as enum ('pending', 'approved', 'rejected');
exception when duplicate_object then null; end $$;

create table if not exists public.topup_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  provider text not null check (provider in ('vodafone_cash', 'etisalat_cash')),
  amount numeric(12,2) not null check (amount > 0),
  sender_number text not null,
  proof_url text not null,
  status payment_request_status not null default 'pending',
  review_note text,
  reviewed_by uuid references public.users (id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists topup_requests_status_idx on public.topup_requests (status, created_at desc);
create index if not exists topup_requests_user_idx on public.topup_requests (user_id, created_at desc);

create table if not exists public.withdrawal_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  provider text not null check (provider in ('vodafone_cash', 'etisalat_cash')),
  account_number text not null,
  amount numeric(12,2) not null check (amount > 0),
  status payment_request_status not null default 'pending',
  review_note text,
  reviewed_by uuid references public.users (id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists withdrawal_requests_status_idx on public.withdrawal_requests (status, created_at desc);
create index if not exists withdrawal_requests_user_idx on public.withdrawal_requests (user_id, created_at desc);

alter table public.topup_requests enable row level security;
alter table public.withdrawal_requests enable row level security;

drop policy if exists "own topup requests" on public.topup_requests;
create policy "own topup requests" on public.topup_requests
  for select using (user_id = auth.uid() or is_admin());

drop policy if exists "users create own topup" on public.topup_requests;
create policy "users create own topup" on public.topup_requests
  for insert to authenticated
  with check (user_id = auth.uid() and status = 'pending' and reviewed_by is null);

drop policy if exists "admins review topups" on public.topup_requests;
create policy "admins review topups" on public.topup_requests
  for update using (is_admin()) with check (is_admin());

drop policy if exists "own withdrawal requests" on public.withdrawal_requests;
create policy "own withdrawal requests" on public.withdrawal_requests
  for select using (user_id = auth.uid() or is_admin());

drop policy if exists "users create own withdrawal" on public.withdrawal_requests;
create policy "users create own withdrawal" on public.withdrawal_requests
  for insert to authenticated
  with check (user_id = auth.uid() and status = 'pending' and reviewed_by is null);

drop policy if exists "admins review withdrawals" on public.withdrawal_requests;
create policy "admins review withdrawals" on public.withdrawal_requests
  for update using (is_admin()) with check (is_admin());

-- ---------- proof screenshots ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('payment-proofs', 'payment-proofs', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

drop policy if exists "user uploads payment proof" on storage.objects;
create policy "user uploads payment proof" on storage.objects for insert to authenticated
with check (bucket_id = 'payment-proofs' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "owner or admin reads payment proof" on storage.objects;
create policy "owner or admin reads payment proof" on storage.objects for select to authenticated
using (
  bucket_id = 'payment-proofs'
  and ((storage.foldername(name))[1] = auth.uid()::text or is_admin())
);

-- ---------- admin review: the only place a balance moves ----------
create or replace function public.approve_topup(p_id uuid, p_note text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_row topup_requests;
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  select * into v_row from topup_requests where id = p_id for update;
  if not found then
    raise exception 'not_found';
  end if;
  if v_row.status <> 'pending' then
    raise exception 'already_reviewed';
  end if;
  insert into wallets (user_id, balance) values (v_row.user_id, 0)
  on conflict (user_id) do nothing;
  update wallets
     set balance = balance + v_row.amount, updated_at = now()
   where user_id = v_row.user_id;
  insert into transactions (user_id, type, amount, status, note)
  values (
    v_row.user_id,
    'topup',
    v_row.amount,
    'completed',
    coalesce(p_note, 'إيداع محفظة كاش — ' || v_row.provider || ' — ' || v_row.sender_number)
  );
  update topup_requests
     set status = 'approved', review_note = p_note, reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_id;
end $$;

create or replace function public.reject_topup(p_id uuid, p_note text default null)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  update topup_requests
     set status = 'rejected', review_note = p_note, reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_id and status = 'pending';
  if not found then
    raise exception 'not_found_or_reviewed';
  end if;
end $$;

create or replace function public.approve_withdrawal(p_id uuid, p_note text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_row withdrawal_requests;
  v_balance numeric;
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  select * into v_row from withdrawal_requests where id = p_id for update;
  if not found then
    raise exception 'not_found';
  end if;
  if v_row.status <> 'pending' then
    raise exception 'already_reviewed';
  end if;
  select balance into v_balance from wallets where user_id = v_row.user_id for update;
  if coalesce(v_balance, 0) < v_row.amount then
    raise exception 'insufficient_balance';
  end if;
  update wallets
     set balance = balance - v_row.amount, updated_at = now()
   where user_id = v_row.user_id;
  insert into transactions (user_id, type, amount, status, note)
  values (
    v_row.user_id,
    'withdraw',
    -v_row.amount,
    'completed',
    coalesce(p_note, 'سحب إلى محفظة كاش — ' || v_row.provider || ' — ' || v_row.account_number)
  );
  update withdrawal_requests
     set status = 'approved', review_note = p_note, reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_id;
end $$;

create or replace function public.reject_withdrawal(p_id uuid, p_note text default null)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  update withdrawal_requests
     set status = 'rejected', review_note = p_note, reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_id and status = 'pending';
  if not found then
    raise exception 'not_found_or_reviewed';
  end if;
end $$;

-- ---------- wallet report (daily rows for the app) ----------
create or replace function public.wallet_report(
  p_user uuid,
  p_from timestamptz,
  p_to timestamptz
)
returns table (
  day date,
  trips bigint,
  distance_km numeric,
  gross numeric,
  commission numeric,
  top_ups numeric,
  withdrawals numeric
)
language sql stable security definer set search_path = public as $$
  with days as (
    select generate_series(p_from::date, p_to::date, interval '1 day')::date as d
  ),
  trip_days as (
    select t.completed_at::date as d,
           count(*)::bigint as trips,
           coalesce(sum(t.distance_km), 0) as km,
           coalesce(sum(t.final_price), 0) as gross,
           coalesce(sum(t.commission_amount), 0) as commission
      from trips t
     where t.captain_id = p_user
       and (p_user = auth.uid() or is_admin())
       and t.completed_at is not null
       and t.completed_at >= p_from
       and t.completed_at < p_to + interval '1 day'
     group by 1
  ),
  tx_days as (
    select x.created_at::date as d,
           coalesce(sum(case when x.type in ('topup', 'refund') then x.amount
                             when x.type = 'adjustment' and x.amount > 0 then x.amount
                             else 0 end), 0) as top_ups,
           coalesce(sum(case when x.type = 'withdraw' then abs(x.amount)
                             when x.type = 'adjustment' and x.amount < 0 then abs(x.amount)
                             else 0 end), 0) as withdrawals
      from transactions x
     where x.user_id = p_user
       and (p_user = auth.uid() or is_admin())
       and x.created_at >= p_from
       and x.created_at < p_to + interval '1 day'
     group by 1
  )
  select days.d,
         coalesce(t.trips, 0),
         coalesce(t.km, 0),
         coalesce(t.gross, 0),
         coalesce(t.commission, 0),
         coalesce(x.top_ups, 0),
         coalesce(x.withdrawals, 0)
    from days
    left join trip_days t on t.d = days.d
    left join tx_days x on x.d = days.d
   where coalesce(t.trips, 0) > 0
      or coalesce(x.top_ups, 0) > 0
      or coalesce(x.withdrawals, 0) > 0
   order by days.d desc;
$$;

grant execute on function public.approve_topup(uuid, text) to authenticated;
grant execute on function public.reject_topup(uuid, text) to authenticated;
grant execute on function public.approve_withdrawal(uuid, text) to authenticated;
grant execute on function public.reject_withdrawal(uuid, text) to authenticated;
grant execute on function public.wallet_report(uuid, timestamptz, timestamptz) to authenticated;
