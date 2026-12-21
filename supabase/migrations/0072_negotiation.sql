-- ═══════════════════════════════════════════════════════════════════════════
-- 0072 — Price negotiation, switched and bounded from the console
-- ═══════════════════════════════════════════════════════════════════════════
--
-- 0070 made `requests.rider_price` always equal the catalogue fare. That closed
-- the "any client can name any price" hole but also removed the deal the app is
-- built around: the rider suggests a price, the captain bids, the rider picks.
--
-- This migration brings the deal back inside bounds that the admin owns, and
-- keeps every decision in the database:
--
--   app_settings.negotiation_enabled        bool   (default true)
--   app_settings.negotiation_min_percent    number (default 80,  allowed 10..100)
--   app_settings.negotiation_max_percent    number (default 120, allowed 100..500)
--
-- Rules enforced here, never in the client:
--
--   * `requests.suggested_price` is always the catalogue fare (`request_fare`).
--   * `requests.rider_price`:
--       negotiation off  → forced to the catalogue fare, whatever the client sent
--       negotiation on   → the client's price, clamped to [min%, max%] of the
--                          catalogue; empty/zero means the catalogue fare
--   * `offers.price` (a captain's bid):
--       negotiation off  → a *pending* bid is refused; an accepted/direct row is
--                          forced to the catalogue fare
--       negotiation on   → clamped to the same bounds
--   * `captain_accept_request(p_price)` — the direct "accept at my price" path —
--     is clamped the same way, and ignores p_price when negotiation is off.
--   * `accept_offer(p_offer_id)` writes `trips.final_price` from the offer,
--     clamped to the bounds that are in force at acceptance time (a bid left
--     over from before the admin switched negotiation off cannot land outside).
--
-- Nothing here changes a historical row.
-- Idempotent: `create or replace`, `drop trigger if exists`, `on conflict do nothing`.
--
-- Apply order: after 0070 (it replaces 0070's trigger function). Ship it with
-- the Flutter change that reads the same three settings.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. the three settings rows the console edits ───────────────────────────
insert into public.app_settings (key, value) values
  ('negotiation_enabled',     'true'::jsonb),
  ('negotiation_min_percent', '80'::jsonb),
  ('negotiation_max_percent', '120'::jsonb)
on conflict (key) do nothing;

-- ── 2. readers ─────────────────────────────────────────────────────────────
-- Accepts the three shapes the console and hand-edits produce: a real JSON
-- boolean/number, the strings 'true'/'80', or an object {enabled: bool}.
create or replace function public.negotiation_enabled()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select case
      when jsonb_typeof(value) = 'boolean' then (value #>> '{}')::boolean
      when jsonb_typeof(value) = 'number'  then (value #>> '{}')::numeric <> 0
      when jsonb_typeof(value) = 'string'  then lower(btrim(value #>> '{}')) in ('true','t','1','yes','on')
      when jsonb_typeof(value) = 'object'  then coalesce((value ->> 'enabled')::boolean, true)
      else null
    end
    from public.app_settings where key = 'negotiation_enabled'
  ), true);
$$;

create or replace function public.negotiation_percent(p_key text, p_default numeric)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select case
      when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric
      when jsonb_typeof(value) = 'string' then nullif(btrim(value #>> '{}'), '')::numeric
      when jsonb_typeof(value) = 'object' then nullif(value ->> p_key, '')::numeric
      else null
    end
    from public.app_settings where key = p_key
  ), p_default);
$$;

-- The allowed window around one catalogue fare, in money.
create or replace function public.negotiation_bounds(p_catalogue numeric)
returns table (min_price numeric, max_price numeric)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_min_pct numeric;
  v_max_pct numeric;
begin
  if coalesce(p_catalogue, 0) <= 0 then
    return query select 0::numeric, 0::numeric;
    return;
  end if;

  -- The console constrains these too; the clamps here keep a hand-edited row
  -- from turning the window into nonsense.
  v_min_pct := least(100, greatest(10, public.negotiation_percent('negotiation_min_percent', 80)));
  v_max_pct := greatest(100, least(500, public.negotiation_percent('negotiation_max_percent', 120)));
  if v_max_pct < v_min_pct then
    v_max_pct := v_min_pct;
  end if;

  return query
    select round(p_catalogue * v_min_pct / 100, 2),
           round(p_catalogue * v_max_pct / 100, 2);
end;
$$;

-- ── 3. the request price: catalogue + a bounded rider price ────────────────
create or replace function public.requests_price_from_catalogue()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_stops     integer := 0;
  v_catalogue numeric;
  v_min       numeric;
  v_max       numeric;
  v_negotiate boolean;
begin
  -- A market order carries the grocery delivery fee written by place_market_order.
  if new.market_order_id is not null then
    return new;
  end if;

  if jsonb_typeof(new.stops_json) = 'array' then
    v_stops := jsonb_array_length(new.stops_json);
  end if;

  v_catalogue := public.request_fare(
    p_service      => new.service_type_id,
    p_distance_km  => new.distance_km,
    p_duration_min => new.duration_min,
    p_trip_mode    => new.trip_mode,
    p_extra_stops  => v_stops,
    p_variant      => new.variant,
    p_surge        => 0
  );
  new.suggested_price := v_catalogue;

  v_negotiate := public.negotiation_enabled();
  select b.min_price, b.max_price into v_min, v_max
    from public.negotiation_bounds(v_catalogue) b;

  if v_catalogue <= 0 then
    -- A service row with no fare at all: leave whatever the client sent rather
    -- than zeroing a real price.
    null;
  elsif not v_negotiate or coalesce(new.rider_price, 0) <= 0 then
    new.rider_price := v_catalogue;
  else
    new.rider_price := least(greatest(new.rider_price, v_min), v_max);
  end if;

  return new;
end;
$$;

drop trigger if exists trg_requests_price on public.requests;
create trigger trg_requests_price
  before insert or update of
    service_type_id, variant, distance_km, duration_min, trip_mode,
    stops_json, suggested_price, rider_price
  on public.requests
  for each row execute function public.requests_price_from_catalogue();

-- ── 4. a captain's bid is bounded too ──────────────────────────────────────
create or replace function public.offers_price_within_bounds()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_request   public.requests;
  v_catalogue numeric;
  v_min       numeric;
  v_max       numeric;
begin
  select * into v_request from public.requests where id = new.request_id;
  if v_request.id is null then
    raise exception 'REQUEST_NOT_FOUND';
  end if;

  v_catalogue := coalesce(nullif(v_request.suggested_price, 0), v_request.rider_price, 0);

  if not public.negotiation_enabled() then
    -- A new bid is refused outright; the direct-accept path and old rows are
    -- pinned to the fare so an accepted row can never disagree with the trip.
    if new.status = 'pending' then
      raise exception 'NEGOTIATION_DISABLED'
        using hint = 'Price negotiation is switched off. Accept the request at the shown fare.';
    end if;
    new.price := v_catalogue;
    return new;
  end if;

  select b.min_price, b.max_price into v_min, v_max
    from public.negotiation_bounds(v_catalogue) b;
  if v_catalogue > 0 then
    new.price := least(greatest(coalesce(nullif(new.price, 0), v_catalogue), v_min), v_max);
  end if;
  return new;
end;
$$;

drop trigger if exists trg_offers_price on public.offers;
create trigger trg_offers_price
  before insert or update of price, status, request_id
  on public.offers
  for each row execute function public.offers_price_within_bounds();

-- ── 5. accept_offer: final_price from the bid, clamped at acceptance ───────
create or replace function public.accept_offer(p_offer_id uuid) returns trips
language plpgsql security definer set search_path = public as $$
declare
  v_offer     offers;
  v_request   requests;
  v_trip      trips;
  v_catalogue numeric;
  v_min       numeric;
  v_max       numeric;
  v_price     numeric;
begin
  select * into v_offer from offers where id = p_offer_id for update;
  if v_offer.id is null then raise exception 'OFFER_NOT_FOUND'; end if;
  if v_offer.status <> 'pending' then raise exception 'OFFER_NOT_PENDING'; end if;

  select * into v_request from requests where id = v_offer.request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.rider_id is not null and v_request.rider_id <> auth.uid() then
    raise exception 'NOT_REQUEST_OWNER';
  end if;
  if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

  -- The deal is bounded by what is switched on *now*, not when the bid landed.
  v_catalogue := coalesce(nullif(v_request.suggested_price, 0), v_request.rider_price, 0);
  if public.negotiation_enabled() and v_catalogue > 0 then
    select b.min_price, b.max_price into v_min, v_max
      from public.negotiation_bounds(v_catalogue) b;
    v_price := least(greatest(v_offer.price, v_min), v_max);
  else
    v_price := coalesce(nullif(v_catalogue, 0), v_offer.price);
  end if;

  update offers set status = 'accepted', price = v_price where id = p_offer_id;
  update offers set status = 'rejected'
   where request_id = v_request.id and id <> p_offer_id and status = 'pending';
  update requests set status = 'accepted' where id = v_request.id;

  insert into trips (request_id, captain_id, final_price, commission_rate, distance_km, duration_min)
  values (v_request.id, v_offer.captain_id, v_price,
          commission_rate_for(v_offer.captain_id),
          v_request.distance_km, v_request.duration_min)
  returning * into v_trip;

  insert into notifications (user_id, title, body, payload)
  values (v_offer.captain_id, 'تم قبول عرضك', 'الراكب قبل عرضك، توجّه لنقطة الالتقاء',
          jsonb_build_object('trip_id', v_trip.id, 'type', 'offer_accepted'));
  return v_trip;
end $$;

-- ── 6. captain_accept_request: same bounds on the direct accept ────────────
-- Body reproduced from 20261216_scheduled_ride_respect.sql (the current
-- definition: wallet floor, future schedule, female-driver rule, guest-safe
-- notification) with the price bound added after v_price is chosen.
CREATE OR REPLACE FUNCTION public.captain_accept_request(p_request_id uuid, p_price numeric DEFAULT NULL::numeric)
 RETURNS trips
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_request requests;
  v_trip trips;
  v_price numeric;
  v_catalogue numeric;
  v_min numeric;
  v_max numeric;
  v_verified boolean;
  v_captain_is_female boolean;
  v_female_only boolean;
  v_balance numeric(12,2);
  v_floor numeric(12,2);
begin
  select docs_verified, is_female_verified
    into v_verified, v_captain_is_female
    from captain_profiles where user_id = auth.uid();
  if not coalesce(v_verified, false) then raise exception 'DOCS_NOT_APPROVED'; end if;

  insert into public.wallets (user_id, balance)
  values (auth.uid(), 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
    from public.wallets where user_id = auth.uid();

  select coalesce((value #>> '{}')::numeric, -200) into v_floor
    from public.app_settings where key = 'captain_min_wallet_balance';
  v_floor := coalesce(v_floor, -200);

  if v_balance <= v_floor then
    raise exception 'WALLET_BELOW_LIMIT'
      using detail = format('balance=%s floor=%s topup_required=%s',
                            v_balance, v_floor, round(greatest(0, -v_balance), 2)),
            hint = 'Top up your wallet to receive new orders.';
  end if;

  select * into v_request from requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

  -- Honour a future scheduled_at: do not let a captain accept early.
  if v_request.scheduled_at is not null and v_request.scheduled_at > now() then
    raise exception 'REQUEST_NOT_DUE'
      using detail = format('scheduled_at=%s', v_request.scheduled_at),
            hint = 'هذه الرحلة مجدولة لوقت لاحق.';
  end if;

  select female_driver_only into v_female_only
    from user_safety_settings
   where user_id = v_request.rider_id;

  if coalesce(v_female_only, false) and not coalesce(v_captain_is_female, false) then
    raise exception 'female_driver_required'
      using hint = 'الراكبة تفضل سائقة. هذه الرحلة غير متاحة لك.',
            detail = 'FEMALE_DRIVER_ONLY';
  end if;

  v_price := coalesce(p_price, nullif(v_request.rider_price, 0), v_request.suggested_price);

  -- 0072: the captain cannot pick a price outside the admin's window.
  v_catalogue := coalesce(nullif(v_request.suggested_price, 0), v_request.rider_price, 0);
  if not public.negotiation_enabled() or v_catalogue <= 0 then
    v_price := coalesce(nullif(v_catalogue, 0), v_price);
  else
    select b.min_price, b.max_price into v_min, v_max
      from public.negotiation_bounds(v_catalogue) b;
    v_price := least(greatest(coalesce(v_price, v_catalogue), v_min), v_max);
  end if;

  update requests set status = 'accepted' where id = p_request_id;
  update offers set status = 'rejected' where request_id = p_request_id and status = 'pending';

  insert into offers (request_id, captain_id, price, status)
  values (p_request_id, auth.uid(), v_price, 'accepted')
  on conflict (request_id, captain_id) do update set price = excluded.price, status = 'accepted';

  insert into trips (request_id, captain_id, final_price, commission_rate, distance_km, duration_min)
  values (p_request_id, auth.uid(), v_price, commission_rate_for(auth.uid()),
          v_request.distance_km, v_request.duration_min)
  returning * into v_trip;

  insert into notifications (user_id, title, body, payload)
  values (v_request.rider_id, 'تم قبول طلبك', 'كابتن في الطريق إليك',
          jsonb_build_object('trip_id', v_trip.id, 'type', 'trip_accepted'));
  return v_trip;
end $function$;

-- ── 7. grants ─────────────────────────────────────────────────────────────
revoke all on function public.negotiation_bounds(numeric) from public;
revoke all on function public.negotiation_percent(text, numeric) from public;
revoke all on function public.negotiation_enabled() from public;
grant execute on function public.negotiation_enabled() to authenticated;

-- ── 8. verification (run by hand after applying) ───────────────────────────
-- a) the switch and the window, as the app will read them:
--    select public.negotiation_enabled() as enabled,
--           (select min_price from public.negotiation_bounds(100)) as min_100,
--           (select max_price from public.negotiation_bounds(100)) as max_100;
--    → true, 80.00, 120.00 with the seeded rows.
--
-- b) a rider price inside the window survives; one outside is clamped:
--    insert into requests (rider_id, service_type_id, pickup_lat, pickup_lng,
--                          pickup_address, distance_km, duration_min, rider_price)
--    values (<uid>, (select id from service_types where code='inside_city'),
--            30.0444, 31.2357, 'test', 10, 25, 1)
--    returning suggested_price, rider_price;   -- 1 → clamped up to the min bound
--
-- c) switching it off pins the price:
--    update app_settings set value = 'false'::jsonb where key = 'negotiation_enabled';
--    -- repeat (b): rider_price now equals suggested_price.
--
-- d) a captain bid outside the window is clamped, and refused while off:
--    insert into offers (request_id, captain_id, price, status) values (<req>, <cap>, 999, 'pending');
--    → 999 becomes the max bound while on; raises NEGOTIATION_DISABLED while off.
