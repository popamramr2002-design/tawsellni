-- 20270157_kitchen_change_requests.sql
-- A cook can edit her store, but not by writing `kitchens` directly: the table
-- has only the admin write policy, and that is deliberate. Every store edit is
-- proposed, reviewed, and applied by an operator, while the values serving
-- customers stay exactly as they were until the change is approved.
--
-- This mirrors kitchen_applications, which is the approval idiom already in this
-- schema: a status, an admin_note, reviewed_at, reviewed_by, and an approve /
-- reject pair behind is_admin(). A second idiom for the same idea is how two of
-- them end up disagreeing.
--
-- What a cook may propose (validated here, at submit, not dropped silently at
-- approve):
--   into kitchens:      name, description, area, city, cover_url, photo_urls,
--                       cook_portrait_url, cook_name, min_order, prep_minutes
--   into kitchen_pickup: street_address, lat, lng
-- Everything else is refused at submit: phone, delivery_fee, service_fee,
-- commission_pct, status, sort_order. `is_open` never comes through here at all
-- — she opens and closes her own shop with set_kitchen_open and asks nobody.
--
-- ENTRY IS HERS, PUBLICATION IS NOT. Her door and her pin are allow-listed and
-- private: approve writes them into kitchen_pickup, which has no customer
-- policy and is never rendered publicly. They are never written into kitchens,
-- which the storefront reads. If you change this function, keep that split.

create table if not exists public.kitchen_change_requests (
  id uuid primary key default gen_random_uuid(),
  kitchen_id uuid not null references public.kitchens(id) on delete cascade,
  submitted_by uuid not null references public.users(id) on delete cascade,
  payload jsonb not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  admin_note text,
  reviewed_at timestamptz,
  reviewed_by uuid references public.users(id),
  created_at timestamptz not null default now()
);

create index if not exists kitchen_change_requests_kitchen_idx
  on public.kitchen_change_requests (kitchen_id, created_at desc);
-- One pending change per kitchen, enforced by the constraint rather than by a
-- check: two submits that arrive together both pass an `if exists` and both
-- insert, and a double tap on a flaky phone is the normal case. The unique
-- partial index is what makes the rule true; the check below is only the cheap
-- path to the same answer.
create unique index if not exists kitchen_change_requests_one_pending_idx
  on public.kitchen_change_requests (kitchen_id) where status = 'pending';

alter table public.kitchen_change_requests enable row level security;

-- A cook reads her own requests and the operator's note. She does not write the
-- table directly: submit, withdraw, approve and reject are the only doors.
drop policy if exists kitchen_change_requests_read_own on public.kitchen_change_requests;
create policy kitchen_change_requests_read_own on public.kitchen_change_requests
  for select to authenticated
  using (submitted_by = auth.uid() or public.is_admin() or public.is_kitchen_member(kitchen_id));

-- The allow-list, in one place, so submit and approve cannot drift apart.
create or replace function public.kitchen_change_allowed_keys()
returns text[] language sql immutable as $$
  select array[
    'name','description','area','city','cover_url','photo_urls',
    'cook_portrait_url','cook_name','min_order','prep_minutes',
    'street_address','lat','lng'
  ]::text[]
$$;

