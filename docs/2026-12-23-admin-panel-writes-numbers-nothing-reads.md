# Every ride has been charged at 10%, whatever the panel says

A note for the owner, written after replaying every migration into an empty
database and comparing the result with the database that is serving customers.
Every claim below was checked against production, not inferred from the files.

## The headline

**`company_commission_rate()` returns a flat 10, and it is the number actually
charged. The admin panel edits `commission_rides`, and nothing reads it.**

The function in production is `IMMUTABLE` and its whole body is `select
10::numeric`. The `app_settings` row `commission_rides` exists and the panel
edits it. Every completed ride has been charged 10% no matter what the panel
says, and the captain screen has been showing the panel's number while the
charge used the constant.

That is the same shape as the saved addresses that never followed the account
and the storefront that was never blank: a control connected to nothing, and a
system that behaves as if it were connected.

## Why: one migration never applied, and it is the one named for this principle

`20270124_one_source_of_truth.sql` has never run against production. Its own
header says what it was for: *"the admin panel owns every value the app shows."*
Everything in it is therefore missing. Each line below was verified in the live
database today.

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

Eight changes, one kind: values the panel owns that the database still keeps a
second copy of.

## The one decision

**Do you want the admin panel to actually control these values?**

- **Yes:** one amended migration wires all eight, and from then on the panel's
  numbers are the numbers.
- **No:** the panel's fields for them should be removed or marked as not
  connected, because a control that does nothing is worse than no control.

Everything in the table above is evidence for that one question. The work is
prepared and split in two so a yes does not reprice an order in the same breath
as a switch:

- `20270143_panel_wiring.sql` — the switches. Cannot change any price.
- `20270144_panel_prices.sql` — the money. Commission and طازة fees.

Neither is applied. The second waits for its own decision even if the first is
approved.

The `tier_color_intra` problem is not a question. The file sets those columns to
null while 0023 made them `not null`, so the amended version makes them nullable
first. That is a bug in the file being fixed, not a choice for anyone.

## The eight functions where production is ahead of the files

No decision here. Production is what runs, the files are behind it, and the
reconciliation is mechanical: the files follow production. Listed so the
divergence is on the record.

`advance_trip`, `cancel_request`, `captain_accept_request`,
`captain_collect_cod`, `rider_confirm_delivery`, `rate_trip`,
`captain_accept_shipment`, `captain_deliver_shipment` — each carries validation
or a guard in production that the file does not. The one worth naming is
`captain_accept_request`: production checks the woman-only window inside the
function, and the file reads a settings column instead, so a rebuild from files
could offer a woman-only request to a man.

Two more differences are cosmetic and need nothing: ten functions spell
`SET search_path` differently (`TO 'public'` versus `= public`) and two use
`integer` where the files say `int`.

## What the record could not produce, now recorded

Twelve functions were live and created by no migration: `notify_user`,
`attach_trip_proof`, `delivery_code_required`, `mint_delivery_code`,
`notify_otp_request_push`, `verify_delivery_code`, `trg_offers_notify_rider`,
`trg_requests_notify_cancel`, `trg_trips_notify_stage`, `get_guest_request`,
`is_captain_visible`, `is_eligible_captain`. Their bodies are now in `20270141`
and `20270142`, read from production, so a rebuild from files would no longer be
missing them.

## Two files that never applied anywhere

- `20261223_clean_service_vehicle_scopes.sql` reads `services.variants`, a
  column production does not have. Recorded as skipped with that reason.
- `20270138_dish_sections_and_units.sql` creates two tables production does not
  have, and nothing in `lib/` names them. The per-unit pricing work stopped at
  the file. Recorded the same way.

## Still open, and not for this note to settle

The grant posture: production grants anon and authenticated everything on every
table and relies on row-level security to protect the rows. A rebuild from files
now reproduces that, and it is worth a decision of its own — but it is not
urgent and it is not what this note is about.
