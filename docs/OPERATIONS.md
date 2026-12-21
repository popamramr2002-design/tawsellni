# دليل التشغيل والعمليات — Tawsellni (توصّلني)

**الإصدار:** 1.0.0+1  
**البيئة:** Flutter 3.24+ / Dart 3.5+، Next.js 16 (App Router)، Supabase، Freebuff Sites  
**الغرض:** مرجع شامل لتشغيل المشروع، وخدماته، وسير عمله، لنقله إلى أداة ذكاء اصطناعي أو فريق جديد.

---

## 1. نظرة عامة على المنتج

**Tawsellni** تطبيق واحد بوضعين (عميل **Rider** وكابتن **Captain**) لتوصيل الركاب والشحن والطرود والدليفري وماركت طازة في مصر، مع لوحة تحكم ويب للإدارة. واجهة عربية RTL (إنجليزية LTR اختيارية). البيانات على Supabase (Postgres + RLS + Storage + Realtime)، الخرائط Google Maps، والدفع خلف واجهة قابلة للتبديل.

**المكونات:**
- `lib/` — تطبيق Flutter (iOS/Android/Web).
- `admin/` — لوحة إدارة Next.js (App Router + Tailwind).
- `supabase/` — ترحيلات، Edge Functions (Deno)، `APPLY_ALL.sql`.
- `test/` — اختبارات Flutter (وحدة + ويدجت + golden + تكامل).
- `docs/` — وثائق معمارية/اختبار/أمان/نشر.

---

## 2. التقنيات (Tech Stack)

| طبقة | التقنية |
| --- | --- |
| تطبيق موبايل/ويب | Flutter 3.24+، Dart 3.5+، Riverpod، go_router |
| لوحة إدارة | Next.js 16.4.1 (App Router)، React 19، Tailwind، TypeScript |
| خلفية | Supabase (Postgres + RLS + Storage + Realtime + Edge Functions Deno) |
| إشعارات | Firebase Cloud Messaging (FCM) |
| خرائط | Google Maps (موبايل)، OpenStreetMap/flutter_map (ويب) |
| مراقبة | Sentry (sentry_flutter) |
| استضافة ويب/إدارة | Freebuff Sites (Cloudflare Workers) |
| APK | GitHub Actions (`build-apk.yml`) |

---

## 3. بنية المستودع

```
repo/
├── lib/                 # Flutter app (core + features)
│   ├── core/            # theme, router, l10n, errors, observability, services, widgets
│   └── features/        # auth, rider_orders, rides, tracking, market, grocery, school,
│                        # captain, wallet, profile, safety, support, shipping, docs,
│                        # fraud, news, guide, setup
├── admin/               # Next.js admin dashboard
├── supabase/
│   ├── migrations/      # 0001…0052
│   ├── functions/       # Edge Functions (Deno)
│   └── APPLY_ALL.sql    # generated: all migrations + verification
├── test/                # Flutter tests (945+)
├── docs/                # ARCHITECTURE, API, TESTING, SECURITY, etc.
├── scripts/             # build_web_pages.sh, build_apply_all.sh, supabase_link.sh
├── web/                 # web assets (_headers)
├── android/, ios/       # native projects
└── .github/workflows/   # build-apk.yml, deploy-admin-web.yml
```

---

## 4. متغيرات البيئة (Environment Variables)

### 4.1 تطبيق Flutter (`.env` أو `--dart-define`)

| المتغير | الوصف | مثال |
| --- | --- | --- |
| `SUPABASE_URL` | رابط مشروع Supabase | `https://<ref>.supabase.co` |
| `SUPABASE_ANON_KEY` | المفتاح العام (anon/publishable) | `eyJ...` |
| `GOOGLE_MAPS_API_KEY` | مفتاح Google Maps (موبايل) | (مقيد بالتطبيق) |
| `ENV` | `production` / `staging` / `development` | `production` |
| `DEMO_MODE` | `true` لاستخدام demo backend | `false` |

> `SUPABASE_URL`/`SUPABASE_ANON_KEY` مفاتيح عامة (محمية بـ RLS). `service_role` لا يُشحن أبدًا.

### 4.2 لوحة الإدارة (`admin/.env.local`)

| المتغير | الوصف |
| --- | --- |
| `NEXT_PUBLIC_SUPABASE_URL` | رابط Supabase |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | anon key |
| (خادم فقط) | `service_role` عبر بيئة الخادم، لا في المتصفح |

### 4.3 Supabase Dashboard (Environment Variables للـ Edge Functions)

تُضبط في Supabase → Functions → Secrets:
- `FORAGER_API_KEY`, `FORAGER_ACCOUNT_ID` (لـ forager-company-lookup)
- أي أسرار إضافية للدوال.

