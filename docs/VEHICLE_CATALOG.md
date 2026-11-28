# Vehicle catalog (current)

**Five vehicles, three tiers.** This file is the reference for what the app can
actually book today. The values below are the ones in code
(`lib/features/rides/domain/ride_vehicles.dart` and
`lib/core/logic/tier_detector.dart`), not a plan.

Alpha decision (Part J): the catalog is **accepted as it is**. No new vehicle is
added and no migration is needed — this document exists so nobody re-opens the
"we have 13 vehicles" question from older planning docs.

## The five

| key | Arabic | tier(s) | base fare | per km | ETA |
|---|---|---|---|---|---|
| `private` | ملاكي | intra · inter · travel | 10 | 7 | 6 min |
| `scooter` | موتوسيكل | intra | 6 | 4 | 4 min |
| `tricycle` | توك توك | intra | 5 | 3.5 | 5 min |
| `van` | فان | inter · travel | 16 | 9 | 11 min |
| `bus` | أتوبيس | travel | 30 | 4.5 | 25 min |

Fares are the pre-surge base the pricing calculator starts from; the final total
is `baseFare + perKm × distance`, then the pricing rules in
`app_settings.pricing_rules` (commission, minimum fare, night multiplier) apply.

## What each tier offers

```dart
RideTier.intra  → ['private', 'scooter', 'tricycle']   // 3
RideTier.inter  → ['private', 'van']                    // 2
RideTier.travel → ['private', 'van', 'bus']             // 3
```

- **intra** — inside the city/governorate (`/ride/intra`). Short trips, so the
  two cheap two/three-wheelers are offered.
- **inter** — between cities/governorates (`/ride/inter`). No `scooter`, no
  `tricycle`: neither is practical on a highway leg.
- **travel** — the long-distance variant of inter. Same vehicles as inter plus
  `bus`, because a group booking is the only case where the extra seats pay off.

A deep link can still *ask* for a vehicle the tier does not list; the booking
screen filters it out and falls back to the first card, so an old link never
opens an empty vehicle row.

## School

School transport is not a ride tier. It is `SchoolVehicle.van` /
`SchoolVehicle.sedan` (`lib/features/school/domain/entities/school_models.dart`),
priced monthly per child, and it never appears on the ride booking screen.

## Shipment vehicles are a different list

`lib/features/shipping/domain/ship_pricing.dart` keys shipments by cargo vehicle
(`bike`, `tuk_tuk`, `quarter_ton`, `half_ton`, `full_ton`). Those are cargo
capacity classes, not passenger vehicles; the two catalogs are intentionally
separate and share no keys.
