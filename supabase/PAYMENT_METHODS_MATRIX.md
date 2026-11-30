# PAYMENT METHODS MATRIX — 15 methods × 6 services

**Project:** `myptlgscewojxsisulwt`
**Source of truth:** `payment_methods` seed in `0028_payments_extended.sql`, the
`payment_*` mirror columns on `app_settings`, and the per-service `CHECK` constraints.
**Fixes applied by this audit:** [`0055_alpha_audit_fixes.sql`](migrations/0055_alpha_audit_fixes.sql)
(ride, school, market + the grocery RPC) and
[`0056_payment_methods_unify.sql`](migrations/0056_payment_methods_unify.sql)
(grocery, ship, school invoices + `pay_school_invoice`).
**Proof scripts:** [`verify_0056.sql`](verify_0056.sql) (read-only) and
[`test_0056_payment_rpc.sql`](test_0056_payment_rpc.sql) (rolled back).

---

## The fifteen methods

| # | code | label (ar) | kind | row in `payment_methods` | `active` default |
|---|---|---|---|---|---|
| 1 | `vodafone` | فودافون كاش | wallet | ✅ | true |
| 2 | `orange` | أورنج كاش | wallet | ✅ | true |
| 3 | `etisalat` | اتصالات كاش | wallet | ✅ | true |
| 4 | `we` | وي كاش | wallet | ✅ | true |
| 5 | `instapay` | إنستا باي | bank | ✅ | true |
| 6 | `fawry` | فوري | cash | ✅ | true |
| 7 | `visa` | فيزا | card | ✅ | true |
| 8 | `mastercard` | ماستركارد | card | ✅ | true |
| 9 | `meeza` | ميزة | card | ✅ | true |
| 10 | `apple` | آبل باي | card | ✅ | true |
| 11 | `google` | جوجل باي | card | ✅ | true |
| 12 | `cash` | كاش | cash | ✅ | true |
| 13 | `wallet` | محفظة توصّلني | wallet | ✅ | true |
| 14 | `valu` | فاليو | loyalty | ✅ | true |
| 15 | `points` | نقاط المكافآت | loyalty | ✅ | true |

> The names in the original acceptance list (`vodafone_cash`, `loyalty_points`) are the
> **legacy** JSON keys. The catalogue, the `payment_*` columns and the dashboard all use
> the plain codes above. `parseJsonRow` still maps `vodafone_cash → vodafone` so old rows
> keep working.

---

## The matrix

`before → after` = what the **backend constraint** accepted before this audit, and after
`0055`. `✅` = stored without error, `❌` = rejected by a `CHECK` or by an RPC guard.

| # | Method | Ride | Ship | Grocery | School | Market (طازة) | Wallet top-up |
|---|---|---|---|---|---|---|---|
| 1 | `vodafone` | ❌→✅ | ✅→✅ | ❌→✅ | ❌→✅ | ✅→✅ | ✅→✅ |
| 2 | `orange` | ❌→✅ | ✅→✅ | ❌→✅ | ❌→✅ | ✅→✅ | ✅→✅ |
| 3 | `etisalat` | ❌→✅ | ✅→✅ | ❌→✅ | ❌→✅ | ✅→✅ | ✅→✅ |
| 4 | `we` | ❌→✅ | ✅→✅ | ❌→✅ | ❌→✅ | ✅→✅ | ✅→✅ |
| 5 | `instapay` | ❌→✅ | ✅→✅ | ✅→✅ | ❌→✅ | ✅→✅ | ✅→✅ |
| 6 | `fawry` | ❌→✅ | ✅→✅ | ❌→✅ | ❌→✅ | ✅→✅ | ✅→✅ |
| 7 | `visa` | ❌→✅ | ✅→✅ | ✅→✅ | ❌→✅ | ✅→✅ | ✅→✅ |
| 8 | `mastercard` | ❌→✅ | ✅→✅ | ❌→✅ | ❌→✅ | ✅→✅ | ✅→✅ |
| 9 | `meeza` | ❌→✅ | ✅→✅ | ❌→✅ | ❌→✅ | ✅→✅ | ✅→✅ |
| 10 | `apple` | ❌→✅ | ✅→✅ | ❌→✅ | ❌→✅ | ✅→✅ | ✅→✅ |
| 11 | `google` | ❌→✅ | ✅→✅ | ❌→✅ | ❌→✅ | ✅→✅ | ✅→✅ |
| 12 | `cash` | ✅→✅ | ✅→✅ | ✅→✅ | ✅→✅ | ✅→✅ | ✅→✅ |
| 13 | `wallet` | ✅→✅ | ✅→✅ | ✅→✅ | ✅→✅ | ✅→✅ | ✅→✅ |
| 14 | `valu` | ❌→✅ | ✅→✅ | ❌→✅ | ❌→✅ | ✅→✅ | ✅→✅ |
| 15 | `points` | ❌→✅ | ✅→✅ | ❌→✅ | ❌→✅ | ✅→✅ | ✅→✅ |

