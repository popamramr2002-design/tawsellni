# End-to-end scenarios (Phase 12 Part E, E3 — documentation only)

> **Not executed.** Part E has no staging build and no live app session, so this
> file is the run-book for **Part G**. Nothing below is a test result; it is the
> exact path Part G must walk, with the rows and screens each step is expected to
> produce. Execution status is tracked as **DEBT-030**.

Every step names the screen (Flutter route), the SQL function or table it hits,
and what should be different afterwards. Accounts are the seeded ones from
`supabase/SEED_TEST_USERS.sql` (password: whatever you set in `app.seed_password`):

| alias | uuid | role |
|---|---|---|
| rider-test | `95f920d7-e480-0873-46c5-64920fe5a4cb` | rider |
| captain-test | `827840aa-385d-aed3-0954-7e095687ca8e` | captain |
| parent-test | `ca808d49-ada1-7583-af72-5535ea9cc6fa` | parent |
| admin-test | `0bb28d5f-04e0-f378-f7e2-9ca81483af4e` | admin |

**Before any scenario (Part G):**

1. `supabase/enable_feature_flags.sql` — turns the Step 6–10 screens on
   (`ride_*`, `ship_*`, `grocery_enabled`, `grocery_tracking_enabled`,
   `school_*`, `captain_*`, `realtime_enabled`) in `app_settings`.
2. Run the app against the project: `--dart-define=ENV=staging
   --dart-define=SUPABASE_URL=… --dart-define=SUPABASE_ANON_KEY=…`, so
   `EnvironmentConfig.useSupabase` is true and the repositories in Part D are the
   ones being exercised (not `DemoStore`).
3. `supabase/verify_all.sql` once at the start — the baseline is
   **95 checks, 90 OK / 3 WARN / 0 MISSING**.
4. Keep a SQL tab open next to the app; after each step, re-run the row counts in
   "Expected DB changes". Counts in this file are *deltas*, not absolute.

---

## 1. Ride booking end-to-end

**Preconditions**

- Flags: `ride_booking_enabled`, `ride_tracking_enabled`, `ride_chat_enabled`,
  `ride_rating_enabled`, `captain_pin_enabled`, `captain_trip_enabled`,
  `tier_logic_enabled`, `safety_panel_enabled`, `realtime_enabled` **on**.
- `captain_profiles` for captain-test: `docs_verified = true`, `active = true`
  (otherwise `set_captain_active(true)` throws `DOCS_NOT_APPROVED`).
- At least one `service_types` row per tier, and the vehicle keys the app
  actually filters on (`private`, `scooter`, `tricycle`, `van`, `bus` — see
  `docs/VEHICLE_CATALOG.md`; there is no `economy`/`comfort`/`premium` tier) —
  `requestRide` throws `لا توجد خدمة معرّفة على الخادم لهذه الرحلة` when the tier
  has no service.
- `app_settings.pricing_rules` may be absent: the calculator then uses
  `PricingRules.defaults` (1 / 1.4 / 2.8, surge 25% at 07–10 and 16–20, tax 0).

**Steps**

1. Sign in as **rider-test** → `/home` → tap «رحلة» → `/ride`.
2. Pick pickup and drop: the form reads `governorates` then `neighborhoods`
   (`SupabaseRideRepository.governorates/neighborhoods`).
3. The `TierBadge` appears once both ends are set — `detectTier` compares the
   distance against the tier bands; the badge must match what
   `RideTier` would return for that distance, and the price must change when the
   badge is tapped.
4. Select a vehicle type; the total shown is `RidePricingCalculator` over
   `pricing_rules` (base + per-km + per-minute, × tier multiplier, + surge in a
   peak window, + tax).
5. Open `/settings/safety` and switch **«سائقات فقط»** on → `user_safety_settings`
   upsert with `female_driver_only = true` for rider-test.
