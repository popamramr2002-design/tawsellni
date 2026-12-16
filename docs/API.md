# API — توصّلني

آخر تحديث: 2026-11-27. المصدر: `supabase/APPLY_ALL.sql` (52 ترحيلًا) و`supabase/functions/`.

كل نداء يعتمد على:
- **REST**: `POST {SUPABASE_URL}/rest/v1/rpc/<name>` مع `apikey` و`Authorization: Bearer <jwt>`.
- **Edge**: `POST {SUPABASE_URL}/functions/v1/<name>` مع نفس الترويسات (إلا ما ذُكر).

`{SUPABASE_URL}` = `https://myptlgscewojxsisulwt.supabase.co` في مشروع التطوير.
لا يُشحن `service_role` في التطبيق أبدًا؛ الدوال الإدارية تُنادى بجلسة مستخدم إداري.

---

## 1) المصادقة والملف الشخصي

| RPC | المدخلات | المخرجات | ملاحظات |
| --- | --- | --- | --- |
| `current_role_of(uid)` | `uid uuid` | `user_role` | تُستخدم داخليًا في RLS |
| `is_admin()` | — | `boolean` | تعتمد على `admin_roles` |
| `is_parent()` | — | `boolean` | ولي أمر مربوط بطالب |
| `delete_my_account(p_reason)` | `text?` | `void` | حذف ناعم + جدولة تنقية |
| `admin_restore_account(p_user_id)` | `uuid` | `void` | إداري |
| `purge_deleted_accounts(p_grace_days)` | `int = 30` | عدد الصفوف | إداري/مجدول |

```bash
curl -s "$URL/rest/v1/rpc/delete_my_account" \
  -H "apikey: $ANON" -H "Authorization: Bearer $JWT" \
  -H 'content-type: application/json' -d '{"p_reason":"لم أعد أحتاج الحساب"}'
```

## 2) آمن — 2FA للإدارة

| RPC | المدخلات | المخرجات |
| --- | --- | --- |
| `admin_2fa_status()` | — | `{enabled, recovery_codes_left}` |
| `admin_2fa_begin()` | — | `{secret, otpauth_url}` (يُعرض مرة واحدة) |
| `admin_2fa_confirm(p_code)` | `text` | `{ok, recovery_codes[]}` |
| `admin_2fa_verify(p_code)` | `text` | `{ok}` — يفتح جلسة إدارية |
| `admin_2fa_disable(p_code)` | `text` | `{ok}` |

## 3) الرحلات

| RPC | المدخلات | المخرجات |
| --- | --- | --- |
| `suggest_price(p_service, p_distance_km, p_duration_min)` | `uuid, numeric, numeric` | `numeric(10,2)` — `max(min_fare, base + per_km + per_min)` |
| `eligible_captains_for_ride(p_rider_id, p_ride_id)` | `uuid, uuid` | `captain_id[]` — يحترم `female_driver_only` |
| `count_eligible_captains(p_lat, p_lng, p_female_only, p_radius_meters)` | `float8, float8, bool, int` | `int` |
| `nearby_captains(p_lat, p_lng, p_radius_meters)` | `float8, float8, int = 5000` | `(captain_id, distance_meters)` |
| `captain_set_location(p_lat, p_lng, p_online)` | `float8, float8, bool` | `void` — ترفض `invalid_location` |
| `captain_accept_request(p_request_id, p_price?)` | `uuid, numeric?` | `trips` |
| `accept_offer(p_offer_id)` | `uuid` | `trips` |
| `advance_trip(p_trip_id, p_status)` | `uuid, trip_status` | `trips` |
| `complete_trip(p_trip_id, p_final_price?)` | `uuid, numeric?` | `trips` |
| `cancel_request(p_request_id, p_reason)` | `uuid, text` | `void` |
| `rate_trip(p_trip_id, p_stars, p_comment?)` | `uuid, int, text?` | `void` |
| `verify_ride_pin(p_trip_id, p_pin)` | `uuid, text` | `boolean` |
| `rider_confirm_delivery(p_trip_id)` | `uuid` | `trips` |
| `set_captain_active(p_active)` | `bool` | `void` |
| `refresh_captain_level(p_captain)` | `uuid` | `uuid` |
| `commission_rate_for(p_captain)` / `company_commission_rate()` | `uuid` / — | `numeric` |
| `captain_level_discount(uid)` | `uuid` | `numeric` |

__ملكية الصفوف (تُستخدم في RLS وتُستدعى من التطبيق للتحقق قبل العرض):__
`rider_owns_request(request)`, `captain_has_offer(request)`, `captain_offered_to_rider(captain)`,
`is_trip_counterpart(user)` — كلها `→ boolean`.

