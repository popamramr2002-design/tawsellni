# ADMIN CONTROLS AUDIT — every value the admin should own

**Question this answers:** for each value that changes app behaviour, is it
(a) stored in `app_settings`, (b) editable in the dashboard, and (c) actually read by
the Flutter app? A setting is only *controlled* when all three are true.

**Legend**

| mark | meaning |
|---|---|
| ✅ | fully controlled — dashboard writes it, app reads it, behaviour changes |
| ⚠️ | partial — one of the three links is missing (explained in the row) |
| ❌ | missing — hardcoded, or no dashboard control at all |

**Evidence:** `admin/**` source, `lib/**` source, `supabase/migrations/*.sql`.
Runtime proof: `flutter test test/admin_controls_test.dart` (18 tests) and
`admin/tests/settings.test.tsx` + `admin/tests/admin_payments.test.tsx` +
`admin/tests/admin_shipment_settings.test.tsx` (16 tests).

---

## 1. `app_settings` rows

| Key | In DB | In Admin UI | App reads it | Status |
|---|---|---|---|---|
| `theme` (8 brand colours) | ✅ 0012 | ✅ `/settings` → الألوان | ✅ `ThemeSettings.load()` | ✅ |
| `theme.font_family` | ✅ 0023 | ✅ `/settings` → الخطوط | ⚠️ only when `font_customization_enabled` is on (default **off**) | ⚠️ |
| `theme.font_scale` | ✅ 0023 | ✅ slider 0.85–1.35 | ⚠️ same flag gate; clamped 0.85–1.35 in app | ⚠️ |
| `theme.tier_color_intra/inter/travel` | ✅ 0023 | ✅ colour pickers | ✅ `TierPalette.loadRemote()` | ✅ |
| `theme.admin_accent_color` | ✅ 0023 | ✅ | ❌ dashboard-only cosmetic | ⚠️ |
| `pricing_rules` row | ❌ **not seeded** | ✅ `/pricing` | ✅ `PricingRepository` | ⚠️ |
| └ `tier_multipliers` (1 / 1.4 / 2.8) | ✅ once saved | ✅ | ✅ quote | ✅ |
| └ `surge_enabled` + `surge_windows` + `surge_multiplier` | ✅ | ✅ | ✅ quote | ✅ |
| └ `commission_base_rate` (10 %) | ✅ | ✅ | ✅ captain earnings | ✅ |
| └ `tax_pct` | ✅ | ✅ | ⚠️ parsed, **never added to a total** | ⚠️ |
| └ `cancellation_fee`, `waiting_fee` | ✅ | ✅ | ⚠️ parsed, no screen applies them | ⚠️ |
| `payments` → 15 methods | ✅ 0028 | ✅ `/settings` → طرق الدفع (15 toggles + all-on/all-off + `X/15`) | ✅ `PaymentSettingsRepository` | ✅ |
| `payments.vodafone_number`, `etisalat_number`, `instapay_address` | ✅ 0018 | ✅ `/settings` → محافظ | ✅ wallet top-up | ✅ |
| `payments.min_topup`, `min_withdrawal` | ✅ 0018 | ✅ | ✅ wallet | ✅ |
| `payments.enabled` (legacy array) | ✅ | ✅ written on save | ✅ fallback reader | ✅ |
| `vehicle_options` (per vehicle: active, fares) | ✅ 0016 | ✅ `/service-art` | ✅ `VehicleOptionsSettings` | ✅ |
| `vehicle_details` | ✅ 0016 | ✅ `/vehicles` | ✅ `VehicleDetails` | ✅ |
| `booking_rules` (notes min chars, max stops, default method) | ✅ 0016 | ✅ `/settings` → قواعد الحجز | ✅ `BookingRules` | ✅ |
| `market_zones` | ✅ 0017 | ✅ `/market-zones` | ✅ `MarketZones` | ✅ |
| `service_art` | ✅ 0013 | ✅ `/service-art` | ✅ `ServiceArtSettings` | ✅ |
| `news_feed` | ✅ 0019 | ✅ `/news` | ✅ `NewsRepository` | ✅ |
| `notifications` (sms / email / push) | ✅ saved | ✅ | ❌ no sender exists server-side | ⚠️ |
| `shipment_payment_grace_minutes` (30) | ✅ 0054 | ❌ → ✅ **added by this audit** | ✅ `captain_accept_shipment` | ✅ |
| `shipment_auto_assign_deadline_minutes` (5) | ✅ 0054 | ❌ → ✅ **added by this audit** | ⚠️ stored + shown; the sweep itself is `check_shipment_payment_deadlines` | ⚠️ |
| `shipment_platform_fee_percent` (15) | ✅ 0054 | ❌ → ✅ **added by this audit** | ✅ `captain_collect_cod` | ✅ |
| `safety_panel_enabled` | ✅ | ✅ flag toggle | ✅ `FeatureFlags.applyRemote` | ✅ |
| `use_new_shells` | ✅ | ✅ | ✅ `FeatureFlags.applyRemote` | ✅ |
| `realtime_enabled` | ✅ | ✅ | ✅ `FeatureFlags.applyRemote` | ✅ |
| 19 other feature-flag rows | ✅ written | ✅ toggles | ❌ **deliberately not read** — see §3 | ⚠️ |

### Fixes made by this audit

1. **The three shipment settings had no dashboard control at all.** They were readable
   in `app_settings` and used by `captain_accept_shipment` / `captain_collect_cod`, so
   changing the grace period or the platform fee required a hand-written SQL `update`.
   A new «إعدادات الشحن» card in `admin/app/settings/page.tsx` now reads and writes all
   three, with range validation (grace 1–1440, deadline 1–120, fee 0–50).
   Tests: `admin/tests/admin_shipment_settings.test.tsx` (6).