6. Back on `/ride`, tap «اطلب» → `requests` insert with `status='searching'`,
   `tier`, `rider_price = suggested_price = total`, `ride_pin` (4 digits),
   `payment_method`, pickup/drop coordinates.
7. Captain: sign in as **captain-test**, go online (`set_captain_active(true)`),
   open `/captain` → the request appears in the incoming feed; the rider card
   shows distance and price.
   **Known gap, not a step to pass:** the rider's `female_driver_only = true` is
   stored on `user_safety_settings` and `eligible_captains_for_ride()` computes
   the right captain set, but **nothing calls that function** — not RLS, not
   `captain_accept_request`, not the app. So captain-test can still accept the
   ride (DEBT-033). Part G should record the current behaviour, not assume the
   preference is enforced.
8. Let captain-test submit an offer (`offers` insert, `status='pending'`,
   `price`, `eta_minutes`).
9. Captain accepts → RPC `captain_accept_request(p_request_id)`; this checks
   `captain_profiles.docs_verified`, sets the request to `accepted`, rejects
   pending offers, upserts an `accepted` offer, creates the `trips` row with
   `commission_rate_for(captain)` and notifies the rider (`notifications`).
10. Captain opens `/captain/pin/:tripId` and enters the PIN the rider sees →
    RPC `verify_ride_pin`. Wrong PIN three times locks for 60 seconds (0037); the
    trip must not start.
11. Captain advances the trip (`advance_trip`: `arriving` → `arrived` →
    `started`), then `delivered`.
12. Captain taps «إنهاء» → `complete_trip`: the trip needs `completed_at` set
    (`delivered` does that), it writes `commission_rate`, `commission_amount`,
    two `transactions` (`commission`, `trip_earning`), debits `wallets`, and calls
    `refresh_captain_level`.
13. Rider opens `/ride/rating/:tripId`, rates 5 → RPC `rate_trip`: `ratings` row,
    `trips.rider_rating = 5`, and `users.rating` / `ratings_count` for
    captain-test recomputed from `avg(stars)`.

**Expected DB changes at the end**

| table | expected |
|---|---|
| `requests` | 1 new row, `status='completed'`, `ride_pin` set, `tier` set |
| `offers` | 1 row, `status='accepted'` (plus rejected ones from earlier attempts) |
| `trips` | 1 row, `completed_at` not null, `commission_amount ≈ final_price × 10%` |
| `transactions` | 2 rows for captain-test: `commission` (negative), `trip_earning` |
| `wallets` | captain-test balance reduced by the commission |
| `ratings` | 1 row `from_user = rider-test`, `to_user = captain-test`, 5 stars |
| `messages` | one row per chat message sent in `/ride/chat/:id` |
| `user_safety_settings` | `female_driver_only` reflects the last toggle |

**Expected UI changes**

`/ride` → `/ride/tracking/:id` (searching → captain assigned → arriving/arrived →
in progress) → `/ride/rating/:id` → back to `/rider/orders` with the trip archived.
Captain side: `/captain` → `/captain/pin/:id` → trip screen → `/captain/wallet`
shows the two transactions.

**Common failures + fixes**

| symptom | cause | fix |
|---|---|---|
| `لا توجد خدمة معرّفة على الخادم لهذه الرحلة` | `service_types` missing for that tier, or `services.active = false` | enable the service in admin `/services`, re-check `service_types.service_id` |
| `DOCS_NOT_APPROVED` when going online or accepting | `captain_profiles.docs_verified = false` | approve documents in admin `/documents`, then `refresh_docs_verified` |
| PIN screen always fails | rider never saw the PIN, or the trip is not the active one | read `requests.ride_pin` for that trip's request in SQL; the counter is per trip |
| `TRIP_NOT_DELIVERED` on completion | `advance_trip('delivered')` was skipped | advance through `started` → `delivered` first |
| `REQUEST_CLOSED` on accept | request already `accepted`/`cancelled` (a second captain won) | re-book; the request accepts one captain |
| rating does nothing | `on conflict (trip_id, from_user) do nothing` — the rider already rated that trip | use a new trip |
| request never appears for the captain | captain is offline, or `vehicles`/docs incomplete | `set_captain_active(true)`, check `captain_profiles.active` |

