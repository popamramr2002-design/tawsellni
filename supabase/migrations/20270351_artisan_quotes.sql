-- 20270351_artisan_quotes.sql — صنايعي: the artisan quotes, the platform does not compute
--
-- His words, 26 Dec: «سعر صنايعى هو اللى ليحدد قيمة الخدمة». So there is no fare
-- for this service and no `request_fare` is written for it: the customer
-- describes the job, the artisans who can serve it answer with their own price
-- and a note, and accepting one of those answers is what creates the order, at
-- the agreed amount.
--
-- Three tables and two functions, in the order the flow runs:
--   artisan_requests → artisan_quotes → (accept) → artisan_orders
--
-- The commission is read from the panel: `app_settings` key
-- 'commission_craftsman', the row the panel already edits as «عمولة الصنايعي»
-- (seeded at 8 in 20270103, typed percentage, range 0..30). The fallback to
-- company_commission_rate() only keeps the flow working on a database where
-- that row is missing.

create table if not exists public.artisan_requests (
  id uuid primary key default gen_random_uuid(),
  rider_id uuid not null references public.users(id) on delete cascade,
  -- The catalogue row, not the fare row: a quote has no formula behind it, and
  -- the service row is where this service's role name lives.
  service_id uuid not null references public.services(id),
  title text not null,
  description text not null,
  photos text[] not null default '{}',
  address text not null,
  -- The customer's own number: a starting offer, never the order's amount.
  expected_price numeric(10,2) not null default 0 check (expected_price >= 0),
  -- A pin is a later addition; the address he wrote is what the artisan reads
  -- today, so a request without coordinates is a valid request.
  lat double precision,
  lng double precision,
  building text,
  floor text,
  apartment text,
  class_code text,
  status text not null default 'searching'
    check (status in ('searching', 'awarded', 'cancelled', 'expired')),
  accepted_quote_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.artisan_quotes (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.artisan_requests(id) on delete cascade,
  artisan_id uuid not null references public.users(id) on delete cascade,
  amount numeric(10,2) not null check (amount > 0),
  note text,
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'declined', 'withdrawn', 'expired')),
  expires_at timestamptz not null default now() + interval '2 hours',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint artisan_quotes_one_per_artisan unique (request_id, artisan_id)
);

create table if not exists public.artisan_orders (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null unique references public.artisan_requests(id) on delete restrict,
  quote_id uuid not null unique references public.artisan_quotes(id) on delete restrict,
  rider_id uuid not null references public.users(id) on delete cascade,
  artisan_id uuid not null references public.users(id) on delete cascade,
  amount numeric(10,2) not null check (amount > 0),
  commission_pct numeric(5,2) not null default 0,
  commission_amount numeric(10,2) not null default 0,
  net_amount numeric(10,2) not null default 0,
  status text not null default 'confirmed'
    check (status in ('confirmed', 'completed', 'cancelled')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists artisan_requests_open_idx
  on public.artisan_requests (status, created_at desc);
create index if not exists artisan_quotes_request_idx
  on public.artisan_quotes (request_id, status);

alter table public.artisan_requests enable row level security;
alter table public.artisan_quotes enable row level security;
alter table public.artisan_orders enable row level security;

-- The board is for craftsmen. A person who does not hold the request's own role
-- does not see open jobs to quote on, or the board is a list of things they
-- cannot do. The role is read from the request's service row, never typed here.
drop policy if exists "artisan requests: read" on public.artisan_requests;
create policy "artisan requests: read" on public.artisan_requests
  as permissive for select
  using (
    rider_id = auth.uid()
    or is_admin()
    or (
      status = 'searching'
      and exists (
        select 1
          from public.user_roles ur
          join public.services s on s.code::public.user_role = ur.role
         where ur.user_id = auth.uid()
           and ur.status = 'approved'
           and s.id = artisan_requests.service_id
      )
    )
  );

drop policy if exists "artisan requests: own write" on public.artisan_requests;
create policy "artisan requests: own write" on public.artisan_requests
  as permissive for all
  using (rider_id = auth.uid() or is_admin())
  with check (rider_id = auth.uid() or is_admin());

drop policy if exists "artisan quotes: read" on public.artisan_quotes;
create policy "artisan quotes: read" on public.artisan_quotes
  as permissive for select
  using (
    artisan_id = auth.uid()
    or is_admin()
    or exists (
      select 1 from public.artisan_requests r
       where r.id = request_id and r.rider_id = auth.uid()
    )
  );

drop policy if exists "artisan quotes: own write" on public.artisan_quotes;
create policy "artisan quotes: own write" on public.artisan_quotes
  as permissive for all
  using (artisan_id = auth.uid() or is_admin())
  with check (artisan_id = auth.uid() or is_admin());

drop policy if exists "artisan orders: read" on public.artisan_orders;
create policy "artisan orders: read" on public.artisan_orders
  as permissive for select
  using (rider_id = auth.uid() or artisan_id = auth.uid() or is_admin());

-- The panel owns the number: one row, one name, the one the panel already
-- shows. `app_settings.value` for a percentage row is a bare number, so it is
-- read as jsonb -> text -> numeric.
create or replace function public.artisan_commission_pct() returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select nullif(trim(both '"' from value::text), '')::numeric
       from public.app_settings where key = 'commission_craftsman'),
    company_commission_rate()
  );