2. **The wallet card wrote legacy payment names.** `/settings` → «محافظ الكاش» saved
   `vodafone_cash` / `etisalat_cash` while the 15-method panel wrote `vodafone` /
   `etisalat`, so the same switch could appear twice in `payments.value.enabled`. The
   card now normalises the aliases before flipping its three switches.

---

## 2. Values that are **not** in `app_settings` but are admin-editable

These live in their own table (correctly) and have a dashboard page:

| Value | Table | Admin UI | App reads it | Status |
|---|---|---|---|---|
| `base_fare`, `per_km`, `per_min`, `min_fare`, `hourly_rate` | `service_types` | ✅ `/pricing` | ✅ `suggest_price` + quote | ✅ |
| Service catalogue (4 services) | `services` | ✅ `/services` | ✅ home + drawer | ✅ |
| Levels & commission discount | `levels` | ✅ `/levels` | ✅ `captain_level_discount` | ✅ |
| Promo codes | `promo_codes` | ✅ `/coupons` | ✅ `validate_promo` | ✅ |
| Governorates / neighbourhoods | `governorates`, `neighborhoods` | ✅ `/locations` | ✅ location picker | ✅ |
| Schools | `schools` | ✅ `/schools` | ✅ parent flow | ✅ |
| Market zones | `market_zones` row | ✅ `/market-zones` | ✅ | ✅ |
| Payment method rows | `payment_methods` | ✅ `/settings` | ✅ | ✅ |
| Grace / fee / deadline | `app_settings` | ✅ **new** | ✅ | ✅ |

---

## 3. Hardcoded values that no admin can change

| # | Value | Where | Why it matters | Action |
|---|---|---|---|---|
| 1 | **Market (طازة) has no feature flag** | `lib/core/config/feature_flags.dart` has no `market_enabled` | The dashboard cannot hide the طازة market; `grocery_enabled` gates the grocery chain, not `/market` | DEBT-069 — add `market_enabled` (needs a route guard, so not done in a test-only pass) |
| 2 | **Handyman / Courses have no flag** | placeholders, always reachable for riders | Cannot be hidden before launch | by design while they are `ComingSoonBody`; revisit at launch |
| 3 | **`AppConfig.baseCommissionRate = 10`** | `lib/core/config/app_config.dart` | Fallback only: `commission_rate_for` and `pricing_rules.commission_base_rate` win when present | ✅ acceptable |
| 4 | **`AppConfig.marketDeliveryFee = 15`, `marketMinOrder = 50`** | same file | Market delivery price is not admin-editable | DEBT-070 |
| 5 | **Tax is never applied** | `PricingRules.taxPct` parsed, no checkout uses it | An admin who sets 14 % sees no change on a receipt | DEBT-071 |
| 6 | **`tax_pct` / `cancellation_fee` / `waiting_fee`** | idem | Same as above — stored, not enforced | DEBT-071 |
| 7 | **COD settlement is wallet-or-cash only** | `shipments_payment_channel_check` | A rider who picked «فيزا» still settles COD; correct, but the channel list is not admin-editable | ✅ by design |

### What was deliberately **not** changed

- **19 of the 22 feature flags in the dashboard do nothing on the device.** This is
  documented in `feature_flags.dart`: only `use_new_shells`, `safety_panel_enabled` and
  `realtime_enabled` are read from the database. A stale `false` row used to replace
  shipped screens with «قيد التطوير», so the rest became local, on-by-default switches.
  Making them remote again would re-introduce that bug. The dashboard still writes them
  (harmless, and ready if the behaviour comes back). Guarded by
  `test/admin_controls_test.dart` → *«only three flags are read from the database»*.
- **The dashboard showed these 19 as if they were live.** The panel description claimed
  «كل مفتاح صف في app_settings يقرأه التطبيق عند بدء التشغيل», which was false. The copy
  now names the three keys that are actually remote (DEBT-073 tracks the remaining
  question of whether the other toggles should be hidden from the dashboard entirely).

---

## 4. Verification performed

| check | command | result |
|---|---|---|
| Dashboard compiles | `cd admin && npm run typecheck` | **pass** (0 errors) |
| Dashboard behaviour | `cd admin && npx vitest run` | **92 passed / 14 files** |
| 15 toggles, all-on/all-off, `X/15`, saved array | `admin/tests/admin_payments.test.tsx` | ✅ 4 |
| Shipment settings read/validate/write | `admin/tests/admin_shipment_settings.test.tsx` | ✅ 6 |
| Flag rows + theme + payment mirrors saved | `admin/tests/settings.test.tsx` | ✅ 6 |
| App reads the same keys | `flutter test test/admin_controls_test.dart` | ✅ 18 |
| Payment plumbing | `flutter test test/payment_matrix_test.dart` | ✅ 23 |

### Manual checks still required (need a browser + a real admin session)

- [ ] Change `per_km` on `/pricing` from 6.5 → 7, re-quote a ride, see the fare move.
- [ ] Disable `motorcycle` in `vehicle_options`, reopen the booking screen, confirm it is gone.
- [ ] Set `font_scale` to 1.2 **and** turn `font_customization_enabled` on, restart the app.
- [ ] Disable five payment methods, reopen a booking form, confirm ten are offered.
- [ ] Disable all fifteen, confirm «لا توجد طرق دفع متاحة — تواصل مع الدعم».
- [ ] Change `shipment_platform_fee_percent` to 20, run a COD delivery, confirm the fee.
