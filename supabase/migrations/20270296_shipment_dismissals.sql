-- A captain must be able to say "not this parcel" and have it stay said.
--
-- `captain_request_dismissals` (20270196) holds this for a request, but a
-- parcel is a `shipments` row: the auction board reads `shipments`, its id is
-- not a request id, and the existing table's foreign key refuses it. Same shape,
-- same rules, one column different.
--
-- A dismissal is per captain and per parcel, and it stops applying the moment
-- the parcel changes: `shipment_updated_at` records the version he said no to,
-- so a parcel the sender edits (new price, new address, new time) is a new offer
-- and comes back to him.

create table if not exists public.shipment_dismissals (
  shipment_id uuid not null references public.shipments (id) on delete cascade,
  captain_id uuid not null references auth.users (id) on delete cascade,
  shipment_updated_at timestamptz not null,
  created_at timestamptz not null default now(),
  primary key (shipment_id, captain_id)
);

comment on table public.shipment_dismissals is
  'One row per (shipment, captain) the captain has put away. The parcel stays live for the sender and every other captain, and the dismissal stops applying when shipments.updated_at moves past shipment_updated_at. Twin of captain_request_dismissals (20270196): same shape, same rule, different subject, because a parcel is a shipments row and that table''s key refuses it. Change one, change the other.';

-- The pair, said from the other side too, so a reader who finds the older table
-- first learns that a second one exists instead of discovering it by accident.
comment on table public.captain_request_dismissals is
  'One row per (request, captain) the captain has dismissed. The request stays live for the rider and every other captain. A dismissal stops applying when requests.updated_at moves past request_updated_at. Twin of shipment_dismissals (20270296): same shape, same rule, different subject. The shared read rule is `stillDismissed` in the app, and a test holds the two together.';

create index if not exists shipment_dismissals_captain_idx
  on public.shipment_dismissals (captain_id, shipment_id);

alter table public.shipment_dismissals enable row level security;

drop policy if exists "shipment dismissals: own rows read" on public.shipment_dismissals;
create policy "shipment dismissals: own rows read" on public.shipment_dismissals
  for select to public
  using (captain_id = auth.uid() or public.is_admin());

drop policy if exists "shipment dismissals: own rows write" on public.shipment_dismissals;
create policy "shipment dismissals: own rows write" on public.shipment_dismissals
  for insert to public
  with check (captain_id = auth.uid());

drop policy if exists "shipment dismissals: own rows delete" on public.shipment_dismissals;
create policy "shipment dismissals: own rows delete" on public.shipment_dismissals
  for delete to public
  using (captain_id = auth.uid());

-- Idempotent: dismissing twice re-stamps the parcel's version instead of failing.
create or replace function public.dismiss_shipment(p_shipment_id uuid)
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

  select s.updated_at into v_updated
    from public.shipments s
   where s.id = p_shipment_id;

  if v_updated is null then
    raise exception 'SHIPMENT_NOT_FOUND';
  end if;

  insert into public.shipment_dismissals (shipment_id, captain_id, shipment_updated_at)
  values (p_shipment_id, auth.uid(), v_updated)
  on conflict (shipment_id, captain_id) do update
     set shipment_updated_at = excluded.shipment_updated_at,
         created_at = now();
end;
$$;

comment on function public.dismiss_shipment(uuid) is
  'Hides one parcel from the calling captain. Touches nothing the sender or another captain can see.';

grant execute on function public.dismiss_shipment(uuid) to authenticated;