### 4.4 Freebuff Sites (Secrets)

تُضبط في Site → Secrets (أو `sites_setup set_secret`). مثال: `SUPABASE_URL`, `SUPABASE_ANON_KEY` للـ web build.

---

## 5. إعداد قاعدة البيانات (Supabase)

### 5.1 الترحيلات (Migrations)

- 52 ترحيلًا في `supabase/migrations/` (0001…0052).
- ملف واحد مولَّد: `supabase/APPLY_ALL.sql` (كل الترحيلات + السجل + الفحص).
- إعادة التوليد: `bash scripts/build_apply_all.sh`.

**تطبيق الترحيلات (يدوي):**
1. افتح Supabase Dashboard → SQL Editor.
2. الصق محتوى `supabase/APPLY_ALL.sql` كاملًا.
3. Run. آخر سطر يجب أن يكون `result = OK`.

### 5.2 قاعدة أمان (F0.1)

- كل view بـ `security_invoker = true`. إسقاط هذا الخيار يفتح بيانات كل المستخدمين.
- RLS على كل جدول؛ منطق حسّاس في RPC (`security definer` مع تحقق صريح).
- تفاصيل: `docs/SECURITY.md`, `docs/RLS_LIVE_TESTS.md`.

### 5.3 Edge Functions

سبع دوال (Deno) في `supabase/functions/`:
- `request-otp`, `verify-otp` (verify_jwt=false)
- `validate-pin`, `trigger-sos`, `share-ride`, `fraud-check`, `health`

**نشر:**
```bash
bash scripts/supabase_link.sh   # يقرأ المتغيرات من البيئة
# أو يدويًا:
supabase functions deploy request-otp --no-verify-jwt
supabase functions deploy verify-otp --no-verify-jwt
supabase functions deploy validate-pin trigger-sos share-ride fraud-check health
```

---

## 6. تشغيل محلي (Local Development)

### 6.1 تطبيق Flutter

```bash
cd repo
flutter pub get
flutter run                                    # جهاز/محاكي
flutter run --dart-define=ENV=staging           # ضد staging
flutter run -d chrome                          # ويب (hot reload)
```

ربط Supabase (أول مرة): شاشة `/connect` داخل التطبيق أو `.env`.

### 6.2 لوحة الإدارة (Next.js)

```bash
cd repo/admin
npm ci
npm run dev          # http://localhost:3100 (أو 3000 per docs)
```

### 6.3 متطلبات предварительные

- Flutter SDK ≥ 3.24
- Node.js + npm
- Supabase CLI (للترحيلات/الدوال)
- Android SDK / Xcode (للبناء الأصلي)

---

## 7. البناء (Build)

### 7.1 Flutter (موبايل)

```bash
flutter build apk --release
flutter build ios --release
```

### 7.2 Flutter Web

```bash
bash scripts/build_web_pages.sh
# أو يدويًا:
flutter pub get
flutter build web --release --base-href / \
  --dart-define=ENV=production \
  --dart-define=DEMO_MODE=false \
  --dart-define=SUPABASE_URL="$SUPABASE_URL" \
  --dart-define=SUPABASE_ANON_KEY="$SUPABASE_ANON_KEY"
cp web/_headers build/web/_headers
```

الإخراج: `build/web`.

### 7.3 لوحة الإدارة

```bash
cd admin
npm run typecheck
npm run build
```

---

## 8. الاختبارات (Testing)

```bash
# Flutter
flutter analyze                  # يجب: No issues
flutter test                    # وحدة + ويدجت + golden
flutter test test/golden --update-goldens   # بعد تغيير تصميم/نص
flutter test integration_test --dart-define-from-file=/tmp/defines.json  # staging + حسابات

# Admin
cd admin
npm test                        # vitest (105 tests)
npm run typecheck               # tsc --noEmit
```

التفاصيل: `docs/TESTING.md`, `docs/COMPREHENSIVE_TEST_PLAN.md`.

---

## 9. النشر (Deployment)

### 9.1 لوحة الإدارة (Freebuff Sites / Next.js)

الخطوات (بالترتيب):
1. `cd admin && npm run typecheck && npm test && npm run build`
2. `sites_setup prepare_next` (projectDirectory = admin/) → يُنشئ `freebuff-sites-build/manifest.json`.
3. `npm run verify:sites` (يجب أن ينجح).
4. `sites deploy` (preview ثم production) باستخدام manifestPath.

**Site ID:** `b5f103bf-a554-4ca5-9ecb-06c8e0997775`  
**URLs:**
- Production: https://tawsellni-admin-shzdd6.freebuff.site
- Preview: https://tawsellni-admin-shzdd6-preview.freebuff.site

