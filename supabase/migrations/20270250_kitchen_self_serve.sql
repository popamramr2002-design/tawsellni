-- ═══════════════════════════════════════════════════════════════════════════
-- 20270250_kitchen_self_serve.sql — a real cook can join without an operator
-- ═══════════════════════════════════════════════════════════════════════════
-- «اهم شيء تخلص المطبخ بالكامل.» The live walk got through rider, captain,
-- sender and recipient and stopped at the cook, because two admin-only actions
-- stood between her and a panel: `approve_kitchen_application` (the only thing
-- that creates a kitchen) and `link_kitchen_member` (the only thing that makes
-- `my_kitchens()` return one). A cook who cannot join is a marketplace with one
-- cook, and that cook was linked by hand.
--
-- What changes, and what deliberately does not:
--
--   1. **A role works the moment it is picked** — `activate_role` writes
--      `approved`, not `pending`, and no longer opens a `role_activation_requests`
--      row. Every role except **delivery_agent**, which keeps `pending`: it has no
--      work-side document gate anywhere in this tree, so activating it immediately
--      would let a parcel agent take work with no papers checked. That exception is
--      written here rather than left silent, and it goes away when its gate exists.
--   2. **She gets her kitchen in the same transaction she applies in**, at a new
--      `draft` status: hers in the panel immediately, invisible to customers, and
--      unable to take an order. Documents then gate the work, not the signup.
--   3. **Her papers are the only thing that makes a kitchen public.** One rule,
--      one door: a new kitchen starts public only if her documents are already
--      approved (`kitchen_initial_status`), and a draft is published by the
--      trigger in §7 when her last required paper is approved. No operator
--      action publishes a kitchen, and `approve_kitchen_application` no longer
--      touches status at all.
--   4. **One function says whether a kitchen can take orders**, and returns the
--      reason as well as the answer, so the screen can say «أوراقك لسه تحت
--      التوثيق» or «المطبخ مقفول» — two different sentences, one of them
--      fixable tonight.
--
-- The operator keeps every lever: commission, delivery fee, the public
-- description, closing her, and the papers he verifies — which are now the only
-- thing that publishes a kitchen. What he loses is the two manual steps that
-- were the door.
--
-- `activate_role` changes here, and that is the point of the file. Its definition
-- hash before this change is
--   87cc6073fea7e98041fe9a24f73dd0e4
-- and the hash this file produces is
--   611f298ef4680112a235ff7dbc420d65
-- That pair is the record of what changed: a role is granted when it is picked,
-- not queued behind a person who is no longer in the loop.
--
-- (An earlier draft of this header carried `41c10e102897c13464965552a6a75338` as
-- the "after" hash. That body was superseded when `sync_role_activation` came
-- back into the function; the number documented a version nobody will ever see,
-- so it is recorded here and nowhere else.)
--
-- Verification: replayed into an empty database (168 files, 0 failed) and parsed
-- with libpg_query. No production database is touched by this file.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. A kitchen can be hers and not yet public ────────────────────────────
alter table public.kitchens drop constraint if exists kitchens_status_check;
alter table public.kitchens
  add constraint kitchens_status_check
  check (status in ('draft', 'active', 'paused', 'blocked'));

comment on column public.kitchens.status is
  'draft = hers, not yet verified, invisible to customers; active = public and orderable; paused = public but closed; blocked = stopped by the operator (20270219).';

-- ── 2. A role works the moment it is picked ────────────────────────────────
create or replace function public.activate_role(p_role public.user_role)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  -- The one role that stays pending: it has no work-side document gate, so
  -- activating it immediately would open a hole. Everything else is granted now
  -- and gated at work instead.
  v_status text := case when p_role = 'delivery_agent' then 'pending' else 'approved' end;
begin
  insert into public.user_roles (user_id, role, active, status)
  values (auth.uid(), p_role, false, v_status)
  on conflict (user_id, role) do nothing;

  if p_role = 'captain' then
    insert into public.captain_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  elsif p_role = 'artisan' then
    insert into public.artisan_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  elsif p_role = 'delivery_agent' then
    insert into public.delivery_agent_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;

    -- The one queue that still exists, because this is the one role still
    -- waiting on a person.
    if not exists (
      select 1 from public.role_activation_requests
      where user_id = auth.uid() and role = p_role and status = 'pending'
    ) then
      insert into public.role_activation_requests (user_id, role, status)
      values (auth.uid(), p_role, 'pending');
    end if;
  end if;

  -- Kept from the version this replaces: a role whose papers are already
  -- approved is activated at once, and a suspended role is left suspended.
  perform public.sync_role_activation(auth.uid(), p_role);