```bash
curl -s "$URL/rest/v1/rpc/suggest_price" -H "apikey: $ANON" -H "Authorization: Bearer $JWT" \
  -H 'content-type: application/json' \
  -d '{"p_service":"<service-uuid>","p_distance_km":7.5,"p_duration_min":18}'
# → 43.50
```

## 4) البقالة والسوق

| RPC | المدخلات | المخرجات |
| --- | --- | --- |
| `place_grocery_order(p_items, p_address, p_payment_method, p_delivery_slot?, p_coupon_code?, p_idempotency_key?, p_scheduled_at?, p_notes?)` | `jsonb, jsonb, text, …` | `jsonb` — `{order_id, total, discount, …}` |
| `place_market_order(p_address, p_lat, p_lng, p_delivery_fee, p_items, p_promo?)` | `text, float8, float8, numeric, jsonb, text?` | `market_orders` |
| `validate_promo(p_code, p_subtotal)` | `text, numeric` | `(valid, discount, message)` |

قواعد: كوبون `TAWSEL10` = 10% بحد أقصى **100 ج.م**؛ الأسعار تُحسب على الخادم من
`products.price` — لا يُقبل سعر من العميل. `p_idempotency_key` يمنع الطلب المكرر
عند إعادة المحاولة (`idempotency_claim` / `idempotency_store`).

## 5) المحفظة والمال

| RPC | المدخلات | المخرجات |
| --- | --- | --- |
| `approve_topup(p_id, p_note?)` / `reject_topup(p_id, p_note?)` | `uuid, text?` | `void` |
| `approve_withdrawal(p_id, p_note?)` / `reject_withdrawal(p_id, p_note?)` | `uuid, text?` | `void` |
| `wallet_report(p_user, p_from, p_to)` | `uuid, timestamptz, timestamptz` | `(day, trips, distance_km, gross, commission, top_ups, withdrawals)[]` |
| `platform_report(p_from, p_to)` | `timestamptz, timestamptz` | `(day, trips, distance_km, gross, commission, new_riders, new_captains, …)[]` |
| `monthly_report(p_user, p_month)` | `uuid, timestamptz` | تقرير شهري للكابتن |

## 6) المدرسة

| RPC | المدخلات | المخرجات |
| --- | --- | --- |
| `accept_school_line(p_line)` | `uuid` | `school_lines` |
| `pay_school_invoice(p_invoice, p_method)` | `uuid, text` | `school_invoices` |

## 7) المجتمع والإشعارات

| RPC | المدخلات | المخرجات |
| --- | --- | --- |
| `news_feed(p_user?)` | `uuid?` | منشورات + عدد الإعجابات + `liked_by_me` |
| `toggle_post_like(p_post)` | `uuid` | `boolean` (الحالة الجديدة) |

## 8) الوثائق والتحقق

| RPC | المدخلات | المخرجات |
| --- | --- | --- |
| `review_document(p_document, p_status, p_reason?)` | `uuid, doc_status, text?` | `void` |
| `refresh_docs_verified(p_captain)` | `uuid` | `boolean` |
| `my_captain_verified()` | — | `boolean` |

## 9) الإدارة

`admin_overview()` → ملخص لوحة الإدارة (مستخدمون، رحلات، إيراد اليوم، طوابير).
`admin_2fa_status()` مذكورة أعلاه. أوامر الصيانة: `cleanup_old_data()`
و`purge_deleted_accounts()`. سجل التدقيق يُكتب تلقائيًا بـ`log_audit()` (trigger).

## 10) دوال مساعدة داخلية (ليست API عامًا)

`set_updated_at()`, `fill_comment_author()`, `idempotency_claim()`,
`idempotency_store()`, `log_audit()`, `_base32()`, `_base32_decode()`,
`_totp_at()`, `_totp_match()`, `_recovery_code()`, `_admin_2fa_check()`.
تُستدعى من triggers أو من دوال أخرى؛ لا تُمنح لـ`anon`/`authenticated`.

---

## 11) Edge Functions

كلها `POST` بـJSON ما عدا `health` (`GET`). الأخطاء موحّدة:
`{"error":"<code>"}` مع رمز HTTP مناسب.