### 9.2 تطبيق الويب (Freebuff Sites / Flutter Web)

1. `flutter build web --release ...` (انظر 7.2).
2. إزالة الملفات المخفية/`.map` من `build/web` (`.last_build_id`, `.gitkeep`, `*.map`).
3. `sites deploy` (preview ثم production) باستخدام `sites_manifest.json` (assetsDirectory = `build/web`).

**Site ID:** `739ab387-10a4-435f-afb5-b5ae590cbb04`  
**URLs:**
- Production: https://tawsellni-web-imns56.freebuff.site
- Preview: https://tawsellni-web-imns56-preview.freebuff.site

### 9.3 APK (GitHub Actions)

- Workflow: `.github/workflows/build-apk.yml`.
- Push إلى `main` يشغّل البناء. GitHub push موقوف حاليًا (تحقق البريد).
- APK (بناء قديم): https://tawsellni-apk-download-ccsxsx.freebuff.site

---

## 10. الخدمات والتكاملات (Services)

### 10.1 Supabase
- Postgres + RLS + Storage (buckets خاصة: `documents`) + Realtime + Edge Functions.
- Realtime: broadcast على `ride:<id>` للمواقع؛ `postgres_changes` لحالة الرحلة/الطلب.
- Storage: صور/وثائق في `documents/<uid>/...`.

### 10.2 Google Maps
- موبايل: `geolocator`, `geocoding`, `flutter_map`/OSM tiles.
- مفتاح `GOOGLE_MAPS_API_KEY` مقيد بالتطبيق + Directions/Geocoding APIs.

### 10.3 Firebase Cloud Messaging (FCM)
- إشعارات Push (موبايل). Web: غير مُعد (VAPID) — إشعارات in-app فقط.

### 10.4 Sentry
- `sentry_flutter` لمراقبة الأخطاء. DSN في `lib/core/observability/`.

### 10.5 الدفع (Payments)
- واجهة قابلة للتبديل (`PaymentGateway`). كاش/محفظة. إعدادات في لوحة الإدارة.

---

## 11. الأدوار (Roles)

| الدور | الوصف |
| --- | --- |
| `rider` | راكب (طلب رحلات/طرود/ماركت/مدرسة) |
| `captain` | كابتن (توصيل، وثائق، مركبات، محفظة) |
| `parent` / `guardian` | ولي أمر (أبناء، فواتير مدرسة) |
| `artisan` | صنايعي |
| `delivery_agent` | مندوب توصيل |
| `admin` | إدارة (لوحة تحكم) |

**تبديل الدور:** `user_roles` + `role_activation_requests`. الأدوار قيد المراجعة/مرفوضة تُحفظ في الملف الشخصي.

---

## 12. سير العمل الرئيسي (Key Workflows)

### 12.1 مصادقة (Auth)
- OTP 4 أرقام، 5 محاولات، انتهاء بعد دقائق، حد معدل لكل رقم/IP.
- Edge Functions `request-otp`/`verify-otp` (verify_jwt=false).
- Deep links: `tawsila://ride/<id>`, `tawsila://order/<id>`.

### 12.2 رحلة (Ride Lifecycle)
- طلب رحلة (اقتصادي/مميز/فان) → تسعير مسبق → كوبونات → دفع (كاش/محفظة) → PIN للانطلاق → تتبع مباشر → SOS.
- `validate-pin` على الخادم فقط.
- حالة الرحلة عبر `postgres_changes`.

### 12.3 طلبات/طرود (Delivery/Parcels)
- طلب دليفري/شحنة → عرض سعر → عروض الكباتن → تأكيد التسليم.

### 12.4 ماركت (Market)
- تصفح أقسام → سلة → كوبون → دفع → تتبع الطلب.

### 12.5 مدرسة (School)
- رحلات مدرسية، أبناء، فواتير، بلاغات غياب. `SchoolVehicle.van/sedan`.

### 12.6 محفظة (Wallet)
- رصيد، عمولات، سحب (PayoutDetails)، حد أدنى للسحب.

### 12.7 وثائق/مركبات (Docs & Vehicles) — مُحدَّث
- **رفع مركبة:** لا تُحفظ مركبة جديدة إلا بعد رفع صورها (أمامية، خلفية، لوحة الأرقام).
- **التفعيل:** مركبة واحدة نشطة (تفعيل واحدة يلغي تفعيل البقية).
- **المراجعة (Admin):** pending docs مُجمّعة حسب المستخدم (بطاقة واحدة لكل مستخدم مع approve/reject لكل مستند).
- **المركبات (Captain screen):** معتمدة/قيد المراجعة مفصولة، مجمّعة حسب نوع المركبة مع عناوين فرعية وعدد، زر تفعيل/إلغاء تفعيل، زر إضافة مركبة جديدة.
- **الوثائق (Captain):** رخصة قيادة، رخصة مركبة، صور، status approved/pending/rejected.

