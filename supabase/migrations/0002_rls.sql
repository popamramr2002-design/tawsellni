-- Tawsellni — Row Level Security
-- Rider sees only their own data, captain sees available (searching) requests plus their own,
-- admin (role = 'admin' in public.users) can read/modify everything.

alter table cities            enable row level security;
alter table service_types     enable row level security;
alter table levels            enable row level security;
alter table users             enable row level security;
alter table captain_profiles  enable row level security;
alter table vehicles          enable row level security;
alter table documents         enable row level security;
alter table requests          enable row level security;
alter table offers            enable row level security;
alter table trips             enable row level security;
alter table trip_locations    enable row level security;
alter table market_categories enable row level security;
alter table market_products   enable row level security;
alter table market_orders     enable row level security;
alter table market_order_items enable row level security;
alter table promo_codes       enable row level security;
alter table wallets           enable row level security;
alter table transactions      enable row level security;
alter table ratings           enable row level security;
alter table complaints        enable row level security;
alter table violations        enable row level security;
alter table notifications     enable row level security;

-- ---------- reference data ----------
create policy "reference readable" on cities for select using (true);
create policy "reference readable" on service_types for select using (true);
create policy "reference readable" on levels for select using (true);
create policy "admin writes cities" on cities for all using (is_admin()) with check (is_admin());
create policy "admin writes service_types" on service_types for all using (is_admin()) with check (is_admin());
create policy "admin writes levels" on levels for all using (is_admin()) with check (is_admin());

-- ---------- users ----------
create policy "read own user" on users for select
  using (id = auth.uid() or is_admin());
-- captains must be able to show their name/rating to the rider of an active trip
create policy "trip counterpart user" on users for select
  using (exists (
    select 1 from trips t join requests r on r.id = t.request_id
    where (t.captain_id = users.id and r.rider_id = auth.uid())
       or (r.rider_id = users.id and t.captain_id = auth.uid())
  ));
create policy "update own user" on users for update
  using (id = auth.uid() or is_admin())
  with check (id = auth.uid() or is_admin());
create policy "insert own user" on users for insert with check (id = auth.uid());

-- ---------- captain profiles & vehicles ----------
create policy "read captain profile" on captain_profiles for select
  using (user_id = auth.uid() or is_admin()
    or exists (select 1 from trips t join requests r on r.id = t.request_id
               where t.captain_id = captain_profiles.user_id and r.rider_id = auth.uid()));
create policy "write own captain profile" on captain_profiles for all
  using (user_id = auth.uid() or is_admin())
  with check (user_id = auth.uid() or is_admin());

create policy "read vehicle" on vehicles for select
  using (captain_id = auth.uid() or is_admin()
    or exists (select 1 from trips t join requests r on r.id = t.request_id
               where t.captain_id = vehicles.captain_id and r.rider_id = auth.uid()));
create policy "write own vehicle" on vehicles for all
  using (captain_id = auth.uid() or is_admin())
  with check (captain_id = auth.uid() or is_admin());

-- ---------- documents ----------
create policy "read own documents" on documents for select
  using (captain_id = auth.uid() or is_admin());
create policy "captain inserts documents" on documents for insert
  with check (captain_id = auth.uid());
create policy "captain updates own pending documents" on documents for update
  using (captain_id = auth.uid() and status in ('missing', 'rejected', 'pending'))
  with check (captain_id = auth.uid());
create policy "admin reviews documents" on documents for update
  using (is_admin()) with check (is_admin());

-- ---------- requests ----------
create policy "rider reads own requests" on requests for select
  using (rider_id = auth.uid()
    or is_admin()
    or (status in ('searching', 'offered') and my_captain_verified())
    or exists (select 1 from offers o where o.request_id = requests.id and o.captain_id = auth.uid()));
create policy "rider creates requests" on requests for insert
  with check (rider_id = auth.uid());
create policy "rider updates own requests" on requests for update
  using (rider_id = auth.uid() or is_admin())
  with check (rider_id = auth.uid() or is_admin());