---

## 2. Shipping end-to-end

**Preconditions**

- Flags: `ship_booking_enabled`, `ship_tracking_enabled`, `realtime_enabled`.
- rider-test signed in; at least one delivery-tier `service_types` row if the
  shipment is later turned into a delivery request (current code inserts
  `shipments` directly).

**Steps**

1. `/home` → «شحن» → `/ship`.
2. Enter size, tier and add-ons; the quote comes from the same pricing calculator
   as rides (tier multiplier applies).
3. Pick pickup/drop, set a schedule (or «الآن»), choose payment method.
4. Tap «احجز» → `SupabaseShipmentRepository.createShipment` inserts `shipments`
   with `status='pending'`, `price`, `package_size`, `tier`, `vehicle_type`,
   `add_ons` (array), `scheduled_at`.
5. The same call inserts the first `shipment_checkpoints` row
   (`status='pending'`). If 0033 is missing the insert is swallowed and the
   tracking screen falls back to `created_at` — a checkpoint list here proves 0033
   is applied.
6. App routes to `/ship/tracking/:id`; the status timeline must show one
   checkpoint and the live status must update when the row changes
   (`watchShipment` stream, `realtime_enabled` on).
7. In SQL, move the shipment to `confirmed` / `picked_up` / `in_transit` and insert
   the matching `shipment_checkpoints` rows — the screen must follow within a
   second (realtime) or after the poll fallback.
8. Rider cancels a second shipment → `shipments.status='cancelled'` +
   `cancel_reason`, and the tracking screen shows the cancelled state.
9. When the shipment is delivered, the rider confirms → RPC
   `rider_confirm_delivery(p_trip_id)` if a trip exists, otherwise the shipment
   row carries the terminal status.

**Expected DB changes**

`shipments` +1..2 rows (one cancelled), `shipment_checkpoints` +1 per transition,
`status` history readable in chronological order.

**Expected UI changes**

`/ship` → `/ship/tracking/:id`; the timeline expands as checkpoints arrive; the
cancelled shipment leaves the live list (`watchCurrentShipment` keeps only
`isLive` statuses).

**Common failures + fixes**

| symptom | cause | fix |
|---|---|---|
| timeline shows only «تم الإنشاء» | `shipment_checkpoints` insert failed silently | confirm 0033 is applied |
| status never updates | `realtime_enabled` off and the poll not reached | check `app_settings.realtime_enabled`, then wait 3 s |
| price is 0 | quote not recomputed after changing tier/size | change a field and re-check the recomputed quote |
| `rider_confirm_delivery` → `NOT_REQUEST_OWNER` | a shipment without a trip/request is being confirmed as a trip | only call it for trips that exist |

---

## 3. Grocery order → delivery tracking

**Preconditions**

- Flags: `grocery_enabled`, `grocery_tracking_enabled`, `realtime_enabled`.
- `grocery_categories` / `grocery_products` seeded (20 products, 6 categories on
  this project); at least one product `active = true` **with `stock > 0`**.

**Steps**

1. rider-test → `/grocery`; categories load from `grocery_categories`, products
   from `grocery_products` where `active = true`.
2. Search «تفاح» → the `ILIKE` path served by `idx_grocery_products_name_trgm`
   (see `PERFORMANCE_REPORT.md` Q6).
3. Open a product `/grocery/product/:id`, add to cart → `/cart` shows subtotal,
   delivery fee and total.
4. `/checkout`: address (hard-coded list today — DEBT-015), payment method, slot.
5. Confirm → `SupabaseGroceryRepository.placeOrder` inserts `grocery_orders` with
   `items` (JSON), `subtotal`, `delivery_fee`, `service_fee`, `discount`, `total`,
   `status` default, `user_id = rider-test`.
