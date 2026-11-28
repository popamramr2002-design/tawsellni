# توصّلني — Tawsellni

تطبيق واحد بوضعين (**عميل** و**كابتن**) لتوصيل الركاب والشحن والطرود والدليفري وماركت طازة في مصر،
مع **لوحة تحكم ويب** للإدارة. الواجهة عربية RTL بهوية الأزرق السماوي — وبالإنجليزية LTR اختياريًا —
والبيانات على **Supabase** (Postgres + RLS + Storage + Realtime)، والخرائط Google Maps،
والدفع خلف واجهة قابلة للتبديل.

> الملف المرجعي `files/prototype/index.html` المذكور في المواصفات لم يكن موجودًا في مساحة العمل،
> لذلك بُنيت الشاشات من وصف المواصفات حرفيًا مع نظام تصميم موحّد في `lib/core/theme`.

---

## 1) المزايا

| المجال | ما يفعله المستخدم |
| --- | --- |
| رحلات | اطلب رحلة (اقتصادي/مميز/فان)، تسعير مسبق، كوبونات، دفع كاش/محفظة، PIN للانطلاق، تتبع مباشر، SOS |
| طلبات وطرود | طلب دليفري/شحنة، عرض سعر، عروض الكباتن، تأكيد التسليم |
| ماركت | تصفح أقسام، سلة، كوبون، دفع، تتبع الطلب |
| مدرسة | رحلات مدرسية، أبناء، فواتير، بلاغات غياب |
| كابتن | التوفر، الطلبات القريبة، الرحلة النشطة، المستويات، المحفظة، السحب، الوثائق |
| مشترك | محفظة، إشعارات، دعم وشكاوى، عناوين، أمان (جهات اتصال طوارئ)، دليل استخدام |
| إدارة | لوحة Next.js: نظرة عامة، مستخدمين، سحب/إيداع، تقارير، محتوى، إعدادات |

## 2) التقنيات

- **Flutter 3.24+ / Dart 3.5+** — Clean Architecture + feature-first، **Riverpod** للحالة، **go_router** للملاحة.
- **Supabase**: Postgres + RLS + Storage + Realtime + Edge Functions (Deno).
- **Firebase Cloud Messaging** للإشعارات فقط.
- **Next.js (App Router) + Tailwind** للوحة الإدارة في `admin/`.
- **i18n بلا codegen**: `lib/l10n/app_ar.arb` + `app_en.arb` تُقرأ كأصل عبر `AppLocalizations`.

## 3) الإعداد (5 خطوات)

1. **الترحيلات**: الصق `supabase/APPLY_ALL.sql` كاملًا في **SQL Editor → Run**
   (52 ترحيلًا + السجل + الفحص في ملف واحد). آخر سطر يجب أن يكون `result = OK`.
2. **Edge Functions**: انشر السبعة (`request-otp`, `verify-otp`, `validate-pin`, `trigger-sos`,
   `share-ride`, `fraud-check`, `health`) مع `verify_jwt=false` لـ`request-otp`/`verify-otp`.
   بديل آلي: `bash scripts/supabase_link.sh` (يقرأ المتغيرات من البيئة فقط).
3. **المفاتيح**: انسخ رابط المشروع والمفتاح العام (anon) إلى `.env` أو من شاشة `/connect` داخل التطبيق.
4. **الاعتماديات**: `flutter pub get` ثم `cd admin && npm ci`.
5. **التشغيل**: `flutter run` (جهاز/محاكي) و`npm run dev` في `admin/`.

> **F0.1 (لا تكسره):** الترحيلات تُنشئ الـviews بـ`security_invoker = true`.
> إسقاط هذا الخيار يفتح بيانات كل المستخدمين — تفاصيله في `docs/SECURITY.md`.

## 4) التشغيل

```bash
flutter run                                  # التطبيق
flutter run --dart-define=ENV=staging        # ضد staging
cd admin && npm run dev                      # لوحة الإدارة على 3000
cd admin && npm run build                    # بناء الإنتاج
```

## 5) الاختبارات

```bash
flutter analyze                  # يجب أن يكون No issues
flutter test                     # وحدة + ويدجت + golden
flutter test test/golden --update-goldens    # بعد تغيير تصميم/نص
flutter test integration_test --dart-define-from-file=/tmp/defines.json  # يحتاج staging وحسابات
```

التفاصيل الكاملة (تغطية، k6، الاختبار اليدوي) في `docs/TESTING.md`.

## 6) البنية

```
lib/
├── core/            # theme, router, l10n, errors, observability, services, widgets
└── features/        # auth, rider_orders, rides, tracking, market, grocery, school,
                     # captain, wallet, profile, safety, support, shipping, docs,
                     # fraud, news, guide, setup
    └── <feature>/   # data / domain / presentation
supabase/
├── migrations/      # 0001…0052
├── functions/       # Edge Functions (Deno)
└── APPLY_ALL.sql    # مولَّد: كل الترحيلات + التحقق
admin/               # Next.js App Router
test/                # 945 اختبارًا
docs/                # ARCHITECTURE, API, TESTING, CHANGELOG, FAQ, SECURITY, ADR/
```

## 7) المساهمة

- فرع لكل تغيير، ورسالة commit بصيغة `type(scope): why` — لا وصفًا لما تغيّر فقط.
- قبل الدفع: `flutter analyze` (0) و`flutter test` (أخضر) و`cd admin && npm run build`.
- أي migration جديدة: أضف الملف في `supabase/migrations/` ثم `bash scripts/build_apply_all.sh`،
  وحافظ على `security_invoker` في كل view.
- تحديث `docs/CHANGELOG.md` و`tech_debt.md` مع كل دفعة.

## 8) الترخيص

مشروع خاص (proprietary) — كل الحقوق محفوظة لمالك المنتج. لا إعادة توزيع بلا إذن مكتوب.
