# One home for each value

His words at 19:09, after the captain's profile showed a number that contradicted
the settings tab: «تفتح شاشات الاعدادات وتقوم بتجميعها».

This is the panel half of that. The app's captain profile and settings tab are
being moved by another agent and were not touched.

## How this list was made

For every one of the 105 settings in the panel's catalogue, three places were
searched:

- **the app** — every Dart file under `lib/`, because naming the key is how a row
  is looked up;
- **the database** — the bodies of every function, view and policy in
  `supabase/migrations`, not the seed rows. A seed `insert into app_settings` is
  not a reader; counting it is how the four dead keys below stayed invisible;
- **the panel** — every screen that reads or writes the row.

Then, separately: every file in the app that writes an `app_settings` row, and
every constant in the app that repeats a value the panel owns.

The scan is now a check, not a one-off: `npm run verify:setting-readers`, folded
into `npm test`. It regenerates `docs/SETTINGS-HOMES.md` with `--write`.

**Result: 105 settings, 101 read by the app or by a database function, 4 read by
nothing.**

## Checked again against production, not only the migrations

A scan of the migration files can libel a key: a function may read it in the live
database and not appear in the file the scan read, and a migration that never
applied leaves a function that looks like it reads a row it never touches. So the
four were checked again against the serving database — `pg_proc` bodies (including
trigger functions), `information_schema.views`, `pg_policy`, `pg_trigger`,
column defaults in `pg_attrdef`, and constraint definitions:

| Key | functions | views | policies | triggers | defaults | constraints |
| --- | --- | --- | --- | --- | --- | --- |
| `system_state` | none | none | none | none | none | none |
| `launch_phase` | none | none | none | none | none | none |
| `deposit_pct` | none | none | none | none | none | none |
| `shipment_auto_assign_deadline_minutes` | none | none | none | none | none | none |

The same production pass finds **37 keys read by SQL**, 15 of them read by SQL and
not by the app at all — `captain_cash_warning_balance`, `captain_cash_settle_hour`,
`captain_cash_block_balance`, `delivery_max_km`, `delivery_pricing`,
`request_expiry_minutes`, `request_expiry_sweep_minutes`,
`request_expiry_last_sweep_at`, `kitchen_prep_default_minutes`,
`kitchen_dispatch_hook_url`, `kitchen_dispatch_timeout_minutes`,
`kitchen_health_certificate_days`, `kitchen_payment_percentages`,
`shipment_payment_grace_minutes`, `shipment_platform_fee_percent`. None of those
is in the four: a Dart-only audit would have called all fifteen dead.

One key that is often reported as SQL-read and is **not**: `deposit_pct`. Nothing
in production names it — not a function, a view, a policy, a trigger or a default.

## The two cash warnings are not the same number

`captain_cash_warning_balance` (the row, -50) and the 80% derivation (1,600) look
like one value stored twice. They are two different signals, both live, both
called from `captain_collect_kitchen_cash`:

- `captain_cash_warning_balance()` reads the row: `'warning'` when
  `v_captain_balance <= -50` — the wallet balance floor.
- `captain_cash_warning_level()` computes `captain_cash_in_hand_cap() * 0.8`:
  `'cash_warning'` when `v_cash_now >= 1600` — the cash-in-hand ceiling.

The migration's comment — «The warning is derived, not stored» — is about the
cash ceiling only. The stored row is a different number for a different signal.

## 1. Controls that read nothing — the defect he keeps naming

| Value | Where it is edited | What reads it | Evidence |
| --- | --- | --- | --- |
| `system_state` — حالة النظام (شغّال / صيانة) | `/control`, the maintenance switch | **nothing** | `admin/app/control/page.tsx:132` writes it; the word "maintenance" appears in no Dart file; no function, view or policy mentions it |
| `launch_phase` | catalogue only | **nothing** | no Dart file, no SQL function |
| `deposit_pct` — نسبة العربون | `/settings/app` (payment) | **nothing** | the live deposit is `kitchen_deposit_percent`, read by `kitchen_deposit_for()` |
| `shipment_auto_assign_deadline_minutes` | `/settings` (shipping) | **nothing** | the app carries its own 5 minutes: `lib/features/shipping/data/demo_shipment_repository.dart:32` |

The first one is the serious one: **the maintenance switch does not put the app
into maintenance.** It saves, it reads back as saved, and the app keeps serving.
Anyone who flips it during an incident will believe the app is closed while it is
open. That is the worst version of the problem he described, because it fails
exactly when someone is relying on it.

**Recommendation:** the app must read `system_state` before anything else loads
and show the maintenance message — that is app-side work, and it is the one item
here I would not leave for later. Until it exists, the switch should not be
offered as a working control.

## 2. Values the app itself writes — the panel is not the only home

The app writes whole `app_settings` rows, not fields of them:

| Value | App writer | Panel owner | Why it bites |
| --- | --- | --- | --- |
| `theme` | `lib/core/theme/theme_settings.dart:50,128` | `/settings` | both replace the row. The app merges `theme_id` into what it read; a panel save writes the object it read earlier, so a theme picked in the app can be dropped by a panel save made from a stale tab |
| `vehicle_options` | `lib/features/admin/data/admin_repository.dart:71` (from `admin_services_screen.dart:62`, `admin_vehicles_screen.dart:25,31`) | `/services` | read-modify-write of the whole object, no version. Two screens, no lock |
| `vehicle_details`, `service_art` | `lib/features/admin/presentation/screens/admin_settings_screen.dart:13` (viewer), `admin_catalogue.dart:42,47` | `/services` | the app shows the raw JSON of a value the panel owns, under a screen titled «الإعدادات» |

