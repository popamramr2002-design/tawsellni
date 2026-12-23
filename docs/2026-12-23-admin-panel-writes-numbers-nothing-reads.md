# The admin panel writes numbers nothing reads

A note for the owner, written after a replay of every migration into an empty
database and a comparison of the result with the database that is serving
customers. Every claim below was checked against production, not inferred from
the files.

## The headline

**Commission is a flat 10% in production, and the panel's commission field
writes a number nothing reads.**

`company_commission_rate()` in the live database is `IMMUTABLE` and its entire
body is `select 10::numeric`. The `app_settings` row `commission_rides` exists
and the panel edits it. The function never looks at it. The captain screen shows
the panel's number; the charge uses 10.

This is the same shape as the saved addresses that never followed the account
and the storefront that was never blank: a control that is connected to nothing,
showing the owner a system that behaves as if it were.

## Why: one migration never applied, and it is the one named for this principle

`20270124_one_source_of_truth.sql` has never run against production. Its own
header says what it was for: *"the admin panel owns every value the app shows."*
Everything in it is therefore missing, and each item was verified in the live
database today:

| What the migration does | Production today |
| --- | --- |
| Commission from `commission_rides` | `company_commission_rate()` returns 10, `IMMUTABLE` |
| طازة fees from settings | `place_grocery_order` keeps its hard-coded 15 and 3 |
| `validate_promo` understands مشاوير / شحن / مدرسة | the live signature is the two-argument version that refuses them |
| twenty feature-flag rows so the panel's switches reach the app | **zero** feature-flag rows exist |
| `shipment_addons` rows so panel and app start from the same fees | the row does not exist |
| tier colours cleared so the theme decides | the old brand defaults are still stored |
| dead `min_withdrawal` removed from the `payments` row | the `payments` row still carries it, next to the real `min_withdrawal` row |
| `pricing_rules` seeded with the peak surcharge | the row does not exist |

So it is not one missing function. It is eight changes, all of the same kind:
values the panel owns that the database still keeps a second copy of.

## The ten functions where the files and production disagree

Direction, established by checking which side the app calls and what the live
database returns: **where they disagree, the database is what runs.** Not one of
the ten has production behind the file. The decision below is per function,
because "make the files match production" would freeze some of production's
accidents, and "make production match the files" would ship intent that never
ran.

| Function | Production | The file | Called from `lib/` | If we choose wrong |
| --- | --- | --- | --- | --- |
| `company_commission_rate()` | `IMMUTABLE`, `select 10` | reads `setting_number('commission_rides')` | 5 places | the panel's commission field stays decorative, or a new commission rate starts charging without a decision |
| `place_grocery_order(...)` | fees hard-coded | fees from settings | 1 place | grocery receipts change price the day it lands |
| `validate_promo(p_code, p_subtotal)` | two arguments, refuses مشاوير/شحن/مدرسة | three arguments, accepts them | 1 place | promo codes for those services keep failing at checkout |
| `get_public_settings()` | `TABLE(key, value)` | `SETOF app_settings` | 1 place | none today: the app reads `key`/`value`, which both shapes carry |
| `advance_trip(p_trip_id, p_status)` | ~280 tokens more than the file | older, shorter body | 6 places | a trip stage guard present in production disappears |
| `captain_accept_request(...)` | has the female-only window check inside it | reads a settings column | 1 place | a woman-only request could be offered to a man |
| `cancel_request(...)` | extra guards | older body | 2 places | a cancellation rule production enforces stops being enforced |
| `rider_confirm_delivery(...)` | extra guards | older body | 1 place | delivery confirmation accepts states production refuses |
| `rate_trip(...)` | extra validation | older body | 1 place | a rating is accepted in a state production rejects |
| `captain_collect_cod(...)` | extra payment-state guard | older body | 1 place | cash is collected against an order that is not in the right state |

Cosmetic and not in the table: ten more functions differ only in
`SET search_path TO 'public'` versus `= public`, or `integer` versus `int`. No
decision needed.

## What the record could not produce, now recorded

Twelve functions were live and created by no migration: `notify_user`,
`attach_trip_proof`, `delivery_code_required`, `mint_delivery_code`,
`notify_otp_request_push`, `verify_delivery_code`, `trg_offers_notify_rider`,
`trg_requests_notify_cancel`, `trg_trips_notify_stage`, `get_guest_request`,
`is_captain_visible`, `is_eligible_captain`. Their bodies are now in
`20270141` and `20270142`, read from production, so a rebuild from files would
no longer be missing them.

## One file that never applied anywhere

`20261223_clean_service_vehicle_scopes.sql` reads `services.variants`, a column
production does not have. It is recorded as skipped in `replay_order.txt` with
that reason rather than deleted or guarded.

`20270138_dish_sections_and_units.sql` creates two tables production does not
have and nothing in `lib/` names. The per-unit pricing work stopped at the file.
Recorded the same way.

## What is still open

- The ten decisions above.
- Whether `20270124` should be applied as written, amended, or abandoned. It
  cannot be applied as written: it sets `tier_color_intra = null` on a column
  that is `not null`.
- The grant posture: production grants anon and authenticated everything on
  every table and relies on row-level security. A rebuild from files now
  reproduces that, but it is worth a decision of its own.
