-- ═══════════════════════════════════════════════════════════════════════════
-- 20270123_kitchen_application_address.sql — the cook supplies her own address
-- ═══════════════════════════════════════════════════════════════════════════
-- Found by testing the cook flow, not by reading it. The application form never
-- collected an address or a location, so `approve_kitchen_application` asked the
-- ADMIN to type `p_street_address` — the admin entering data the cook owns and
-- he does not know. And `dispatch_kitchen_order` refuses with
-- `missing_pickup_point` when there are no coordinates, so a kitchen approved
-- without a pin could never receive an order. The failure landed on a cook with
-- food ready and no captain coming.
--
-- READ THIS BEFORE TREATING A REFUSAL AS A BUG:
-- the three new columns are NULLABLE because applications already exist and
-- inventing values for them would be a lie. Approval now REFUSES an application
-- that has no address or no pin, with `missing_pickup_point`. Any existing
-- application without them must be corrected by the operator before it can be
-- approved — the refusal is the intended behaviour, not a regression. The
-- columns are filled from now on by `submit_kitchen_application`, which
-- validates them at submission time.
--
-- The new parameters are defaulted so the current client keeps calling the same
-- RPC without a signature error while it is being updated; an old client that
-- sends no address gets a clean `missing_address` back instead of a 400.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. What the form should have collected all along ───────────────────────
alter table public.kitchen_applications
  add column if not exists street_address text;
alter table public.kitchen_applications
  add column if not exists lat double precision;
alter table public.kitchen_applications
  add column if not exists lng double precision;

comment on column public.kitchen_applications.street_address is
  'The cook''s own address, typed by her on the form. Nullable only because earlier rows predate the column; approval refuses an application without it.';
comment on column public.kitchen_applications.lat is
  'Pickup point for dispatch. Both lat and lng or neither. Approval refuses an application without them.';

-- ── 2. The form validates what it collects ─────────────────────────────────
create or replace function public.submit_kitchen_application(
  p_full_name text,
  p_phone text,
  p_area text,
  p_cooks text,
  p_photo_urls text[] default '{}'::text[],
  p_city text default 'الجيزة'::text,
  p_street_address text default null,
  p_lat double precision default null,
  p_lng double precision default null
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_street text := nullif(btrim(coalesce(p_street_address, '')), '');
  v_id uuid;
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
    full_name, phone, area, city, cooks, photo_urls, street_address, lat, lng
  ) values (
    trim(p_full_name), v_phone, trim(p_area), coalesce(nullif(trim(p_city), ''), 'الجيزة'),
    trim(p_cooks), coalesce(p_photo_urls, '{}'), v_street, p_lat, p_lng
  ) returning id into v_id;

  return jsonb_build_object('application_id', v_id, 'status', 'pending');
end $$;

grant execute on function public.submit_kitchen_application(
  text, text, text, text, text[], text, text, double precision, double precision
) to anon, authenticated;
revoke execute on function public.submit_kitchen_application(
  text, text, text, text, text[], text, text, double precision, double precision
) from public;

-- The six-argument version must go, or a four-argument call is ambiguous:
-- Postgres cannot choose between two overloads whose remaining parameters are
-- all defaulted, and every old client would get "is not unique" instead of a
-- clean answer. Same class as the 5-argument approve function in 20270107.
drop function if exists public.submit_kitchen_application(text, text, text, text, text[], text);

-- ── 3. Approval reads what the cook gave, not what the admin guesses ───────
create or replace function public.approve_kitchen_application(
  p_application_id uuid,
  p_name text default null,
  p_commission_pct numeric default 0,
  p_delivery_fee numeric default 15,
  p_street_address text default null,
  p_description text default null,
  p_lat double precision default null,
  p_lng double precision default null
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_app public.kitchen_applications%rowtype;
  v_kitchen_id uuid;
  v_street text;
  v_lat double precision;
  v_lng double precision;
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
  v_lat := coalesce(p_lat, v_app.lat);
  v_lng := coalesce(p_lng, v_app.lng);

  if v_street is null or btrim(v_street) = '' or v_lat is null or v_lng is null then
    return jsonb_build_object('error', 'missing_pickup_point',
      'hint', 'this application has no address or no pin; correct it before approving');
  end if;

  insert into public.kitchens (
    application_id, name, cook_name, phone, area, city, description,
    photo_urls, cover_url, commission_pct, delivery_fee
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
    coalesce(p_delivery_fee, 15)
  ) returning id into v_kitchen_id;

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

  return jsonb_build_object(
    'kitchen_id', v_kitchen_id,
    'status', 'approved',
    'has_pickup_point', true
  );
end $$;

grant execute on function public.approve_kitchen_application(
  uuid, text, numeric, numeric, text, text, double precision, double precision
) to authenticated;
revoke execute on function public.approve_kitchen_application(
  uuid, text, numeric, numeric, text, text, double precision, double precision
) from public, anon;
