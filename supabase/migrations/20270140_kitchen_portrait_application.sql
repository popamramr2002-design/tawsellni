-- ═══════════════════════════════════════════════════════════════════════════
-- 20270140_kitchen_portrait_application.sql — a column nothing can fill is not
-- a feature
-- ═══════════════════════════════════════════════════════════════════════════
-- 20270139 added `kitchens.cook_portrait_url` so her face could take the
-- cover's place on her page. Nothing could write it: the cook's form has no
-- portrait, the application has no column for one, and the approval only knows
-- the fields it already carried. This migration closes the loop end to end.
--
--   1. `kitchen_applications.cook_portrait_url` — what she sent.
--   2. `submit_kitchen_application` carries it. A blank string is stored as
--      null, so "she did not send one" and "she sent an empty value" are the
--      same thing and the page falls back to the cover either way.
--   3. `approve_kitchen_application` writes it to the kitchen, with the
--      operator's value winning when they correct it — the same precedence the
--      street address and the pin already use.
--
-- Both functions keep every other line they had. The old signatures are dropped
-- first because a new defaulted parameter makes a new function, and leaving both
-- would give PostgREST two candidates for one call.
-- ═══════════════════════════════════════════════════════════════════════════

alter table public.kitchen_applications
  add column if not exists cook_portrait_url text;

comment on column public.kitchen_applications.cook_portrait_url is
  'The photograph she sent with her application; copied onto the kitchen at approval.';

drop function if exists public.submit_kitchen_application(
  text, text, text, text, text[], text, text, double precision, double precision);

drop function if exists public.approve_kitchen_application(
  uuid, text, numeric, numeric, text, text, double precision, double precision);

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
    full_name, phone, area, city, cooks, photo_urls, street_address, lat, lng,
    cook_portrait_url
  ) values (
    trim(p_full_name), v_phone, trim(p_area), coalesce(nullif(trim(p_city), ''), 'الجيزة'),
    trim(p_cooks), coalesce(p_photo_urls, '{}'), v_street, p_lat, p_lng,
    nullif(btrim(coalesce(p_cook_portrait_url, '')), '')
  ) returning id into v_id;

  return jsonb_build_object('application_id', v_id, 'status', 'pending');
end $function$;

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

  insert into public.kitchens (
    application_id, name, cook_name, phone, area, city, description,
    photo_urls, cover_url, commission_pct, delivery_fee, cook_portrait_url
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
    v_portrait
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

  -- ── the link ──────────────────────────────────────────────────────────────
  -- A deleted account is not an account: it does not take a kitchen.
  select u.id into v_user_id
  from public.users u
  where u.deleted_at is null
    and public.normalize_phone(u.phone) = v_phone
  limit 1;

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