6. App navigates to `/grocery/order/:id` (only when `grocery_tracking_enabled` is
   on; otherwise it stays on the old confirmation flow — that is the Step 8
   behaviour, unchanged).
7. The tracking screen shows three steps and the ETA block; `groceryOrderProvider`
   subscribes to `grocery_orders` and polls `orderById` every 3 s as fallback.
8. In SQL, set `status` to the next step; the timeline must advance without a
   manual refresh (realtime) or within 3 s (poll).
9. Set `status` to delivered → the timeline closes and the ETA disappears.
10. Set `status` to cancelled → the screen shows «تم إلغاء هذا الطلب» instead of
    the ETA.
11. `SupabaseGroceryRepository.watchOrder` filters by `user_id`, so opening the
    same URL as captain-test must show the empty state, not the order.

**Expected DB changes**

`grocery_orders` +1 row per order; `status` transitions only (no child table —
items live in the `items` JSON column). The order is **not** deleted by the rider
(RLS delete is admin-only), so this scenario leaves rows behind — same note as
DEBT-029.

**Expected UI changes**

`/grocery` → `/cart` → `/checkout` → `/grocery/order/:id`; the `/deliveries`
«البقالة» tab (shown only with the tracking flag) lists the order afterwards.

**Common failures + fixes**

| symptom | cause | fix |
|---|---|---|
| order row exists but `/grocery/order/:id` shows «لا يوجد طلب» | `user_id` mismatch, or `grocery_tracking_enabled` off | check the row's `user_id`; flip the flag |
| status changes never arrive | realtime not enabled and the 3 s poll not triggered | wait 3 s; the poll is proven by the widget tests |
| checkout fails with «تعذّر إتمام الطلب» | a NOT NULL/check violation on `grocery_orders` (items/pricing) | read the Postgres error in the app log; compare with `GroceryOrderDraft.toMap()` |
| product search returns nothing | no `pg_trgm` extension or index in this project | `verify_all.sql` reports the GIN index; it exists here |

---

## 4. School transport — parent

**Preconditions**

- Flags: `school_parent_enabled`, `school_tracking_enabled`.
- parent-test signed in; `schools` has at least one `active = true` row.

**Steps**

1. `/school` lists schools (`schools where active`).
2. `/school/add-student` → fill the child form → `students` insert with
   `guardian_id = parent-test`, `school_id`, `route_id`, pickup coordinates,
   `active = true`.
3. Booking a line: `/school/booking` → `school_subscriptions` insert
   (`status='pending'`, `guardian_id`, `school_id`, `monthly_price`, `days`,
   times). This is the row a captain later accepts.
4. `/parent/dashboard` (or `/parent/children`) lists the children from `students
   where guardian_id = auth.uid() and active` joined with `schools(name)`.
5. Open `/parent/student/:id` → details, route, invoice shortcut.
6. `/school/invoices` → `school_invoices` rows for the guardian.
7. Pay an invoice → RPC `pay_school_invoice` → invoice `status='paid'`,
   `paid_at` set, `transactions` row written.
8. Absence: `/parent/absence/:studentId` → submit → `absence_reports` insert
   (`student_id`, `guardian_id`, `date`, `reason`, notify flags).
9. `/school/tracking/:id` shows today's phase for that child
   (`school_attendance` + line schedule; no GPS feed yet — this is a documented
   limit, not a bug).
10. Log in as rider-test and try to open the same `/parent/student/:id` URL → the
    query returns nothing (`students` RLS), so the screen must show the empty
    state rather than data.

**Expected DB changes**

`students` +1, `school_subscriptions` +1 (`pending`), `school_invoices` +1 and
then `paid`, `transactions` +1, `absence_reports` +1.

**Expected UI changes**

`/school` → `/school/add-student` → `/parent/dashboard` shows the new child →
`/school/invoices` shows the paid invoice → absence appears in the child's
timeline.

