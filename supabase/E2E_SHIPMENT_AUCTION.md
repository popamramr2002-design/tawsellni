# E2E — shipment auction, wallet and COD (migration 0054)

**Status: written, not executed.** The VM this work ran in has no database
access (the `SUPABASE_ACCESS_TOKEN` present in the environment is rejected with
`401 Invalid access token`), so nothing below has been run against the project.
Run it after applying `0054_shipment_auction.sql` and `verify_0054.sql` reports
`ok` everywhere.

Two helpers are needed before the scenarios: two captains with wallets and one
rider. Replace the UUIDs with real `auth.users` rows; the snippets print the ids
so the app can be driven with the same accounts.

```sql
-- 0. fixtures (adjust the auth ids to real users)
-- select id, role from public.users where role in ('rider','captain') limit 5;

insert into public.wallets (user_id, balance)
values ('<CAPTAIN_A_UUID>', 500), ('<CAPTAIN_B_UUID>', 0)
on conflict (user_id) do update set balance = excluded.balance;
```

## 1. Auction: the first captain wins, the second is refused

```sql
-- as the rider's user id
insert into public.shipments
  (rider_id, tier, package_size, pickup_lat, pickup_lng, pickup_address,
   drop_lat, drop_lng, drop_address, distance_km, price, payment_method,
   payment_channel, payment_status, status)
values
  ('<RIDER_UUID>', 'intra', 'small', 29.9603, 31.2569, 'المعادي',
   29.9580, 31.2600, 'شارع 9', 0.4, 100, 'cash', 'wallet', 'pending', 'pending')
returning id;   -- keep as :shipment
```

As **captain A** (`select set_config('request.jwt.claim.sub', '<CAPTAIN_A_UUID>', true);`
or through the app's session):

```sql
select public.captain_accept_shipment('<SHIPMENT_UUID>');
-- expect: success = true, payment_status = 'paid_to_platform'
select carrier_id, status, payment_status from public.shipments where id = '<SHIPMENT_UUID>';
-- expect: captain A, 'assigned', 'paid_to_platform'
select balance from public.wallets where user_id = '<CAPTAIN_A_UUID>';  -- 500 - 100
select type, amount, status, ref from public.transactions
where ref = '<SHIPMENT_UUID>';                                          -- adjustment, -100, completed
```

Same call as **captain B**: expect `{"error":"shipment_not_available"}`, and the
parcel must still belong to A.

## 2. Wallet: insufficient balance gets a grace window

Captain B has 0. Create another parcel at 100 and accept it as B:

```sql
select public.captain_accept_shipment('<SHIPMENT_2_UUID>');
-- expect payment_status = 'pending', amount_due = 100, grace_until = now() + 30 min
select payment_deadline, carrier_id, status from public.shipments where id = '<SHIPMENT_2_UUID>';
```

Top the wallet up to 100 and pay:

```sql
update public.wallets set balance = 100 where user_id = '<CAPTAIN_B_UUID>';
select public.captain_pay_shipment('<SHIPMENT_2_UUID>');
-- expect success = true, wallet_balance = 0
```

Paying again: `{"error":"not_found_or_paid"}`.

## 3. Grace expiry returns the parcel to the auction

```sql
update public.shipments
set payment_deadline = now() - interval '1 minute'
where id = '<SHIPMENT_3_UUID>';

select public.check_shipment_payment_deadlines();   -- as service_role, not as a user

select carrier_id, status, payment_status, cancel_reason
from public.shipments where id = '<SHIPMENT_3_UUID>';
-- expect: null, 'pending', 'pending', 'payment_timeout'

select title, body, payload from public.notifications
where user_id = '<CAPTAIN_UUID>' order by created_at desc limit 1;
```

The parcel is then visible to every captain again through
`watchAvailableShipments()`.

## 4. COD: full path from creation to delivery

```sql
insert into public.shipments
  (rider_id, tier, package_size, pickup_lat, pickup_lng, pickup_address,
   drop_lat, drop_lng, drop_address, distance_km, price, payment_method,
   payment_channel, payment_status, cod_amount, status)
values
  ('<RIDER_UUID>', 'intra', 'small', 29.9603, 31.2569, 'المعادي',
   29.9580, 31.2600, 'شارع 9', 0.4, 68, 'cash', 'cod', 'cod_to_carrier', 68, 'pending')
returning id;   -- :cod
```

As captain A:

```sql
select public.captain_accept_shipment('<COD_UUID>');
-- expect payment_status = 'cod_to_carrier', amount_due = 0
-- and the wallet must be unchanged (this is the rule the app also asserts)
select balance from public.wallets where user_id = '<CAPTAIN_A_UUID>';

select public.captain_collect_cod('<COD_UUID>');
-- expect payment_status = 'cod_collected', cod_amount = 68, platform_fee = 10.20
select status, payment_status, platform_fee, cod_collected_at
from public.shipments where id = '<COD_UUID>';
select type, amount, status from public.transactions where ref = '<COD_UUID>';  -- commission, -10.20
select status, timestamp from public.shipment_checkpoints where shipment_id = '<COD_UUID>';
```

## 5. App-level checks (the parts SQL cannot show)

1. Two devices signed in as A and B open `/captain/ship-requests`; only A's
   accept succeeds, B's screen removes the card on the next emit (realtime, or
   the 3-second poll), and B gets «تم إسناد الشحنة إلى كابتن آخر` if it taps
   first.
2. After A accepts, the rider's tracking screen shows «قيمة الشحنة مدفوعة
   للمنصة.» (wallet) or «الدفع عند الاستلام: 68 ج» (COD).
3. With B short on balance, the tracking banner counts down and «ادفع الآن من
   المحفظة» either succeeds after a top-up or answers «رصيدك غير كافٍ».
4. After the sweep in scenario 3, the parcel is back in both captains' feeds.