create or replace function public.submit_kitchen_change(p_kitchen_id uuid, p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_key text;
  v_bad text;
begin
  if auth.uid() is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  if not public.is_kitchen_member(p_kitchen_id) then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    return jsonb_build_object('error', 'invalid_payload');
  end if;
  if p_payload = '{}'::jsonb then
    return jsonb_build_object('error', 'empty_payload');
  end if;

  -- Every key must be on the allow-list. An unknown key is refused here rather
  -- than ignored at approval: a cook who proposes commission_pct should be told
  -- no, not quietly have it dropped.
  for v_key in select jsonb_object_keys(p_payload) loop
    if not (v_key = any (public.kitchen_change_allowed_keys())) then
      return jsonb_build_object('error', 'unknown_key', 'key', v_key);
    end if;
  end loop;

  -- Her identity is never legitimately blank: an empty name renders a kitchen
  -- with no name on the storefront, and coalesce cannot catch it because an
  -- empty string is not null.
  if p_payload ? 'name' and btrim(coalesce(p_payload->>'name','')) = '' then
    return jsonb_build_object('error', 'empty_value', 'key', 'name');
  end if;
  if p_payload ? 'cook_name' and btrim(coalesce(p_payload->>'cook_name','')) = '' then
    return jsonb_build_object('error', 'empty_value', 'key', 'cook_name');
  end if;

  -- A pin that cannot exist is worse than a refused one.
  if p_payload ? 'lat' and (p_payload->>'lat')::double precision not between -90 and 90 then
    return jsonb_build_object('error', 'invalid_coordinates', 'key', 'lat');
  end if;
  if p_payload ? 'lng' and (p_payload->>'lng')::double precision not between -180 and 180 then
    return jsonb_build_object('error', 'invalid_coordinates', 'key', 'lng');
  end if;
  if p_payload ? 'min_order' and (p_payload->>'min_order')::numeric < 0 then
    return jsonb_build_object('error', 'invalid_min_order');
  end if;

  -- Shape checks for the three that are not plain text: photo_urls is a
  -- jsonb array here and a text[] in the column, min_order is numeric and
  -- prep_minutes integer.
  if p_payload ? 'photo_urls' and jsonb_typeof(p_payload->'photo_urls') <> 'array' then
    return jsonb_build_object('error', 'invalid_photo_urls');
  end if;
  if p_payload ? 'min_order' and jsonb_typeof(p_payload->'min_order') <> 'number' then
    return jsonb_build_object('error', 'invalid_min_order');
  end if;
  if p_payload ? 'prep_minutes' and jsonb_typeof(p_payload->'prep_minutes') <> 'number' then
    return jsonb_build_object('error', 'invalid_prep_minutes');
  end if;

  -- One pending change at a time. Mirrors the already_pending code the cook
  -- application returns, because the client branches on the same string.
  -- Deliberately WITHOUT the application's one-day window: an application that
  -- is refused can be resubmitted tomorrow, but a store edit that the cook
  -- cannot withdraw and the operator has not seen should block, not expire.
  -- Do not copy the window back in for the sake of consistency.
  if exists (select 1 from public.kitchen_change_requests
              where kitchen_id = p_kitchen_id and status = 'pending') then
    return jsonb_build_object('error', 'already_pending');
  end if;

  begin
    insert into public.kitchen_change_requests (kitchen_id, submitted_by, payload)
    values (p_kitchen_id, auth.uid(), p_payload);
  exception when unique_violation then
    -- Lost the race against a submit that landed a moment earlier. The client
    -- sees the same string it would have seen from the check.
    return jsonb_build_object('error', 'already_pending');
  end;

  return jsonb_build_object('ok', true, 'kitchen_id', p_kitchen_id);
end $$;

create or replace function public.withdraw_kitchen_change(p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_req public.kitchen_change_requests%rowtype;
begin
  select * into v_req from public.kitchen_change_requests where id = p_request_id;
  if not found then
    return jsonb_build_object('error', 'request_not_found');
  end if;
  if v_req.submitted_by <> auth.uid() then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  if v_req.status <> 'pending' then
    return jsonb_build_object('error', 'not_pending');
  end if;
  delete from public.kitchen_change_requests where id = p_request_id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.approve_kitchen_change(p_request_id uuid, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_req public.kitchen_change_requests%rowtype;
  v_urls text[];
  v_street text;
begin
  if not public.is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_req from public.kitchen_change_requests where id = p_request_id for update;
  if not found then
    return jsonb_build_object('error', 'request_not_found');
  end if;
  if v_req.status <> 'pending' then
    return jsonb_build_object('error', 'not_pending');
  end if;

  -- Only allow-listed keys are applied, even though submit already refused the
  -- rest. A row written by anything other than submit must not be able to
  -- reach a column through this door.
  -- Validate the pickup precondition BEFORE anything is written. A plpgsql
  -- function that returns early does not undo the statements it already ran,
  -- so a precondition checked after the kitchens update would leave the kitchen
  -- changed and the request pending — the worst of both.
  v_street := nullif(btrim(coalesce(v_req.payload->>'street_address','')), '');
  if (v_req.payload ?| array['street_address','lat','lng'])
     and v_street is null
     and not exists (select 1 from public.kitchen_pickup where kitchen_id = v_req.kitchen_id) then
    return jsonb_build_object('error', 'missing_street_address',
      'hint', 'the first change to her pickup point must include the street');
  end if;

  if v_req.payload ? 'photo_urls' then
    select coalesce(array_agg(value), '{}'::text[]) into v_urls
      from jsonb_array_elements_text(v_req.payload->'photo_urls') as t(value);
  end if;

  update public.kitchens set
    -- nullif(btrim(...)) so nothing that reaches this door can blank a column,
    -- even a row written by something other than submit. description is the
    -- exception: an empty description is a real thing a cook may want.
    name              = coalesce(nullif(btrim(v_req.payload->>'name'), ''), name),
    description       = coalesce(v_req.payload->>'description', description),
    area              = coalesce(nullif(btrim(v_req.payload->>'area'), ''), area),
    city              = coalesce(nullif(btrim(v_req.payload->>'city'), ''), city),
    cover_url         = coalesce(nullif(btrim(v_req.payload->>'cover_url'), ''), cover_url),
    cook_portrait_url = coalesce(nullif(btrim(v_req.payload->>'cook_portrait_url'), ''), cook_portrait_url),
    cook_name         = coalesce(nullif(btrim(v_req.payload->>'cook_name'), ''), cook_name),
    min_order         = coalesce((v_req.payload->>'min_order')::numeric, min_order),
    prep_minutes      = coalesce((v_req.payload->>'prep_minutes')::int, prep_minutes),
    photo_urls        = case when v_req.payload ? 'photo_urls' then v_urls else photo_urls end,
    updated_at        = now()
  where id = v_req.kitchen_id;

  -- Her door and her pin. Never into kitchens, never readable by a customer.
  -- Same table the kitchen approval writes, and the same rule: one pickup row
  -- per kitchen. The branch is an update-or-insert rather than an upsert
  -- because street_address is NOT NULL, and an upsert would insert a null
  -- street when a change carries only a pin.
  if v_req.payload ?| array['street_address','lat','lng'] then
    if exists (select 1 from public.kitchen_pickup where kitchen_id = v_req.kitchen_id) then
      update public.kitchen_pickup set
        street_address = coalesce(v_street, street_address),
        lat            = coalesce((v_req.payload->>'lat')::double precision, lat),
        lng            = coalesce((v_req.payload->>'lng')::double precision, lng),
        updated_at     = now()
      where kitchen_id = v_req.kitchen_id;
    else
      -- street_address is NOT NULL on this table, and the precondition above
      -- guarantees it is present on the first write.
      insert into public.kitchen_pickup (kitchen_id, street_address, lat, lng)
      values (v_req.kitchen_id, v_street,
              (v_req.payload->>'lat')::double precision,
              (v_req.payload->>'lng')::double precision);
    end if;
  end if;

  update public.kitchen_change_requests
     set status = 'approved', admin_note = p_note,
         reviewed_at = now(), reviewed_by = auth.uid()
   where id = p_request_id;

  return jsonb_build_object('ok', true, 'kitchen_id', v_req.kitchen_id);
end $$;

create or replace function public.reject_kitchen_change(p_request_id uuid, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_req public.kitchen_change_requests%rowtype;
begin
  if not public.is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  select * into v_req from public.kitchen_change_requests where id = p_request_id for update;
  if not found then
    return jsonb_build_object('error', 'request_not_found');
  end if;
  if v_req.status <> 'pending' then
    return jsonb_build_object('error', 'not_pending');
  end if;
  -- Nothing is applied on a rejection: the kitchen keeps serving what it served.
  update public.kitchen_change_requests
     set status = 'rejected', admin_note = p_note,
         reviewed_at = now(), reviewed_by = auth.uid()
   where id = p_request_id;
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.submit_kitchen_change(uuid, jsonb) from public, anon;
revoke all on function public.withdraw_kitchen_change(uuid) from public, anon;
revoke all on function public.approve_kitchen_change(uuid, text) from public, anon;
revoke all on function public.reject_kitchen_change(uuid, text) from public, anon;
grant execute on function public.submit_kitchen_change(uuid, jsonb) to authenticated;
grant execute on function public.withdraw_kitchen_change(uuid) to authenticated;
grant execute on function public.approve_kitchen_change(uuid, text) to authenticated;
grant execute on function public.reject_kitchen_change(uuid, text) to authenticated;