**Common failures + fixes**

| symptom | cause | fix |
|---|---|---|
| add-student saves but the child never shows | `active` defaulted false, or `guardian_id` not set | check the row; the list filters `active = true` |
| invoice stays unpaid | RPC raised (insufficient wallet / wrong owner) | read the error; `pay_school_invoice` is security definer and checks ownership |
| absence submit fails | `reason` not in the check constraint (`sick`/`family`/…) | use an allowed reason |
| rider-test sees a child | should be impossible — `students` policy filters by `guardian_id` | if it happens, stop: RLS regression, re-run `RLS_TESTS.sql` S7/S8 |

---

## 5. School trip — captain

**Preconditions**

- Flags: `school_captain_enabled`, `school_tracking_enabled`.
- captain-test signed in, `docs_verified = true`.
- A `school_subscriptions` row with `captain_id IS NULL` and
  `status IN ('pending','active')` (created by scenario 4, step 3).

**Steps**

1. `/captain` → «النقل المدرسي» → `/captain/school` lists open lines.
2. Accept a line → RPC `accept_school_line(p_line)`: sets `captain_id`,
   `captain_name`, `status='active'`. Errors `already_taken`, `line_closed`,
   `captain_only` are the guard rails.
3. Students of that line are readable because `students.line_id = line.id`
   (RLS arm "captain of a route at that school").
4. Open `/captain/school-trip/:lineId` → the roster loads from `students where
   line_id`.
5. Mark a student «صعد» → `school_attendance` upsert
   (`line_id`, `student_id`, `date = today`, `status`, `marked_by =
   captain-test`).
6. Mark another «غائب»; the row updates in place (upsert, not a second insert).
7. End the trip → the line's day closes; attendance rows stay for the parent
   timeline.
8. As parent-test, open `/school/tracking/:id` → the attendance marked by the
   captain is visible for that child.
9. As rider-test, query `school_attendance` → 0 rows (no relationship).

**Expected DB changes**

`school_subscriptions.captain_id`/`status` updated; `school_attendance` one row
per student per day, `marked_by` = captain-test.

**Expected UI changes**

`/captain/school` → `/captain/school-trip/:lineId` roster with present/absent
states; parent side timeline shows the same states.

**Common failures + fixes**

| symptom | cause | fix |
|---|---|---|
| `already_taken` | another captain accepted that line | create a new subscription or clear `captain_id` in SQL |
| roster empty | `students.line_id` not set for those children | the parent must book/attach the line (scenario 4) |
| attendance upsert creates duplicates | unique key on (`line_id`,`student_id`,`date`) missing | check the constraint in `verify_all.sql` |
| captain sees no lines | `status` not in (`pending`,`active`) | re-create the subscription |

---

## 6. Emergency SOS

**Preconditions**

- An active trip for rider-test (scenario 1, before completion).
- `realtime_enabled` on; admin-test signed into the admin panel `/emergency`.

**Steps**

1. Rider opens `/ride/tracking/:tripId` during the trip.
2. Presses the SOS button (long-press confirmation).
3. `SupabaseRideRepository.triggerSos(rideId)` runs:
   - updates `requests.sos_triggered_at = now()` for that request;
   - looks for an existing `emergency_alerts` row for the same
     `request_id` + `user_id` with `status='open'` and inserts one
     (`kind='sos'`, `status='open'`) only if none exists.
4. Admin panel `/emergency` lists the alert (it reads `emergency_alerts` joined to
   `trips`/`users`).
5. Admin acknowledges → `emergency_alerts.status='acknowledged'`,
   `acknowledged_by = admin-test`, `acknowledged_at` set.
6. Admin resolves → `status='resolved'`, `resolved_at` set.
7. Rider presses SOS again on the same trip → **no second row** (the open-alert
   check), only the request timestamp moves.
8. Send a request without the rider's id (rider pressing SOS on someone else's
   ride) → the `requests` update matches 0 rows and no alert is created.

