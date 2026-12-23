# Plan: make the money settings genuinely private

Status: NOT STARTED. Written 2026-12-23 for the next session.

## Why a flag flip does not work

`app_settings` holds 85 keys, 47 public. The client parses every one of them in
`lib/core/settings/app_settings.dart` with a hardcoded fallback, and for the five
commission keys those fallbacks are the same numbers that are stored today
(8, 12, 15, 10, 10). Flipping `is_public = false` would therefore change nothing
visible — and would freeze the values: from that moment the panel's number stops
reaching the app, and the app serves a build-time constant until a release ships
a new one. A frozen margin that looks live is worse than a published one.

## The shape

Prices and payouts are computed server-side and returned ready. The app displays
a breakdown; it does not derive one. Once nothing client-side reads the money
keys, they can be private because nothing needs them.

## Order of work

1. **Server: one function per priced surface**, returning the full breakdown —
   fare, distance component, time component, peak multiplier, commission,
   commission amount, payout to the captain, what the customer pays. The existing
   `place_*_order` functions already compute totals; this exposes the same
   computation as a read-only preview so the screen never recomputes it.
2. **Client: replace the local arithmetic** in the price breakdown and the
   captain payout screens with the returned fields. `app_settings.dart` keeps
   only the keys the UI genuinely renders (labels, zone lists, theme).
3. **Then, and only then:** `update app_settings set is_public = false` for
   commission_*, payout_delay_days, min_withdrawal, max_withdrawal_daily,
   deposit_*, insurance_*, refund_policy_no_show — in a migration, after a grep
   proves no client path reads them.

## Files this touches

- `supabase/migrations/` — one new file for the preview functions.
- `lib/core/settings/app_settings.dart` — drop the money keys from the model.
- The price breakdown and captain payout screens — read the returned fields.
- A migration flipping `is_public` last, never first.

## What must be true before step 3

- `grep -rn "<key>" lib/` returns nothing outside the settings model.
- The breakdown screen and the payout screen have been tested against a
  commission changed in the panel, and show the new number.
- A captain's payout matches what the server says, not what the client computed.

## What NOT to do

Do not flip `is_public` and then fix the client. That is the version that looks
finished and silently serves stale margins.
