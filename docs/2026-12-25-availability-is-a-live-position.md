# «متاح» means a position that is arriving now

His rule, set on 24 Dec at 21:22, in his words:

> «طول ما الموقع مش مفعل للمستخدم يعتبر غير متاح.»

Location off means unavailable, immediately and without exception. Location on
but the app stopped sending — closed, or the phone cut GPS — also flips to
unavailable on its own after a short window, and back to available the moment a
position arrives again. «متاح» is not a button he presses; the button says
«أنا جاهز». And he is told why, in his own words: «الموقع مقفول، افتحه عشان تبقى
متاح» or «التطبيق بطّل يبعت موقعك، افتحه تاني» — never a generic failure.

## What was wrong

On 25 Dec a ride request reached a captain whose `location_updated_at` was **two
days old**, and he accepted it. Three separate places each decided the other one
enforced freshness:

- **`20270102`'s header** says "Distribution (nearbyRequests) excludes captains
  whose last location update is older than 60 seconds". No such filter was ever
  written. `nearby_captains` (0044) tests `is_online`, `active`, `docs_verified`
  and a non-null point, and no later migration redefines it.
- **The captain feed never calls that function.** `CaptainRepository.nearbyRequests`
  reads `requests` straight from PostgREST, and its own gate was cut back to
  `active, docs_verified` on purpose, when a stale gate emptied the board for a
  captain who had not granted geolocation.
- **`captain_accept_request` tested nothing** about availability at all.

And `app_settings.captain_location_validity_seconds` — seeded 60 by `20270103`,
editable in the panel, parsed into `AppSettings` — was **read by nothing**, in
Dart or in SQL. A panel number connected to nothing, which is the shape he
objects to most.

## What this change does

**One window, one definition, every path.** `captain_location_validity_seconds()`
is the only window: it raises `CAPTAIN_LOCATION_WINDOW_MISSING` when the row is
missing or not positive, rather than inventing a default, and the migration seeds
the row as data. `captain_availability_state(online, active, location_updated_at)`
answers `off | no_location | stale | available` and is the only place the rule is
written; `nearby_captains`, `is_eligible_captain`, the panel's captain list, the
accept guard and the app all read it. `AppSettings.captainLocationValiditySeconds`
is deleted, so there is no second copy of the number anywhere.

**The gate and the expiry are the same window.** `set_captain_active(p_active,
p_lat, p_lng)` drops the old one-argument body (an overload would leave two
candidates and make every call at the old arity ambiguous) and, when going
available, stamps the position it is given in the same transaction, then refuses
`LOCATION_MISSING` / `LOCATION_STALE`. The position check runs **before** the
vehicle check: his rule is the first one.

**The app stops asserting availability.** `setActive` carries the position in one
call; a heartbeat sends one every half window while he is on, with the interval
taken from the server's answer; the dashboard bar says «متاح» / «غير متاح» from
`my_captain_availability()`, shows his two sentences, and offers «أنا جاهز» as the
action. The board and the accept now agree: a captain the server would not
distribute to is not shown work he cannot take.

**The window is also the heartbeat, so it has a floor.** The app sends a position
every half window, which means the panel's number is a battery setting as much as
a dispatch one: a 30-second window would be a position every 15 seconds for an
eight-hour shift. `20270103` seeded `min_value` 30; this migration raises it to
60, so the fastest beat anyone can configure is 30 seconds and the longest a
captain can stay available on a dead position is five minutes.

**He is told once per lapse.** A once-a-minute sweep writes the notification in
his words and stamps `availability_notified_at`; the next position clears it, so a
phone that keeps sending is never told anything and a lapse that happens twice
gets two messages, not one a minute.

## How it is proven

Assertion 14 in `supabase/tests/behaviour.sql`, written to go red when the thing
it tests is deleted:

- distribution finds a captain with a live position and does **not** find him one
  second past the panel window — remove the filter from `nearby_captains` and the
  second half fails;
- a stale accept **must** raise, and its sentence must contain «التطبيق بطّل يبعت
  موقعك» — remove the guard and it stops raising;
- a new position brings him back and the same accept then succeeds, so the guard
  cannot be refusing everybody;
- going available on a dead position raises the location sentence rather than the
  vehicle one behind it, and with a position in hand gets past it to
  `VEHICLE_NOT_APPROVED`;
- deleting the panel row makes the window raise, so an invented default fails it.

## Shipping order

The SQL and the app must land together. `set_captain_active(true)` now refuses
without a fresh position, so an old build against the new database could not go
available. The fingerprint baseline will diff on the new functions and the
`availability_notified_at` column, and needs the refresh step.