$$;

-- An artisan answers a request with his own price. Re-quoting before the
-- customer answers replaces his own number rather than adding a second one.
create or replace function public.artisan_quote(
  p_request_id uuid,
  p_amount numeric,
  p_note text default null
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_req public.artisan_requests;
  v_id uuid;
  v_role public.user_role;
begin
  if auth.uid() is null then
    raise exception 'NOT_SIGNED_IN';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'AMOUNT_REQUIRED';
  end if;

  select * into v_req from public.artisan_requests where id = p_request_id;
  if v_req.id is null then
    raise exception 'REQUEST_NOT_FOUND';
  end if;
  if v_req.rider_id = auth.uid() then
    raise exception 'OWN_REQUEST';
  end if;
  if v_req.status <> 'searching' then
    raise exception 'REQUEST_NOT_OPEN';
  end if;

  -- Only a craftsman answers a craftsman job, and only once he is approved and
  -- his papers are complete — the same gate the courier's accept uses. The role
  -- comes from the request's service row: typing the role name here would be
  -- the same defect as typing a price into Dart.
  select s.code::public.user_role into v_role
    from public.services s
   where s.id = v_req.service_id;
  if v_role is null then
    raise exception 'SERVICE_NOT_FOUND';
  end if;
  if not exists (
    select 1 from public.user_roles ur
     where ur.user_id = auth.uid()
       and ur.role = v_role
       and ur.status = 'approved'
  ) then
    raise exception 'ROLE_NOT_APPROVED';
  end if;
  if not public.role_docs_complete(auth.uid(), v_role) then
    raise exception 'DOCUMENTS_INCOMPLETE';
  end if;

  insert into public.artisan_quotes (request_id, artisan_id, amount, note)
  values (p_request_id, auth.uid(), p_amount, p_note)
  on conflict (request_id, artisan_id) do update
     set amount = excluded.amount,
         note = excluded.note,
         status = case when artisan_quotes.status = 'pending'
                       then 'pending' else artisan_quotes.status end,
         expires_at = now() + interval '2 hours',
         updated_at = now()
  returning id into v_id;

  return v_id;
end;
$$;

-- Accepting a quote is the only thing that creates an order, and the order's
-- amount is the accepted quote's amount.
create or replace function public.artisan_accept_quote(p_quote_id uuid)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_quote public.artisan_quotes;
  v_req public.artisan_requests;
  v_pct numeric(5,2);
  v_commission numeric(10,2);
  v_order uuid;
begin
  if auth.uid() is null then
    raise exception 'NOT_SIGNED_IN';
  end if;

  select * into v_quote from public.artisan_quotes where id = p_quote_id for update;
  if v_quote.id is null then
    raise exception 'QUOTE_NOT_FOUND';
  end if;

  select * into v_req from public.artisan_requests
   where id = v_quote.request_id for update;
  if v_req.rider_id <> auth.uid() then
    raise exception 'NOT_YOUR_REQUEST';
  end if;
  if v_req.status = 'awarded' then
    raise exception 'REQUEST_ALREADY_AWARDED';
  end if;
  if v_req.status <> 'searching' then
    raise exception 'REQUEST_NOT_OPEN';
  end if;
  if v_quote.status <> 'pending' then
    raise exception 'QUOTE_NOT_PENDING';
  end if;
  if v_quote.expires_at <= now() then
    update public.artisan_quotes
       set status = 'expired', updated_at = now()
     where id = v_quote.id;
    raise exception 'QUOTE_EXPIRED';
  end if;

  v_pct := public.artisan_commission_pct();
  v_commission := round(v_quote.amount * v_pct / 100.0, 2);

  update public.artisan_quotes
     set status = 'accepted', updated_at = now()
   where id = v_quote.id;

  update public.artisan_quotes
     set status = 'declined', updated_at = now()
   where request_id = v_req.id
     and id <> v_quote.id
     and status = 'pending';

  update public.artisan_requests
     set status = 'awarded', accepted_quote_id = v_quote.id, updated_at = now()
   where id = v_req.id;

  insert into public.artisan_orders (
    request_id, quote_id, rider_id, artisan_id,
    amount, commission_pct, commission_amount, net_amount
  ) values (
    v_req.id, v_quote.id, v_req.rider_id, v_quote.artisan_id,
    v_quote.amount, v_pct, v_commission, v_quote.amount - v_commission
  )
  returning id into v_order;

  return v_order;
end;
$$;

grant all on table public.artisan_requests to anon, authenticated, service_role, postgres;
grant all on table public.artisan_quotes to anon, authenticated, service_role, postgres;
grant all on table public.artisan_orders to anon, authenticated, service_role, postgres;
grant execute on function public.artisan_commission_pct() to anon, authenticated, service_role, postgres;
grant execute on function public.artisan_quote(uuid, numeric, text) to anon, authenticated, service_role, postgres;
grant execute on function public.artisan_accept_quote(uuid) to anon, authenticated, service_role, postgres;