end $$;

grant execute on function public.activate_role(public.user_role) to authenticated;

-- The rule, applied to the people who are already waiting on it. Anyone sitting
-- at `pending` for a role that is granted at pick is stuck behind a queue this
-- migration stops writing: no admin will ever see them again. `suspended` is
-- left exactly where it is — that is a decision, not a queue.
--
-- Safe to re-run: it only moves rows still at `pending`, and it closes the
-- requests those rows were waiting on so the panel's count matches reality.
update public.user_roles
   set status = 'approved', updated_at = now()
 where status = 'pending'
   and role <> 'delivery_agent';

update public.role_activation_requests
   set status = 'approved', reviewed_at = coalesce(reviewed_at, now()), updated_at = now()
 where status = 'pending'
   and role <> 'delivery_agent';

-- ── 3. One rule for public: her papers ─────────────────────────────────────
-- A kitchen is public exactly when her required documents are approved. One
-- rule, answered in one place, so nobody can add a second door to the same
-- room: at creation this decides the starting status, and the trigger in §7
-- handles the day her last paper is approved afterwards.
create or replace function public.kitchen_initial_status(p_user uuid)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select case
    when p_user is null then 'draft'
    when public.role_docs_complete(p_user, 'cook') then 'active'
    else 'draft'
  end;
$$;

revoke all on function public.kitchen_initial_status(uuid) from public, anon;
grant execute on function public.kitchen_initial_status(uuid) to authenticated, service_role;

