# خريطة المالكين — مين بيكتب إيه

مولّدة من `scripts/verify-key-owners.mjs`. لا تُكتب باليد: عدّل الجدول في السكربت ثم
`node scripts/verify-key-owners.mjs --write`.

| الشاشة | المفاتيح اللي بتملكها |
| --- | --- |
| `/control` | `general` · `system_state` · `delivery_photo_required` · `delivery_code_required` |
| `/pricing` | `pricing_rules` · `shipment_addons` · `service_fees` · `commission_rides` · `insurance` · `express` · `proof` · `cooling` · `cod` |
| `/settings` | `theme` · `number_system` · `booking_rules` · `payments` · `notifications` · `negotiation_enabled` · `negotiation_min_percent` · `negotiation_max_percent` · `ride_zones` · `shipment_payment_grace_minutes` · `shipment_auto_assign_deadline_minutes` · `shipment_platform_fee_percent` · `commission` · `pricing` · `cancellation` · `wallet` · `dispatch` · `captain` · `payment` · `food` · `tutoring` · `trip` · `refund` |
| `/services` | `service_art` · `vehicle_options` |
| `/vehicles/edit` | `vehicle_min_years` · `vehicle_details` |
| `/market-zones` | `market_zones` |
| `/control` | مفاتيح الميزات من `FEATURE_FLAGS` (24 مفتاح) |

**سعر الفئة ملكه الجدول `service_vehicle_types`، والشاشة اللي بتملكه `/services`، وفيه
4 كاتبين النهارده:**

- `app/prices/page.tsx` — `service_vehicle_types.base_fare`
- `app/services/page.tsx` — `service_vehicle_types.base_fare`
- `app/vehicles/edit/page.tsx` — `vehicle_details[…].base_fare`
- `lib/catalogue.ts` — `service_vehicle_types (class rows)`

الكاتب الرابع قرار، مش إضافة.

## كاتبين تانيين موجودين دلوقتي، وكل واحد له سبب

| المفتاح | الكاتب | السبب |
| --- | --- | --- |
| `service_art` | `app/vehicles/edit/page.tsx` | the class editor still saves the art of its own card; /services now owns the card box and the class row box |
| `vehicle_options` | `app/vehicles/edit/page.tsx` | the class editor writes the class visibility it shows |
| `vehicle_options` | `app/services/detail/page.tsx` | the service detail page writes the visibility of the vehicle it is editing |
| `vehicle_details` | `app/services/detail/page.tsx` | the service detail page edits the specs of the vehicle it opened; the class editor owns the row |
| `vehicle_details` | `app/vehicles/edit/page.tsx` | the app still reads the legacy `${code}:${name}` column; the write stays until it does not |
| `insurance` | `app/settings/app/page.tsx` | the grouped app settings screen exposes the same insurance numbers as /pricing |
| `general` | `app/settings/app/page.tsx` | the grouped app settings screen exposes currency and minimum order |
| `payments` | `components/settings-advanced.tsx` | the advanced block of /settings writes the payment mirrors |
| `theme` | `components/settings-advanced.tsx` | the advanced block of /settings writes the theme mirrors |

## الشاشات اللي ليها حق تعديل أي مفتاح

- `app/settings/page.tsx`
- `app/settings/app/page.tsx`
- `lib/settings.ts`

المحرّر الخام بيعدّل أي مفتاح بالتصميم. الشاشة اللي بتعدّل مفتاح في سياقه هي المالك، وأي
كاتب تالت بيوقف البناء لحد ما يتقرر.