### 12.8 إشعارات (Notifications)
- FCM (موبايل) + in-app rows. "إشعارات جديدة" في لوحة الإدارة (pending items).

### 12.9 دعم/شكاوى (Support/Complaints)
- تذاكر دعم، شكاوى، ملاحظات إدارية.

---

## 13. معمارية التطبيق (Architecture)

- **Clean Architecture + feature-first**: `data/domain/presentation` per feature.
- **Riverpod** للحالة؛ `go_router` للملاحة.
- **Domain نقي** (Dart بلا Flutter) → اختبارات سريعة.
- **i18n بلا codegen**: `app_ar.arb` + `app_en.arb` → `AppLocalizations` (rootBundle). `app_ar_strings.dart` مولَّد.
- **Realtime**: broadcast للمواقع، `postgres_changes` للصفوف.
- **Deep links**: `DeepLinkHandler` يرفض المخططات الغريبة.
- **Shells**: `StatefulShellRoute` (عميل 4، كابتن 4، ولي أمر 3، إدارة 4).

---

## 14. أمان (Security)

| طبقة | الضابط |
| --- | --- |
| الصفوف | RLS على كل جدول + `rider_owns_request` / `is_trip_counterpart` |
| Views | `security_invoker = true` (F0.1) |
| Edge Functions | `verify_jwt=false` فقط لـ OTP، والباقي يتحقق من JWT |
| OTP | 4 أرقام، 5 محاولات، انتهاء بعد دقائق، حد معدل |
| PIN الرحلة | تحقق على الخادم فقط (`validate-pin`) |
| الإدارة | `admin_*` RPCs تتحقق من `is_admin`، 2FA إلزامي |
| السجلات | `AppLogger` يمسح PII (هاتف/إيميل/توكن/إحداثيات) |
| الأسرار | `service_role` داخل Edge Functions فقط |

---

## 15. استكشاف الأخطاء (Troubleshooting)

| عرض | سبب |
| --- | --- |
| `flutter: command not found` (CI) | build command ليس `bash scripts/build_web_pages.sh` |
| صفحة فارغة، 404 لـ `main.dart.js` | `--base-href` ليس `/` |
| صفحة فارغة، `Failed to fetch` Supabase | `SUPABASE_URL`/`SUPABASE_ANON_KEY` مفقودة، أو redirect URL غير مُعد |
| bundle قديم بعد deploy | `_headers` غير منشور — تحقق من `build/web/_headers` |
| build timeout | clone SDK + cold pub get؛ أعد المحاولة |
| `verify:sites` فشل | `freebuff-sites-build` أقدم من `.next`/`.open-next`؛ أعد `prepare_next` |
| RLS يسرّب بيانات | تحقق من `security_invoker = true` في views |

---

## 16. مشاكل معروفة (Known Issues)

- 3 فشل في `test/vehicle_management_test.dart` (نص مكرّر في fleet tile + detail card؛ حالة فارغة punctuation؛ خطأ قراءة message) — موجودة قبل التعديلات (pre-existing).
- GitHub push موقوف (تحقق البريد) → APK غير مُحدَّث.
- FCM Web غير مُعد (VAPID) → إشعارات push صامتة على الويب.
- `flutter_local_notifications` لا يدعم الويب.

---

## 17. روابط (Links)

| المورد | الرابط |
| --- | --- |
| Admin (prod) | https://tawsellni-admin-shzdd6.freebuff.site |
| Admin (preview) | https://tawsellni-admin-shzdd6-preview.freebuff.site |
| Web (prod) | https://tawsellni-web-imns56.freebuff.site |
| Web (preview) | https://tawsellni-web-imns56-preview.freebuff.site |
| APK (قديم) | https://tawsellni-apk-download-ccsxsx.freebuff.site |

---

## 18. مراجع (References)

- `docs/ARCHITECTURE.md` — معمارية
- `docs/API.md` — واجهات خلفية
- `docs/TESTING.md` — اختبارات
- `docs/SECURITY.md` — أمان
- `docs/WEB_DEPLOYMENT.md` — نشر الويب
- `docs/STAGING_SETUP.md` — إعداد staging
- `docs/VEHICLE_CATALOG.md` — كتالوج المركبات
- `docs/I18N.md` — تدويل
- `docs/BACKUP_DR.md` — نسخ احتياطي
- `docs/CHANGELOG.md` — سجل تغييرات
- `admin/DEPLOYMENT.md` — نشر الإدارة

---

*آخر تحديث: 2026-12-21*
