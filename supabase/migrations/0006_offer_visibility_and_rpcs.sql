-- Tawsellni — visibility rules for bidding + extra transactional RPCs.

-- A rider must see the name/rating/vehicle of captains who bid on their request,
-- before any trip exists. Only captains with a live offer on that rider's request.
drop policy if exists "rider sees captains who offered" on users;
create policy "rider sees captains who offered" on users for select
using (exists (
  select 1 from offers o
  join requests r on r.id = o.request_id
  where o.captain_id = users.id
    and r.rider_id = auth.uid()
    and o.status in ('pending', 'accepted')
));

drop policy if exists "rider sees offering captain profiles" on captain_profiles;
create policy "rider sees offering captain profiles" on captain_profiles for select
using (exists (
  select 1 from offers o
  join requests r on r.id = o.request_id
  where o.captain_id = captain_profiles.user_id
    and r.rider_id = auth.uid()
    and o.status in ('pending', 'accepted')
));

drop policy if exists "rider sees offering captain vehicles" on vehicles;
create policy "rider sees offering captain vehicles" on vehicles for select
using (exists (
  select 1 from offers o
  join requests r on r.id = o.request_id
  where o.captain_id = vehicles.captain_id
    and r.rider_id = auth.uid()
    and o.status in ('pending', 'accepted')
));

-- Captain needs to read rider contact only after the trip is accepted (covered by
-- the trip-counterpart policy in 0002). Available requests stay anonymous.

-- Rating after delivery; the price is already final and never changes here.
create or replace function rate_trip(p_trip_id uuid, p_stars int, p_comment text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_trip trips;
  v_request requests;
  v_to uuid;
begin
  if p_stars < 1 or p_stars > 5 then raise exception 'INVALID_STARS'; end if;
  select * into v_trip from trips where id = p_trip_id;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  if v_trip.completed_at is null then raise exception 'TRIP_NOT_DELIVERED'; end if;
  select * into v_request from requests where id = v_trip.request_id;

  if auth.uid() = v_request.rider_id then
    v_to := v_trip.captain_id;
    update trips set rider_rating = p_stars where id = p_trip_id;
  elsif auth.uid() = v_trip.captain_id then
    v_to := v_request.rider_id;
    update trips set captain_rating = p_stars where id = p_trip_id;
  else
    raise exception 'NOT_ALLOWED';
  end if;

  insert into ratings (trip_id, from_user, to_user, stars, comment)
  values (p_trip_id, auth.uid(), v_to, p_stars, p_comment)
  on conflict (trip_id, from_user) do nothing;

  update users set
    rating = round((
      select avg(stars)::numeric from ratings where to_user = v_to
    ), 2),
    ratings_count = (select count(*) from ratings where to_user = v_to)
  where id = v_to;
end $$;

-- Market checkout: create order + items + a searching delivery request in one transaction.
create or replace function place_market_order(
  p_address text,
  p_lat double precision,
  p_lng double precision,
  p_delivery_fee numeric,
  p_items jsonb,
  p_promo text default null
) returns market_orders
language plpgsql security definer set search_path = public as $$
declare
  v_subtotal numeric := 0;
  v_discount numeric := 0;
  v_item jsonb;
  v_product market_products;
  v_order market_orders;
  v_request_id uuid;
  v_promo promo_codes;
  v_service uuid;
begin
  if jsonb_array_length(p_items) = 0 then raise exception 'EMPTY_CART'; end if;

  for v_item in select * from jsonb_array_elements(p_items) loop
    select * into v_product from market_products where id = (v_item->>'product_id')::uuid for update;
    if v_product.id is null then raise exception 'PRODUCT_NOT_FOUND'; end if;
    if not v_product.active then raise exception 'PRODUCT_UNAVAILABLE'; end if;
    if v_product.stock < (v_item->>'qty')::numeric then raise exception 'insufficient_stock'; end if;
    v_subtotal := v_subtotal + round(
      v_product.price * (1 - v_product.discount / 100.0) * (v_item->>'qty')::numeric, 2);
  end loop;

  if p_promo is not null then
    select * into v_promo from promo_codes
     where upper(code) = upper(p_promo) and active
       and (expires_at is null or expires_at > now());
    if v_promo.id is not null and v_subtotal >= v_promo.min_order then
      v_discount := round(greatest(v_promo.amount_off, v_subtotal * v_promo.percent_off / 100.0), 2);
    end if;
  end if;

  insert into market_orders (user_id, subtotal, delivery_fee, discount_amount, total, promo_code)
  values (auth.uid(), v_subtotal, p_delivery_fee, v_discount,
          v_subtotal + p_delivery_fee - v_discount, p_promo)
  returning * into v_order;

  for v_item in select * from jsonb_array_elements(p_items) loop
    select * into v_product from market_products where id = (v_item->>'product_id')::uuid;
    insert into market_order_items (order_id, product_id, name_snapshot, qty, unit_price)
    values (v_order.id, v_product.id, v_product.name, (v_item->>'qty')::numeric,
            round(v_product.price * (1 - v_product.discount / 100.0), 2));
    update market_products set stock = stock - (v_item->>'qty')::int where id = v_product.id;
  end loop;

  select id into v_service from service_types where code = 'market';

  insert into requests (
    rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address, distance_km, duration_min,
    suggested_price, rider_price, status, market_order_id
  ) values (
    auth.uid(), v_service, 30.0444, 31.2357, 'فرع ماركت طازة - وسط البلد',
    p_lat, p_lng, p_address, 5, 18, p_delivery_fee, p_delivery_fee, 'searching', v_order.id
  ) returning id into v_request_id;

  update market_orders set request_id = v_request_id where id = v_order.id returning * into v_order;
  return v_order;
end $$;

grant execute on function rate_trip(uuid, int, text) to authenticated;
grant execute on function place_market_order(text, double precision, double precision, numeric, jsonb, text) to authenticated;