| Function | Method | JWT | Body | نجاح | أخطاء |
| --- | --- | --- | --- | --- | --- |
| `request-otp` | POST | لا (`verify_jwt=false`) | `{phone, channel?: "whatsapp"\|"sms"}` | `{sent:true, channel}` | `invalid_phone` 422، `rate_limited` 429 |
| `verify-otp` | POST | لا | `{phone, code}` | `{session:{access_token, refresh_token}}` | `invalid_code` 401، `expired` 410، `rate_limited` 429 |
| `validate-pin` | POST | نعم | `{ride_id, pin}` | `{ok:true}` | `invalid_pin` 401، `ride_not_found` 404 |
| `trigger-sos` | POST | نعم | `{ride_id, lat, lng, note?}` | `{alert_id}` | `invalid_lat`/`invalid_lng` 422 |
| `share-ride` | POST | نعم | `{ride_id, contact_phone}` | `{url}` (رابط تتبّع عام) | `invalid_phone` 422، `ride_not_found` 404 |
| `fraud-check` | POST | نعم | `{ride_id, …}` | `{score, flags[]}` | `rate_limited` 429 |
| `health` | GET | لا | — | `{ok:true, db, version}` | 503 عند تعذّر الاتصال |
| `forager-company-lookup` | POST | نعم | `{domain}` | `{ok:true, company}` | `invalid_domain` 422، `invalid_json` 400، `not_found` 404، `no_credits` 402، `not_configured` 503، `auth_failed`/`account_forbidden` 502، `timeout` 504 |

```bash
# 1) طلب رمز
curl -s "$URL/functions/v1/request-otp" -H "apikey: $ANON" -H 'content-type: application/json' \
  -d '{"phone":"+201000000000","channel":"whatsapp"}'

# 2) تحقق
curl -s "$URL/functions/v1/verify-otp" -H "apikey: $ANON" -H 'content-type: application/json' \
  -d '{"phone":"+201000000000","code":"1234"}'

# 3) PIN الرحلة (بجلسة)
curl -s "$URL/functions/v1/validate-pin" -H "apikey: $ANON" -H "Authorization: Bearer $JWT" \
  -H 'content-type: application/json' -d '{"ride_id":"'"$RIDE"'","pin":"4821"}'

# 4) الصحة
curl -s "$URL/functions/v1/health" -H "apikey: $ANON"
# → {"ok":true,"db":"up","version":"1.0.0"}
```

### 11.1 إعداد Forager (على الخادم فقط)

الدالة `forager-company-lookup` تنادي نقطة الشركة العامة في Forager بالمضيف الرسمي:
`POST https://api-v2.forager.ai/api/{account_id}/datastorage/website_detail_lookup/`
وترسل المفتاح في الترويسة `X-API-KEY`. القيمتان تُقرآن من بيئة الخادم فقط
(`supabase secrets set`)، ولا تُشحنان في تطبيق Flutter:

```ts
// supabase/functions/forager-company-lookup/index.ts
const accountId = Deno.env.get('FORAGER_ACCOUNT_ID'); // من صفحة Profile في Forager
const apiKey = Deno.env.get('FORAGER_API_KEY');        // سرّي: لا يُسجَّل ولا يُعاد في الرد

const response = await fetch(
  `https://api-v2.forager.ai/api/${accountId}/datastorage/website_detail_lookup/`,
  {
    method: 'POST',
    headers: {
      'X-API-KEY': apiKey ?? '',
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ domain: 'example.com' }),
    signal: AbortSignal.timeout(10_000),
  },
);
```

- `FORAGER_ACCOUNT_ID`: رقم الحساب الظاهر في صفحة `https://app.forager.ai/profile`، يوضع في المسار.
- `FORAGER_API_KEY`: مفتاح سرّي من `https://app.forager.ai/keys`، يوضع في الترويسة `X-API-KEY`.
- التكلفة: رصيد واحد (1 credit) لكل نتيجة مطابقة، وصفر عند عدم وجود نتيجة.
- الاختبار المحلي يستخدم ردًّا وهميًا بلا اتصال حقيقي: `cd supabase/functions/forager-company-lookup && deno task test`.

## 12) الأخطاء التي يفهمها التطبيق

| `code` | الرسالة للمستخدم (ARB) |
| --- | --- |
| `network` | `errorNetwork` — «لا يوجد اتصال — تحقق من الإنترنت» |
| `timeout` | `errorTimeout` — «الاتصال بطيء — جرّب مرة أخرى» |
| `server` | `errorServer` — «خطأ في الخادم — نعمل عليه» |
| `session_expired` | `errorSessionExpired` — «انتهت الجلسة — سجّل الدخول من جديد» |
| `unauthorized` / `forbidden` | `errorUnauthorized` / `errorForbidden` |
| `validation` | `errorValidation` (أو رسالة الحقل نفسها) |
| `rate_limited` | `errorRateLimited` — «محاولات كثيرة — انتظر قليلًا» |

التحويل يتم مرة واحدة في `lib/core/errors/app_exception.dart`:
`AppErrors.message(error, context.l10n)` — لا يُعرض `Error 500` ولا stack trace للمستخدم.

## 13) الإصدارات والتغييرات

تغيير أي توقيع RPC يتطلب ترحيلًا جديدًا + تحديث هذا الملف + `docs/CHANGELOG.md`.
