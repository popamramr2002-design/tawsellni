-- A captain must be able to say "not this one" without losing the request for
-- everyone else.
--
-- Today a request reaches every eligible captain as a broadcast read of
-- `requests`, and there is no per-captain state at all: no offer row exists until
-- someone bids or accepts, so a captain has nothing he can mark. A button that
-- only hid the card on the device would come back on the next poll fifteen
-- seconds later, which is worse than no button: it teaches him the app ignores
-- him.
--
-- This table is that per-captain state. One row means "this captain has seen this
-- request and put it away". The request itself is untouched: it stays live for
-- the customer and visible to every other captain.
create table if not exists public.captain_request_dismissals (
  request_id uuid not null references public.requests (id) on delete cascade,
  captain_id uuid not null references auth.users (id) on delete cascade,
  -- The `requests.updated_at` the captain dismissed. A dismissal is only valid
  -- while the request has not changed since: a request the customer edits (new
  -- price, new destination, new time) is a new offer and comes back to him.
  request_updated_at timestamptz not null,
  created_at timestamptz not null default now(),
  primary key (request_id, captain_id)
);

comment on table public.captain_request_dismissals is
  'One row per (request, captain) the captain has dismissed. The request stays live for the rider and every other captain. A dismissal stops applying when requests.updated_at moves past request_updated_at.';

-- The feed reads this by captain on every poll, so the lookup is indexed by
-- captain first, not by request.
create index if not exists captain_request_dismissals_captain_idx
  on public.captain_request_dismissals (captain_id, request_id);

alter table public.captain_request_dismissals enable row level security;

drop policy if exists "dismissals: own rows read" on public.captain_request_dismissals;
create policy "dismissals: own rows read" on public.captain_request_dismissals
  for select to public
  using (captain_id = auth.uid() or public.is_admin());

drop policy if exists "dismissals: own rows write" on public.captain_request_dismissals;
create policy "dismissals: own rows write" on public.captain_request_dismissals
  for insert to public
  with check (captain_id = auth.uid());

drop policy if exists "dismissals: own rows delete" on public.captain_request_dismissals;
create policy "dismissals: own rows delete" on public.captain_request_dismissals
  for delete to public
  using (captain_id = auth.uid());

-- One function for every gesture that means "hide this from me": the left swipe
-- and the «إخفاء» action are the same intent and must not drift into two.
-- Idempotent: dismissing twice re-stamps the request version instead of failing.
create or replace function public.dismiss_request(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_updated timestamptz;
begin
  if auth.uid() is null then
    raise exception 'NOT_SIGNED_IN';
  end if;

  select r.updated_at into v_updated
    from public.requests r
   where r.id = p_request_id;

  if v_updated is null then
    raise exception 'REQUEST_NOT_FOUND';
  end if;

  insert into public.captain_request_dismissals (request_id, captain_id, request_updated_at)
  values (p_request_id, auth.uid(), v_updated)
  on conflict (request_id, captain_id) do update
     set request_updated_at = excluded.request_updated_at,
         created_at = now();
end;
$$;

comment on function public.dismiss_request(uuid) is
  'Hides one request from the calling captain. Touches nothing the rider or another captain can see.';

grant execute on function public.dismiss_request(uuid) to authenticated;

-- A complaint about a request has to be able to name a request.
--
-- `complaints` already carries the admin queue, the status and the admin reply,
-- and it already names a `trip_id`; a complaint raised before a trip exists (the
-- captain is looking at the offer, not a finished ride) had nowhere to point.
-- Reusing the table keeps one admin queue instead of a second one nobody reads.
alter table public.complaints
  add column if not exists request_id uuid references public.requests (id) on delete set null;

comment on column public.complaints.request_id is
  'The request the complaint is about, when it is raised before a trip exists. The request stays live: a complaint never takes work off the board.';

create index if not exists complaints_request_idx
  on public.complaints (request_id);