-- ---------- offers ----------
create policy "read offers" on offers for select
  using (captain_id = auth.uid() or is_admin()
    or exists (select 1 from requests r where r.id = offers.request_id and r.rider_id = auth.uid()));
create policy "captain creates offer" on offers for insert
  with check (captain_id = auth.uid() and my_captain_verified());
create policy "captain updates own offer" on offers for update
  using (captain_id = auth.uid() or is_admin())
  with check (captain_id = auth.uid() or is_admin());

-- ---------- trips ----------
create policy "read trips" on trips for select
  using (captain_id = auth.uid() or is_admin()
    or exists (select 1 from requests r where r.id = trips.request_id and r.rider_id = auth.uid()));
create policy "captain updates own trip" on trips for update
  using (captain_id = auth.uid() or is_admin())
  with check (captain_id = auth.uid() or is_admin());

create policy "read trip location" on trip_locations for select
  using (exists (select 1 from trips t join requests r on r.id = t.request_id
                 where t.id = trip_locations.trip_id
                   and (t.captain_id = auth.uid() or r.rider_id = auth.uid() or is_admin())));
create policy "captain writes trip location" on trip_locations for all
  using (exists (select 1 from trips t where t.id = trip_locations.trip_id and t.captain_id = auth.uid()))
  with check (exists (select 1 from trips t where t.id = trip_locations.trip_id and t.captain_id = auth.uid()));

-- ---------- market ----------
create policy "market readable" on market_categories for select using (true);
create policy "market products readable" on market_products for select using (true);
create policy "admin writes market categories" on market_categories for all
  using (is_admin()) with check (is_admin());
create policy "admin writes market products" on market_products for all
  using (is_admin()) with check (is_admin());

create policy "own market orders" on market_orders for select
  using (user_id = auth.uid() or is_admin());
create policy "create own market order" on market_orders for insert
  with check (user_id = auth.uid());
create policy "update own market order" on market_orders for update
  using (user_id = auth.uid() or is_admin()) with check (user_id = auth.uid() or is_admin());

create policy "own market order items" on market_order_items for select
  using (exists (select 1 from market_orders o where o.id = market_order_items.order_id
                 and (o.user_id = auth.uid() or is_admin())));
create policy "create own market order items" on market_order_items for insert
  with check (exists (select 1 from market_orders o where o.id = market_order_items.order_id
                 and o.user_id = auth.uid()));
create policy "admin reads promos" on promo_codes for select using (is_admin());
create policy "admin writes promos" on promo_codes for all using (is_admin()) with check (is_admin());

-- ---------- wallet / finance ----------
create policy "own wallet" on wallets for select using (user_id = auth.uid() or is_admin());
create policy "own transactions" on transactions for select
  using (user_id = auth.uid() or is_admin());
-- wallets/transactions are written by server-side RPCs / service role only.

-- ---------- ratings ----------
create policy "read ratings" on ratings for select
  using (from_user = auth.uid() or to_user = auth.uid() or is_admin()
    or exists (select 1 from users u where u.id = ratings.to_user and u.role = 'captain'));
create policy "rate own trip" on ratings for insert
  with check (from_user = auth.uid()
    and exists (select 1 from trips t join requests r on r.id = t.request_id
                where t.id = ratings.trip_id
                  and (r.rider_id = auth.uid() or t.captain_id = auth.uid())));

-- ---------- complaints / violations / notifications ----------
create policy "own complaints" on complaints for select
  using (from_user = auth.uid() or is_admin());
create policy "create complaint" on complaints for insert with check (from_user = auth.uid());
create policy "admin handles complaints" on complaints for update
  using (is_admin()) with check (is_admin());

create policy "own violations" on violations for select
  using (captain_id = auth.uid() or is_admin());
create policy "admin writes violations" on violations for all
  using (is_admin()) with check (is_admin());

create policy "own notifications" on notifications for select
  using (user_id = auth.uid() or is_admin());
create policy "mark own notification read" on notifications for update
  using (user_id = auth.uid()) with check (user_id = auth.uid());