**Expected DB changes**

`requests.sos_triggered_at` set; `emergency_alerts` exactly one row per ride, then
`acknowledged` → `resolved`.

**Expected UI changes**

App: SOS state + confirmation toast. Admin: the alert appears in the red queue,
then moves to resolved.

**Common failures + fixes**

| symptom | cause | fix |
|---|---|---|
| admin queue stays empty | the app is on a build older than Part E (only `sos_triggered_at` was written) | this is exactly the gap fixed in Part E — verify the build |
| insert denied (42501) | `user_id` not `auth.uid()` | the policy requires the owner; check the signed-in user |
| duplicate alerts | two taps before the first row committed | the check is per (`request_id`,`user_id`,`status='open'`); a race can still create two — acceptable, admin can resolve both |
| `contacts_notified` stays false | SMS/contacts integration is not implemented | out of scope; no Edge Function sends anything |

**Status of this scenario: written, not run.** The `emergency_alerts` write was
added in Part E (the app previously only set `requests.sos_triggered_at`, so the
admin queue could never see an app SOS). The policy accepts that insert
(`RLS_TESTS.sql` S11) and rejects inserting for another user (S12), but no live
app has produced an alert yet.

---

## 7. Admin services CRUD

**Preconditions**

- admin-test signed into the admin panel (`admin/`, `/login` → dashboard).
- The Flutter app signed in as any user, to observe effect.

**Steps**

1. Admin → `/services` — the list reads `services order by sort_order`.
2. Create: `+` → `/services/edit` → fill `code` (must match `^[a-z][a-z0-9_]*$`),
   `name_ar`, `name_en`, `category`, `provider_type`, `requester_type`,
   `pricing_model`, `icon`, `sort_order` → save → `services` insert.
3. The new row appears in the list; the app's service catalogue must show it after
   a refresh (the app reads `services` through `service_types`/home data).
4. Edit: change `name_ar` and `sort_order` → `services` update; the list re-sorts.
5. Hide: toggle `active` off → `services.active = false`; the row must disappear
   from the app's catalogue and stay in the admin list under «مخفية».
6. Try creating a service with `code = "Ride Service"` (space/uppercase) → save
   must fail on `services_code_format_check`; the error must be shown, not swallowed.
7. Delete a service with no `service_types` children → row removed.
8. Delete a service that a `service_types` row references → FK error surfaced.
9. As rider-test, book a ride of a hidden tier → `requestRide` throws
   «لا توجد خدمة معرّفة…» because the service is inactive — the negative case for
   scenario 1.

**Expected DB changes**

`services` insert / update (`active`, `sort_order`, names) / delete; `updated_at`
moves on every edit.

**Expected UI changes**

Admin list ordering and the «ظاهرة/مخفية» filter counts change; the app catalogue
reflects the new service after its next load.

**Common failures + fixes**

| symptom | cause | fix |
|---|---|---|
| save fails silently | the form posts a column the table rejects | read the Postgres message; `code` format and NOT NULL are the usual causes |
| service shows in admin but not in the app | no `service_types` row links it, or `category` unknown to the app | add the `service_types` mapping |
| delete blocked | FK from `service_types` / `requests` | deactivate instead of deleting |
| order wrong | `sort_order` duplicated | adjust values; the list is stable-sorted by `sort_order` |

---

## What Part G has to add

- Execute all seven scenarios against a staging build and record pass/fail per
  step **in this file** (a «Result» column, not a rewrite).
- Capture the row deltas after each scenario so the "Expected DB changes" tables
  become measured evidence.
- Run `test/integration/*` (`flutter test --tags integration`) for the three
  repository suites written in Part D — DEBT-029.
- Re-run `PERFORMANCE_REPORT.md` with synthetic volume (DEBT-030).
- Verify the new SOS alert row end to end (scenario 6) — the only behaviour
  changed by Part E.
