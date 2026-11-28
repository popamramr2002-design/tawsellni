# ARCHITECTURE — توصّلني

آخر تحديث: 2026-11-27 (Phase 12 Part H).

## 1) نظرة عامة

```
Flutter app (iOS/Android/Web)
  ├── presentation  → widgets + Riverpod providers
  ├── domain        → entities + قواعد العمل النقية (تسعير، عمولة، تحقق)
  └── data          → repositories (Supabase / demo)
        │
        ├── Supabase Postgres  ← RLS + RPC + triggers
        ├── Supabase Realtime  ← broadcast للمواقع، postgres_changes للصفوف
        ├── Supabase Storage   ← صور/وثائق (buckets خاصة)
        └── Edge Functions     ← OTP، PIN، SOS، مشاركة الرحلة، فحص الاحتيال، health

Next.js admin  → Supabase (service role عبر خادم فقط) + RPCs إدارية
```

## 2) الطبقات

| طبقة | المسار | القاعدة |
| --- | --- | --- |
| Presentation | `features/*/presentation` | لا استدعاء شبكة مباشر؛ تقرأ providers وتتحدث بالـrepository |
| Domain | `features/*/domain` | Dart نقي بلا Flutter، قابل للاختبار بلا محاكي |
| Data | `features/*/data` | كل خطأ يُحوَّل إلى `AppException` (‏`AppErrors.message`) |
| Core | `core/*` | theme، router، l10n، errors، observability، services، widgets مشتركة |

القاعدة الأهم: **الـdomain لا يعرف Supabase**. لذلك تعمل اختبارات التسعير والعمولة
بسرعة وحدها، ويستطيع `DemoRepository` تشغيل التطبيق بلا خلفية.

## 3) إدارة الحالة (Riverpod)

- `Provider` للثوابت والأدوات، `FutureProvider`/`StreamProvider` للقراءات،
  `StateNotifierProvider`/`NotifierProvider` للأفعال.
- `ProviderScope` واحد في `main.dart`؛ الاختبارات تنشئ `ProviderContainer` مع overrides.
- `appGenerationProvider` يعيد بناء `MaterialApp` بالكامل عند ربط/فك مشروع Supabase.
- لا `setState` في الشاشات المعقدة، ولا حالة عامة قابلة للتعديل من الواجهة.

## 4) الملاحة (go_router)

- مسارات معرّفة مركزيا في `core/router/app_router.dart`، وأسماء في `core/router/routes.dart`.
- حراسة: غير المسجَّل → `/login`؛ كابتن غير موثّق → `/docs`؛ تبديل الدور يعيد التوجيه.
- Deep links: `tawsila://ride/<id>` و`tawsila://order/<id>` تُمرَّر إلى `DeepLinkHandler`
  الذي يرفض أي مخطط غريب قبل الوصول للراوتر.
- شِلّات بـ`StatefulShellRoute` (عميل 4، كابتن 4، ولي أمر 3، إدارة 4 تبويبات).

## 5) قاعدة البيانات والترحيلات

- 52 ترحيلًا في `supabase/migrations/`، وملف واحد مولَّد `supabase/APPLY_ALL.sql`
  (يُعاد توليده بـ`bash scripts/build_apply_all.sh`).
- كل جدول يحمل `user_id`/`rider_id`/`captain_id` وRLS تمنع غير المالك.
- **F0.1**: كل view بـ`security_invoker = true` — إسقاطه يفتح بيانات الجميع.
- منطق العمل الحسّاس في RPC (`security definer` مع تحقق صريح من الهوية)، لا في التطبيق.
- PostGIS للاستعلامات المكانية (`nearby_captains`)، وفهارس GiST.

## 6) Realtime

- **مواقع الكباتن**: broadcast على قناة `ride:<id>` (ADR-002) — لا `postgres_changes`
  على جدول المواقع (يكتب كل 3–5 ثوانٍ لكل كابتن).
- **حالة الرحلة/الطلب**: `postgres_changes` على الصف نفسه (تحديثات نادرة).
- عند انقطاع القناة: fallback إلى polling محدود + بانر «وضع محدود — نعرض آخر بيانات محفوظة»،
  ثم إعادة الاشتراك تلقائيًا.
- كل شاشة تفتح قناة واحدة وتغلقها في `dispose`.

## 7) الأمان