### What each column actually validates

| column | constraint / guard | before 0055 | after 0055 |
|---|---|---|---|
| Ride | `requests_payment_method_check` (0014) | `cash`, `wallet`, `card` | all 15 (`card` retired — the catalogue has no such code) |
| Ship | `shipments_payment_method_check` (0056) + `shipments_payment_channel_check` (0054) | any string; channel must be `wallet`/`cod`/`prepaid` | all 15; the *settlement channel* stays a three-value enum |
| Grocery | `grocery_orders_payment_method_check` (0056) + `place_grocery_order()` guard (0055) | `cash`, `wallet`, `visa`, `instapay` | all 15 on the table; the RPC additionally requires `payment_methods.active` |
| School | `school_subscriptions_payment_method_check` (0022 → 0055) | `cash`, `wallet` | all 15 |
| School invoices | `school_invoices_payment_method_check` (0056) + `pay_school_invoice()` guard | no constraint; the RPC stamped whatever it was sent | all 15, and the method must be `active` in `payment_methods` |
| Market (طازة) | none on the order — `market_orders` (0001) has **no `payment_method` column**; the money row is the linked `requests` row | — | the method is the one on `requests`, i.e. all 15 since 0055 (DEBT-076: the order itself stores no method) |
| Wallet top-up | `topup_requests` — admin reviews manually | no method constraint | unchanged |

**Before this audit the dashboard could enable fifteen methods and only 2–4 of them
could be stored, depending on the service.** Turning on «فودافون كاش» produced a button
that called an RPC returning `invalid_payment_method`. That is the single most important
fix of this pass.

---

## Runtime behaviour (the app side)

| behaviour | implementation | test |
|---|---|---|
| Reads the enabled set | `PaymentSettingsRepository.load()` → `payment_*` columns, then `payments.value.enabled` | `test/payment_matrix_test.dart` |
| Caches for 5 minutes | `PaymentMethodsCache` (TTL 300 s), `forceRefresh: true` after an admin save | `test/payment_settings_repository_test.dart` |
| Offers only enabled codes | `PaymentMethodSelector` filters `PaymentMethodCatalog.all` | `test/payment_method_selector_test.dart` |
| Falls back when the read **fails** | `cash` + `wallet` only, with a warning line | `test/payment_method_selector_test.dart` |
| Shows a message at **0 enabled** | `payment_no_methods` = «لا توجد طرق دفع متاحة — تواصل مع الدعم» | `test/payment_method_selector_test.dart` |
| Hides COD when `cash` is off | `ShippingBookingScreen` checks `cashEnabled` and falls back to wallet | `test/shipping_cod_selection_test.dart` |
| Writes all three shapes on save | `payment_methods.active`, `payment_<code>` column, `payments.value.enabled` | `admin/tests/admin_payments.test.tsx` |
| Counts enabled methods | `X/15 مفعّلة` badge + enable-all / disable-all | `admin/tests/admin_payments.test.tsx` |

---

## Manual verification on the live database

```sql
-- 1. All fifteen rows exist and are on.
select code, active from public.payment_methods order by sort_order;      -- 15 rows

-- 2. Turn five off through the dashboard, then re-read.
--    (Dashboard → /settings → «طرق الدفع» → disable fawry, valu, points, apple, meeza)
select count(*) filter (where active) from public.payment_methods;        -- 10

-- 3. The app must offer exactly ten.
--    Flutter: wallet → any booking form → «طريقة الدفع» → the sheet shows 10.

-- 4. Drift check: the three stores must agree.
--    Run section 9d of supabase/FULL_AUDIT.sql — every row must show
--    the same boolean in all three columns.

-- 5. Nothing enabled → the app must say so, not invent cash.
--    Disable all fifteen, reopen the booking form:
--    «لا توجد طرق دفع متاحة — تواصل مع الدعم» and no method row.
```

## Known limits

- **No real gateway** is wired for any card or wallet method. Enabling `visa` makes the
  method selectable and storable; it does not charge a card. Alpha can ship this only if
  those methods are labelled «قريباً» or restricted to admin-enabled ones.
- `valu` and `points` have no redemption engine. They are storable codes.
- **طازة orders do not record how they were paid.** `market_orders` has no
  `payment_method` column; the method exists only on the `requests` row it points at.
  An earlier draft of 0055 assumed the column existed and aborted the migration with
  `42703`; that statement is gone. Recorded as DEBT-076.
