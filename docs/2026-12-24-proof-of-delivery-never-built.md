# 2026-12-24 — proof of delivery was reported finished, and neither client half existed

On 22 December the delivery gate landed in the database and the feature was
reported to the owner as done. It was not: the server half was written, the
client half never was, and the result was that **no captain could close a ride
for two days**.

What production has done since 22 December, on every «تم التسليم» press:

1. `advance_trip('delivered')` refuses with `PROOF_REQUIRED` while
   `trips.proof_photo_url` is empty (0073).
2. With a photo, it refuses again with `DELIVERY_CODE_NOT_VERIFIED` unless the
   rider's code passed `verify_delivery_code` in the last ten minutes (0075).

What the client had: `completeTrip` (`captain_repository.dart`) went straight to
`advance_trip`. Nothing in `lib/` ever called `attach_trip_proof` or
`verify_delivery_code`, so step 1 failed every time and step 2 was never
reached. The measurement matches the claim: zero trips completed and zero codes
verified since that date.

The rider's half was missing too. `trg_trips_notify_stage` tells her
«كود التسليم ظهر في شاشة التتبع» when the trip starts, and the tracking screen
showed only the ride-start PIN. Nothing in `lib/` named `delivery_codes` at all.
So even with a captain-side fix, the captain would have asked for four digits
the rider had no way to find.

Both halves are now built, in one change:

* `CaptainRepository.attachTripProof` and `.verifyDeliveryCode` wrap the two
  RPCs, and each refusal the database can answer keeps its own sentence.
* `_complete()` in `active_trip_screen.dart` takes the photo, uploads it to
  `trip-proofs`, records it, then asks for the code on the existing
  `pin_entry_screen.dart` (now with a `PinPurpose.delivery` mode), then closes.
* `ride_tracking_screen.dart` shows the rider her code from the moment a captain
  accepts until the ride closes, fed by `rider_delivery_code` (20270161), which
  answers only `auth.uid() = requests.rider_id`.

The lesson worth keeping: "the migration is applied" is not "the feature works".
A gate the client never calls is a gate that refuses everything, and it looks
exactly like a working feature from the database's side.
