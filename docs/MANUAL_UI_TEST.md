# Manual UI test — 20 screens × 3 states

Automated coverage stops at layout: `test/golden/` proves 11 baselines render at
360 × 800, `test/rtl_test.dart` proves the mirror, `test/accessibility_semantics_test.dart`
proves the spoken labels. **No test presses a button on a device** (DEBT-051), so
this checklist is the part a person has to do before a release.

Run it on a real phone (360–412 dp wide), **light**, then **dark**, then with
**no network** for the same screen. Fifteen minutes per screen is too slow: do
the light pass first and only revisit the states you changed.

## How to record

For each row: ✅ pass, ⚠️ pass with a note, ❌ fail (+ screenshot and a DEBT id).
A screen where the *content* is empty but the layout is right is ✅, not ❌ — the
empty state is the third column.

## The checklist

| # | screen (route) | light | dark | empty / offline | what to click |
|---|---|---|---|---|---|
| 1 | rider home (`/rider/home`) | ☐ | ☐ | ☐ | pick a service tab → tap «موقعي» → pick a destination |
| 2 | ride booking (`/ride`) | ☐ | ☐ | ☐ | choose from/to → change payment → watch the CTA enable |
| 3 | route preview / offers (`/order/:id/offers`) | ☐ | ☐ | ☐ | open a card → accept → see the PIN sheet |
| 4 | ride tracking (`/ride/tracking`) | ☐ | ☐ | ☐ | open chat → try SOS (long-press 2 s) → cancel |
| 5 | rate a ride (`/rate/:tripId`) | ☐ | ☐ | ☐ | tap stars → type a note → submit |
| 6 | rider orders (`/rider/orders`) | ☐ | ☐ | ☐ | switch tabs → open an order |
| 7 | rider wallet (`/rider/wallet`) | ☐ | ☐ | ☐ | top up → pick a method → confirm |
| 8 | account (`/account`) | ☐ | ☐ | ☐ | edit profile → back |
| 9 | addresses (`/addresses`) | ☐ | ☐ | ☐ | add → save → delete |
| 10 | grocery home (`/grocery`) | ☐ | ☐ | ☐ | search «طماطم» → pick an aisle → add to cart |
| 11 | grocery product (`/grocery/product/:id`) | ☐ | ☐ | ☐ | change qty → add |
| 12 | cart (`/cart`) | ☐ | ☐ | ☐ | change qty → apply `TAWSEL10` → checkout |
| 13 | checkout (`/checkout`) | ☐ | ☐ | ☐ | pick payment + slot → confirm |
| 14 | grocery order tracking (`/grocery/order/:id`) | ☐ | ☐ | ☐ | watch the 3 steps → open support |
| 15 | captain dashboard (`/captain/dashboard`) | ☐ | ☐ | ☐ | go online → pull to refresh → open an offer |
| 16 | captain trip (`/captain/trip/:tripId`) | ☐ | ☐ | ☐ | arrive → enter PIN → start → deliver |
| 17 | captain wallet (`/captain/wallet`) | ☐ | ☐ | ☐ | withdraw → see the fee line |
| 18 | school parent (`/parent/dashboard`) | ☐ | ☐ | ☐ | open a child → invoices → pay |
| 19 | school absence (`/parent/absence`) | ☐ | ☐ | ☐ | submit a request → see it listed |
| 20 | notifications (`/notifications`) | ☐ | ☐ | ☐ | tap one → mark all read |

## What "pass" means, per screen

1. **Nothing overflows.** No yellow/black stripes, no clipped Arabic descenders
   (`ج`, `ي`, `ق` sit below the baseline; a fixed-height row cuts them).
2. **RTL is mirrored.** Back arrow on the right, paddings on the right, progress
   bars filling right→left. A left-flipped element is ❌.
3. **The primary action is reachable with the keyboard open.** Tap the text
   field: the CTA must stay above the keyboard or scroll into view.
4. **TalkBack announces each control.** Enable TalkBack once per screen: every
   button says what it does («أضف طماطم للسلة», not «زر»).
5. **Dark mode is legible.** No black-on-black, no white card floating on white
   background; the brand blue keeps ≥ 4.5:1 against its text.
6. **Offline says so.** Airplane mode → the screen shows the app's error or empty
   state with a retry, never a spinner that never stops.

## If it fails

1. Screenshot (status bar included) and note the route, the step, and the phone.
2. Add a DEBT-051 note with the screenshot name — do not open a new debt per
   pixel.
3. If it is an overflow at 360 dp, first check whether a golden already covers
   that screen: if it does, the baseline is wrong and the fix is in the widget; if
   it does not, add the golden in the same change.

## Already automated (do not re-test by hand)

| area | test |
|---|---|
| rider home, booking, grocery layout at 360 × 800 | `test/golden/*_golden_test.dart` (11) |
| mirroring in RTL | `test/rtl_test.dart` (4) |
| button roles, labels, disabled state | `test/accessibility_semantics_test.dart` (4) |
| female-captain availability banner | `test/female_captain_banner_test.dart` (6) |
| SOS alert + admin transition | `test/integration/sos_e2e_test.dart` (2, live) |
| grocery end to end | `test/integration/grocery_e2e_test.dart` (2, live) |
| RLS with three real sessions | `test/integration/rls_live_test.dart` (10, live) |
