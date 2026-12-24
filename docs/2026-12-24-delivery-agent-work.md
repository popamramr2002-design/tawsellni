# «شغلي» — the courier's side of the delivery service

His words: «ظهر دور مندوب بس عند الضغط عليه بتفتح شاشة طلب مندوب وليس أوردر توصيل
والخدمة مندوب التوصيل مش ظاهرة فى الاعدادات», then, deciding the design himself:
«الافضل فى الاعدادات نضع الخدمات وتفعيلها يكون من المستخدم».

## What was wrong

`/delivery-agent` is a real route, not a fallback — `step2_routes.dart` builds
`DeliveryAgentScreen`, which is the **customer's** courier page (service
highlights, package types, a CTA into `ShippingBookingScreen`). The role's
landing pointed at it because it was the only screen that route had, so a
courier tapping his own role landed on the form for ordering a courier.

The work itself was there and unreachable: parcels are `shipments` rows with
status `pending` and no carrier, the same auction the captain's «طلبات الشحن»
reads. But `captain_accept_shipment`, `captain_pickup_shipment` and
`captain_deliver_shipment` each opened with `v_is_captain :=
public.my_captain_verified()`, which reads `captain_profiles.docs_verified`. A
delivery agent has no `captain_profiles` row, so every one of those RPCs answered
`not_a_captain`. **The service took orders and no courier could deliver one.**

## What this change adds

**`/delivery-agent/work` — «شغلي».** The courier's board: the pending parcels
with no carrier, newest first, each with its size, its two addresses, its price
and whether it is cash on delivery or paid from the wallet. «استلم الطلب» calls
`captain_accept_shipment` — the same RPC the captain's board calls, with the same
row lock, so the first tap wins and the loser is told the parcel is gone — and
then opens the tracking screen, where pickup and delivery already live. The
customer's page at `/delivery-agent` is untouched.

**«الخدمات» in Settings, one switch per service.** His design: the user turns on
what he works in. The switch is shown only to somebody who holds the role it
belongs to — a captain or a delivery agent — because a working switch that
promises work the account cannot get is worse than no switch. A service that is
off shows no jobs on the board; the board says where the switch is.

**`20270162_delivery_agent_shipments.sql`.** The database half, and the part that
makes the screen more than decoration:

- `my_delivery_agent_verified()` — an approved `user_roles` row for
  `delivery_agent`.
- `delivery_agent_profiles` — one row per account holding the switch, with
  `set_delivery_service(p_enabled)` as the only way to write it (the table has no
  insert or update policy). Eligibility is checked in the function: a captain or
  a delivery agent, nobody else.
- `my_delivery_service_on()` — the switch, defaulting to on for a delivery agent
  (his documents are approved; he should not have to find a switch first) and off
  for a captain (the service adds work to his day, so it is his choice).
- The open-parcel read policy gains one branch, so a courier with the service on
  can see the board at all. Without it the screen would be empty whatever the
  RPCs allowed.
- The three shipment functions accept a verified captain **or** a courier with
  the service on. Their bodies are copied verbatim from `20270116`; the diff in
  each is the gate line. `captain_collect_cod` and `captain_pay_shipment` have no
  role gate in their latest definitions — they only ask `carrier_id = auth.uid()`
  — so they work for a courier once he can accept, and are not touched.

## What it deliberately does not open

**Shipments and nothing else.** `my_captain_verified()` is unchanged, so rides,
`advance_trip`, trip acceptance and every captain screen behave exactly as
before. A مندوب carries parcels, not people: widening the ride gate would put a
passenger in a stranger's car.

## Known limits

- The board is the delivery service's job list. Merging the other services'
  jobs into it (one «شغلي» list for every service a user switched on) is a
  bigger change: it needs each service's jobs behind one common row shape, and
  the cook's and captain's boards are their own screens today.
- A courier who accepts a parcel and leaves the tracking screen has no list of
  his in-flight jobs yet; the tracking screen is the job's home, exactly as it
  is for a captain today.
- The school-service switch still lives on the captain profile, not in
  «الخدمات». Moving it is a separate change to a screen that works.