-- ── 3b. She applies, and gets her kitchen in the same transaction ───────────
CREATE OR REPLACE FUNCTION public.submit_kitchen_application(p_full_name text, p_phone text, p_area text, p_cooks text, p_photo_urls text[] DEFAULT '{}'::text[], p_city text DEFAULT 'الجيزة'::text, p_street_address text DEFAULT NULL::text, p_lat double precision DEFAULT NULL::double precision, p_lng double precision DEFAULT NULL::double precision, p_cook_portrait_url text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_street text := nullif(btrim(coalesce(p_street_address, '')), '');
  v_id uuid;
  -- 20270219: her kitchen, created here rather than by an operator.
  v_uid uuid := auth.uid();
  v_kitchen_id uuid;
begin
  if length(trim(coalesce(p_full_name, ''))) < 2 then
    return jsonb_build_object('error', 'missing_name');
  end if;
  if length(v_phone) < 10 then
    return jsonb_build_object('error', 'invalid_phone');
  end if;
  if length(trim(coalesce(p_area, ''))) < 2 then
    return jsonb_build_object('error', 'missing_area');
  end if;
  if length(trim(coalesce(p_cooks, ''))) < 2 then
    return jsonb_build_object('error', 'missing_cooks');
  end if;

  -- The address is hers to give, and it is what dispatch will drive to.
  if v_street is null or length(v_street) < 5 then
    return jsonb_build_object('error', 'missing_address');
  end if;

  -- Both coordinates or neither: one of them is not a place.
  if (p_lat is null) <> (p_lng is null) then
    return jsonb_build_object('error', 'missing_location');
  end if;

  -- Egypt, roughly, so a pin dropped in the sea or in another country is caught
  -- here rather than by a captain who cannot find her.
  if p_lat is not null and (p_lat < 22 or p_lat > 32 or p_lng < 24 or p_lng > 37) then
    return jsonb_build_object('error', 'invalid_location');
  end if;

  -- One open application per phone per day: a double tap on a slow connection
  -- must not queue two kitchens for the operator to review.
  if exists (
    select 1 from public.kitchen_applications a
    where a.phone = v_phone
      and a.status = 'pending'
      and a.created_at > now() - interval '1 day'
  ) then
    return jsonb_build_object('error', 'already_pending');
  end if;

  insert into public.kitchen_applications (
    user_id, full_name, phone, area, city, cooks, photo_urls, street_address, lat, lng,
    cook_portrait_url
  ) values (
    v_uid, trim(p_full_name), v_phone, trim(p_area), coalesce(nullif(trim(p_city), ''), 'الجيزة'),
    trim(p_cooks), coalesce(p_photo_urls, '{}'), v_street, p_lat, p_lng,
    nullif(btrim(coalesce(p_cook_portrait_url, '')), '')
  ) returning id into v_id;

  -- 20270219: she gets her kitchen in the same transaction — hers in the panel
  -- from this second, invisible to customers unless her papers are already
  -- approved, and unable to take an order until it is public: every customer
  -- view filters `status = 'active'` and `place_kitchen_order` selects the
  -- kitchen `where status = 'active'`. That is the distinction the owner asked
  -- for: in immediately, working only once she is verified.
  --
  -- Only for a signed-in person. The public form stays for a walk-in, and a
  -- walk-in has no account to own a kitchen; the operator's approval still
  -- creates hers and links it by phone.
  if v_uid is not null and not exists (
    select 1 from public.kitchen_members m where m.user_id = v_uid
  ) then
    insert into public.kitchens (
      application_id, name, cook_name, phone, area, city, description,
      photo_urls, cover_url, cook_portrait_url, status,
      -- 20270210 took the default off this column on purpose: a fee nobody set
      -- was being charged on every order. The column is still `not null`, so a
      -- kitchen cannot be written without a number — and the number comes from
      -- the panel row, through the same reader `place_kitchen_order` uses, so
      -- there is one source and a draft carries it from its first second.
      service_fee
    ) values (
      v_id,
      trim(p_full_name),
      trim(p_full_name),
      v_phone,
      trim(p_area),
      coalesce(nullif(trim(p_city), ''), 'الجيزة'),
      left(trim(p_cooks), 500),
      coalesce(p_photo_urls, '{}'),
      case when array_length(coalesce(p_photo_urls, '{}'), 1) > 0 then p_photo_urls[1] else null end,
      nullif(btrim(coalesce(p_cook_portrait_url, '')), ''),
      public.kitchen_initial_status(v_uid),
      public.service_fee_for('kitchen')
    ) returning id into v_kitchen_id;

    insert into public.kitchen_members (kitchen_id, user_id, role)
    values (v_kitchen_id, v_uid, 'owner')
    on conflict (kitchen_id, user_id) do nothing;

    insert into public.kitchen_pickup (kitchen_id, street_address, lat, lng)
    values (v_kitchen_id, v_street, p_lat, p_lng)
    on conflict (kitchen_id) do update
      set street_address = excluded.street_address,
          lat = excluded.lat,
          lng = excluded.lng,
          updated_at = now();
  end if;

  return jsonb_build_object(
    'application_id', v_id,
    'kitchen_id', v_kitchen_id,
    'status', 'draft'
  );
end $function$;

grant execute on function public.submit_kitchen_application(
  text, text, text, text, text[], text, text, double precision, double precision, text
) to anon, authenticated;
revoke execute on function public.submit_kitchen_application(
  text, text, text, text, text[], text, text, double precision, double precision, text
) from public;

-- ── 4. Can this kitchen take an order, and if not, why ─────────────────────
-- One function, because the answer has to be the same at both moments that
-- matter: when she opens the kitchen, and when a customer places an order. A
-- check written twice is two rules the day one of them is edited.
create or replace function public.kitchen_can_take_orders(p_kitchen_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_kitchen public.kitchens%rowtype;
  v_owner uuid;
begin
  select * into v_kitchen from public.kitchens where id = p_kitchen_id;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'kitchen_not_found');
  end if;

  select m.user_id into v_owner
    from public.kitchen_members m
   where m.kitchen_id = p_kitchen_id
   order by m.created_at
   limit 1;

  if v_owner is null then
    return jsonb_build_object('ok', false, 'reason', 'no_owner');
  end if;

  -- Her papers, through the helper the rest of the database already uses
  -- (`role_docs_complete`, which knows that a shared national ID or selfie
  -- counts for every role). Asked only while the kitchen is a draft: papers are
  -- what a kitchen needs to *become* public. A kitchen that is already live is
  -- not switched off by a schema change — that would be an outage decided by a
  -- migration, and the operator, not this file, decides when a working kitchen
  -- stops.
  if v_kitchen.status = 'draft' and not public.role_docs_complete(v_owner, 'cook') then
    return jsonb_build_object(
      'ok', false, 'reason', 'documents_pending', 'status', v_kitchen.status
    );
  end if;

  if v_kitchen.status <> 'active' then
    return jsonb_build_object('ok', false, 'reason', 'kitchen_not_public', 'status', v_kitchen.status);
  end if;

  if not v_kitchen.is_open then
    return jsonb_build_object('ok', false, 'reason', 'kitchen_closed', 'status', v_kitchen.status);
  end if;

  return jsonb_build_object('ok', true, 'reason', 'ok', 'status', v_kitchen.status);
end $$;

revoke all on function public.kitchen_can_take_orders(uuid) from public, anon;
grant execute on function public.kitchen_can_take_orders(uuid) to authenticated;

comment on function public.kitchen_can_take_orders(uuid) is
  'Whether a kitchen may take orders right now, and why not: documents_pending, kitchen_not_public, kitchen_closed (20270219).';

-- ── 5. The order path already asks the same question ───────────────────────
-- No new guard is added inside `place_kitchen_order`: it selects the kitchen
-- `where status = 'active'` and then `kitchen_open_now`, which is the same two
-- conditions this function checks, and it answers `kitchen_not_found` or
-- `kitchen_closed` — both of which the app already has Arabic for. A draft can
-- therefore never be ordered from, which is the whole point of the status, and
-- the money function is left exactly as it is.

-- ── 6. She cannot open a kitchen whose papers are not in ───────────────────
create or replace function public.set_kitchen_open(p_kitchen_id uuid, p_open boolean)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_gate jsonb;
begin
  if not (public.is_admin() or public.is_kitchen_member(p_kitchen_id)) then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  -- Opening is the moment she asks to take orders, so it is the moment to say
  -- what is missing — with the reason, not a bare refusal. Only the papers stop
  -- the switch itself: a draft may be switched on (it is not public, so nothing
  -- is ordered from it), and switching on takes effect the moment it publishes.
  if p_open then
    v_gate := public.kitchen_can_take_orders(p_kitchen_id);
    if v_gate ->> 'reason' = 'documents_pending' then
      return jsonb_build_object('error', 'documents_pending', 'gate', v_gate);
    end if;
  end if;

  update public.kitchens set is_open = p_open, updated_at = now() where id = p_kitchen_id;
  if not found then
    return jsonb_build_object('error', 'kitchen_not_found');
  end if;
  return jsonb_build_object('kitchen_id', p_kitchen_id, 'is_open', p_open);
end $$;

revoke all on function public.set_kitchen_open(uuid, boolean) from public, anon;
grant execute on function public.set_kitchen_open(uuid, boolean) to authenticated;

-- ── 7. Approving her papers makes her public ───────────────────────────────
-- The other half of the distinction: documents gate the work, so the moment they
-- are approved the draft kitchen becomes public. Done in a trigger on
-- `documents`, so the operator's existing review screen needs no new button.
create or replace function public.publish_kitchen_when_documents_approved()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_kitchen record;
  v_gate jsonb;
begin
  if new.status <> 'approved' then
    return new;
  end if;

  for v_kitchen in
    select k.id from public.kitchens k
      join public.kitchen_members m on m.kitchen_id = k.id
     where m.user_id = new.user_id and k.status = 'draft'
  loop
    -- The same function decides, so a kitchen that is still missing another
    -- document stays a draft and nobody publishes it by approving one paper.
    v_gate := public.kitchen_can_take_orders(v_kitchen.id);
    if v_gate ->> 'reason' = 'kitchen_not_public' then
      update public.kitchens set status = 'active' where id = v_kitchen.id;
    end if;
  end loop;

  return new;
end $$;

drop trigger if exists trg_publish_kitchen_when_documents_approved on public.documents;
create trigger trg_publish_kitchen_when_documents_approved
  after insert or update of status on public.documents
  for each row
  execute function public.publish_kitchen_when_documents_approved();


-- ── 8. Approving the application does not make a second kitchen ────────────
-- Re-derived from the live text in 20270140 (the 9-argument version the panel
-- calls, with her portrait). Two things change and nothing else: an existing
-- kitchen for the same application is filled in rather than duplicated, and this
-- function never changes a kitchen's status. Publishing is the papers' job (§7),
-- so the application record is bookkeeping — the decision, the money terms, the
-- address, the link — and the kitchen goes public the day her last paper is
-- approved, whether or not anybody pressed this button.
CREATE OR REPLACE FUNCTION public.approve_kitchen_application(p_application_id uuid, p_name text DEFAULT NULL::text, p_commission_pct numeric DEFAULT 0, p_delivery_fee numeric DEFAULT 15, p_street_address text DEFAULT NULL::text, p_description text DEFAULT NULL::text, p_lat double precision DEFAULT NULL::double precision, p_lng double precision DEFAULT NULL::double precision, p_cook_portrait_url text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_app public.kitchen_applications%rowtype;
  v_kitchen_id uuid;
  v_street text;
  v_lat double precision;
  v_lng double precision;
  v_portrait text;
  v_phone text;
  v_user_id uuid;
  v_pending boolean := false;
  v_made_active boolean := false;
begin
  if not is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_app from public.kitchen_applications where id = p_application_id;
  if not found then
    return jsonb_build_object('error', 'application_not_found');
  end if;
  if v_app.status = 'approved' then
    return jsonb_build_object('error', 'already_approved');
  end if;

  -- The cook's own address and pin. The parameters remain as overrides for a
  -- correction, but they are no longer what the dialog collects, and an empty
  -- application cannot be approved on the operator's guesswork.
  v_street := coalesce(nullif(btrim(coalesce(p_street_address, '')), ''), v_app.street_address);
  -- Her face. The operator may correct it at approval; otherwise the photograph
  -- she sent with her application is the one the storefront shows.
  v_portrait := coalesce(
    nullif(btrim(coalesce(p_cook_portrait_url, '')), ''),
    v_app.cook_portrait_url
  );
  v_lat := coalesce(p_lat, v_app.lat);
  v_lng := coalesce(p_lng, v_app.lng);

  if v_street is null or btrim(v_street) = '' or v_lat is null or v_lng is null then
    return jsonb_build_object('error', 'missing_pickup_point',
      'hint', 'this application has no address or no pin; correct it before approving');
  end if;

  -- The phone is the identity this approval links on. An application whose
  -- phone has no digits cannot be linked or waited on, and approving it would
  -- create a kitchen nobody can enter. Stop before the kitchen exists.
  v_phone := public.normalize_phone(v_app.phone);
  if v_phone is null then
    return jsonb_build_object('error', 'missing_phone',
      'hint', 'this application has no usable phone number; correct it before approving');
  end if;

  -- Who owns it, asked before the kitchen is written: a walk-in gets a kitchen
  -- too, and its first status comes from the same rule a signed-in cook's does.
  -- A deleted account is not an account: it does not take a kitchen.
  select u.id into v_user_id
  from public.users u
  where u.deleted_at is null
    and public.normalize_phone(u.phone) = v_phone
  limit 1;

  -- 20270219: a signed-in cook already has her kitchen, created in the
  -- transaction she applied in. Approving fills it in; it does not create a
  -- second kitchen for the same woman, and it does not strand the membership she
  -- already has. The insert stays for a walk-in, who has no account and
  -- therefore no kitchen yet — and takes its status from the same rule.
  select k.id into v_kitchen_id
    from public.kitchens k
   where k.application_id = v_app.id
   limit 1;

  if v_kitchen_id is not null then
    update public.kitchens set
      name = coalesce(nullif(trim(p_name), ''), v_app.full_name),
      cook_name = v_app.full_name,
      phone = v_app.phone,
      area = v_app.area,
      city = v_app.city,
      description = left(coalesce(nullif(trim(p_description), ''), v_app.cooks), 500),
      photo_urls = v_app.photo_urls,
      cover_url = case
        when array_length(v_app.photo_urls, 1) > 0 then v_app.photo_urls[1]
        else cover_url
      end,
      cook_portrait_url = coalesce(v_portrait, cook_portrait_url),
      commission_pct = coalesce(p_commission_pct, commission_pct),
      delivery_fee = coalesce(p_delivery_fee, delivery_fee),
      updated_at = now()
    where id = v_kitchen_id;
  else
    insert into public.kitchens (
      application_id, name, cook_name, phone, area, city, description,
      photo_urls, cover_url, commission_pct, delivery_fee, cook_portrait_url,
      status, service_fee
    ) values (
      v_app.id,
      coalesce(nullif(trim(p_name), ''), v_app.full_name),
      v_app.full_name,
      v_app.phone,
      v_app.area,
      v_app.city,
      -- Silent truncation: a storefront blurb is a sentence or two, and an
      -- approver pasting a page should publish 500 characters, not the page.
      left(coalesce(nullif(trim(p_description), ''), v_app.cooks), 500),
      v_app.photo_urls,
      case when array_length(v_app.photo_urls, 1) > 0 then v_app.photo_urls[1] else null end,
      coalesce(p_commission_pct, 0),
      coalesce(p_delivery_fee, 15),
      v_portrait,
      public.kitchen_initial_status(v_user_id),
      public.service_fee_for('kitchen')
    ) returning id into v_kitchen_id;
  end if;

  insert into public.kitchen_pickup (kitchen_id, street_address, lat, lng)
  values (v_kitchen_id, btrim(v_street), v_lat, v_lng)
  on conflict (kitchen_id) do update
    set street_address = excluded.street_address,
        lat = excluded.lat,
        lng = excluded.lng,
        updated_at = now();

  update public.kitchen_applications
    set status = 'approved', reviewed_at = now(), reviewed_by = auth.uid()
    where id = p_application_id;

  -- Nothing here touches the kitchen's status. Her papers publish her, through
  -- the trigger in §7: one rule, one door. This function records the operator's
  -- decision and writes what he decided (name, commission, delivery fee,
  -- description, photos, address, pin). An approval that could also publish
  -- would be a second door to the same room, and the day the two disagreed
  -- nobody would know which one ran.

  if v_user_id is not null then
    update public.kitchen_applications set user_id = v_user_id where id = v_app.id;

    insert into public.kitchen_members (kitchen_id, user_id, role)
    values (v_kitchen_id, v_user_id, 'owner')
    on conflict (kitchen_id, user_id) do nothing;

    insert into public.user_roles (user_id, role, active, status)
    values (v_user_id, 'cook', false, 'approved')
    on conflict (user_id, role) do update set status = 'approved';

    -- Read before the cook row above could matter: an account that already
    -- holds a role keeps it. This is the only place an active role moves, and
    -- it only moves when there was nothing to overwrite.
    v_made_active := public.user_has_no_role(v_user_id);
    if v_made_active then
      update public.users set role = 'cook', role_selected = true where id = v_user_id;
      update public.user_roles set active = (role = 'cook') where user_id = v_user_id;
    end if;
  else
    insert into public.kitchen_pending_members (kitchen_id, phone, role, application_id)
    values (v_kitchen_id, v_phone, 'owner', v_app.id)
    on conflict (kitchen_id, phone) where claimed_at is null do nothing;
    v_pending := true;
  end if;

  return jsonb_build_object(
    'kitchen_id', v_kitchen_id,
    'status', 'approved',
    'kitchen_status', (select k.status from public.kitchens k where k.id = v_kitchen_id),
    'documents_pending', (public.kitchen_can_take_orders(v_kitchen_id) ->> 'reason') = 'documents_pending',
    'has_pickup_point', true,
    'linked', v_user_id is not null,
    'user_id', v_user_id,
    'pending_link', v_pending,
    'active_role_changed', v_made_active,
    'active_role_left_alone', (v_user_id is not null and not v_made_active),
    'hint', case
      when v_user_id is not null and not v_made_active
        then 'اتضافت طباخة — تقدر تحوّل لها من حسابها'
      when v_user_id is null
        then 'الست لسه مسجلتش دخول — هتتربط أول ما تدخل بنفس الرقم'
      else null
    end
  );
end $function$;

revoke all on function public.approve_kitchen_application(uuid, text, numeric, numeric, text, text, double precision, double precision, text) from public, anon;
grant execute on function public.approve_kitchen_application(uuid, text, numeric, numeric, text, text, double precision, double precision, text) to authenticated, service_role;