| الطبقة | الضابط |
| --- | --- |
| الصفوف | RLS على كل جدول + دوال `rider_owns_request` / `is_trip_counterpart` |
| Views | `security_invoker = true` (F0.1) |
| Edge Functions | `verify_jwt=false` فقط لـ`request-otp`/`verify-otp`، والباقي يتحقق من JWT |
| OTP | 4 أرقام، 5 محاولات، انتهاء بعد دقائق، حد معدل لكل رقم/IP |
| PIN الرحلة | تحقق على الخادم فقط (`validate-pin`)، لا يُقارن في التطبيق |
| الإدارة | `admin_*` RPCs تتحقق من `is_admin`، و2FA إلزامي |
| السجلات | `AppLogger` يمسح الهاتف/الإيميل/التوكن/الإحداثيات قبل الكتابة |
| الأسرار | `service_role` داخل Edge Functions فقط، ولا يُشحن في التطبيق أبدًا |

تفاصيل إضافية: `docs/SECURITY.md`، ونتائج فحص RLS الحيّ في `docs/RLS_LIVE_TESTS.md`.

## 8) i18n

- `lib/l10n/app_ar.arb` + `app_en.arb` هما المصدر (211 مفتاحًا لكل لغة).
- `AppLocalizations` يُحمّل الملف كأصل (`rootBundle`)، و`context.l10n.t('key')` هو النداء.
- `lib/core/l10n/app_ar_strings.dart` **مولَّد** من ARB ليعطي نصوصًا عربية متزامنة
  (أول إطار + الاختبارات): `dart run scripts/gen_l10n_fallback.dart`.
- `test/i18n_test.dart` يفشل إن اختلف الملفان، و`test/i18n_hardcoded_guard_test.dart`
  يمنع زيادة النصوص العربية المباشرة.
- التفاصيل: `docs/I18N.md`.

## 9) قرارات معمارية (ADRs)

| ADR | الموضوع |
| --- | --- |
| [001](ADR/001-scale-5000-drivers.md) | خطة 5,000 كابتن متصل (خطة Supabase والحدود) |
| [002](ADR/002-realtime-broadcast.md) | Broadcast لمواقع الكباتن بدل postgres_changes |
| [003](ADR/003-cache.md) | التخزين المؤقت (ذاكرة + SharedPreferences) وسياسة الإبطال |
| [004](ADR/004-spatial-postgis.md) | PostGIS للبحث المكاني والفهارس |
| [005](ADR/005-security.md) | نموذج الأمان: RLS + RPC + Edge |
| [006](ADR/006-performance.md) | ميزانيات الأداء وقياسها |

## 10) ما لا يفعله هذا المستند

لا يشرح كل شاشة. للواجهات: الكود نفسه + `docs/MANUAL_UI_TEST.md`.
وللواجهات الخلفية بالتفصيل: `docs/API.md`. وللاختبار: `docs/TESTING.md`.

## 11) كتالوج المركبات

خمس مركبات في ثلاث فئات، والفلتر في `getVehicleFilter()`
(`lib/core/logic/tier_detector.dart`) هو مصدر الحقيقة:

| الفئة | المسار | المركبات |
| --- | --- | --- |
| داخل المدينة | `/ride/intra` | `private` · `scooter` · `tricycle` |
| بين المدن/المحافظات | `/ride/inter` | `private` · `van` |
| السفر الطويل | — (فئة `travel`) | `private` · `van` · `bus` |

- الأسعار الأساسية وسعر الكيلومتر في
  `lib/features/rides/domain/ride_vehicles.dart`، وتُبنى عليها
  `RidePricingCalculator` ثم قواعد `pricing_rules`.
- `scooter` و`tricycle` غير معروضين في `inter`/`travel`: غير عمليين على طريق
  سريع.
- مركبات الشحن (`bike`, `tuk_tuk`, `quarter_ton`, `half_ton`, `full_ton`) في
  `lib/features/shipping/domain/ship_pricing.dart` كتالوج منفصل تمامًا، لأنه
  سعات حمولة لا أنواع ركاب.
- النقل المدرسي ليس فئة رحلات: `SchoolVehicle.van`/`sedan` بسعر شهري.

التفاصيل الكاملة (الأسعار، قرار Part J بقبول الخمسة، وما لا يُضاف):
[`VEHICLE_CATALOG.md`](VEHICLE_CATALOG.md).