The one that loses data quietly is `vehicle_options` through the offline queue:
`admin_repository.flushQueue()` replays a queued `write_setting` with the whole
object captured when the phone was offline. A captain who hid a vehicle on a bad
connection and came back online tomorrow overwrites whatever the panel saved in
between — no error, no trace.

**Recommendation:** these four keys need one writer. The panel already has an
owner map and a check for its own screens (`verify-key-owners`); the app's admin
screens need the same rule, or the keys move to field-level writes
(`value -> key -> field`) so two writers cannot replace each other's work.

## 3. The same number in two places

| Value | Homes | Today | Recommendation |
| --- | --- | --- | --- |
| minimum order | `general.min_order` (0), `market_zones[].min_order` (50), `AppConfig.marketMinOrder = 50` | three, and the app constant is used **nowhere** | delete the constant; `general.min_order` is the fallback, the zone wins |
| delivery fee | `delivery_pricing` (base 10, per_km 5), `AppConfig.marketDeliveryFee = 15` | two, the constant has one use | the function `delivery_rates()` already reads the row; the constant should go |
| captain commission | `commission_rides` (10), `AppConfig.fallbackCommissionRate = 10` | two, same value today | keep as a documented fallback only — it already says so — but it is the number that charged 10% for months while the panel said otherwise |
| request expiry | `request_expiry_minutes` (30), `AppConfig.requestSearchWindow = 15` | two, the constant is used nowhere | delete the constant |
| deposit | `deposit_pct` (20, dead), `kitchen_deposit_percent` (live) | two | delete `deposit_pct` in the next data window |

A constant used nowhere is not harmless: it is the number the next person reads
and believes.

## The price matrix is a second home for the fare, and it is the dead one

Found while answering the vehicle-class price question. There are two price
tables for one decision:

- `service_types` — one row per service, with `base_fare`, `per_km`, `per_min`,
  `min_fare`, `hourly_rate`. `request_fare()` prices from this row and nothing
  else.
- `service_vehicle_types` — one row per (service, vehicle class), with its own
  base, per-km and minimum. This is the table the panel's «مصفوفة الأسعار»
  edits.

`resolved_class_fare(service, class)` reads the second table field by field and
falls back to the service row, and it reports where each field came from:

| inside_city | base | per_km | min | priced from |
| --- | --- | --- | --- | --- |
| scooter | 7 | 4.00 | 15 | class |
| private | 12 | 6.50 | 25 | class |
| tricycle | 8 | 4.50 | 18 | class |
| van | 18 | 9.00 | 25 | class |
| bus | 12 | 6.50 | 25 | zone (no row of its own) |

**Nothing calls it.** `resolved_class_fare` has no callers in production, and
`service_vehicle_types` is named by no function except that one. The money path
is `request_fare(service, km, min, mode, stops, variant, surge)`, and it reads
`service_types` only — `variant` changes nothing but the hourly rate for a
multi-stop trip.

Measured, not inferred — one route, `request_fare(inside_city, 7 km, 20 min,
one_way, 0, <class>, 0)`, called once per class:

| Class | `request_fare` returns | `resolved_class_fare` would price |
| --- | --- | --- |
| موتوسكيل `scooter` | **77.50** | 7 + 4.00 × 7 |
| ملاكي `private` | **77.50** | 12 + 6.50 × 7 |
| توك توك `tricycle` | **77.50** | 8 + 4.50 × 7 |
| فان `van` | **77.50** | 18 + 9.00 × 7 |

Four classes, four different prices in the table, one price charged. The trigger `requests_price_from_catalogue` writes that value
into `suggested_price` and `rider_price` on insert, over the app's own quote. The
app's own engine (`ride_pricing.dart:88`) computes `base + per_km * km` from the
class row and ignores `per_min`, so its number is a third one.

So a rider picking موتوسيكل and a rider picking فان are charged the same fare,
and the panel's matrix changes what the card says, not what anyone pays.

**Recommendation:** `request_fare` should call `resolved_class_fare` for the
base, per-km and minimum, and the app's engine should stop computing its own
number and read the server's. **Which engine wins: the server's.** One fare, the
one the database will charge; the app displays what it is given and computes
nothing. Three engines agreeing on the wrong number is not better than two
disagreeing, so all three collapse into one. That is a money-path change on a live table and it
needs a window where the function, the trigger and the app move together — not a
patch in the night.

## What I changed in the panel

- The four dead keys now say so, in the catalogue and on the screen they are
  edited on: a red «مفيش حاجة بتقراها» badge and the reason underneath. Three of
  them carried a **false** sentence — `system_state` said «التطبيق بيقراه؛
  «صيانة» بتوقف الاستخدام», `deposit_pct` said it changed what the customer pays,
  `shipment_auto_assign_deadline_minutes` said it changed the assignment time.
  All three now say «مفيش أثر» and why.
- `verify-setting-readers` fails the build when a key has no reader and no
  reason, and also when a reason is stale because something reads the key now.
  The panel can no longer ship a control that reads nothing without saying so.

## What is left, and who owns it

- **App:** read `system_state` (the maintenance switch), and the app's own
  writers of `theme`, `vehicle_options`, `vehicle_details`, `service_art`.
- **App:** the four orphan constants.
- **Data window:** delete `deposit_pct`; the `levels` duplicates, the market-zones
  move and the `vehicle_details` key migration still wait for the same window.
- **Not touched, by instruction:** the captain profile screen and the app's
  settings tab.
