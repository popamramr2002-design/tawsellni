# TESTING — توصّلني

آخر تحديث: 2026-11-27. الحالة الحالية: **945 اختبارًا تنجح، 7 مُتخطّاة، 0 فشل**،
`flutter analyze` = **No issues**.

## 1) الوحدات (Unit)

```bash
flutter test                       # الحزمة كاملة (~2.5 دقيقة)
flutter test test/commission_test.dart            # ملف واحد
flutter test --plain-name "كوبون"                 # اختبار واحد
flutter test --coverage            # + coverage/lcov.info
```

تغطي: التسعير والعمولة ومستويات الكابتن، آلة حالة الرحلة، `AppCache` وإبطاله،
`CircuitBreaker`، خريطة الأخطاء، `DeepLinkHandler`، الـfeature flags، وi18n.

## 2) الودجت (Widget)

`pumpWidget` + `ProviderContainer` مع overrides للمستودعات — بلا شبكة ولا محاكي.
أمثلة: `login_widget_test.dart`, `cart_screen_test.dart`, `ride_booking_screen_test.dart`,
`accessibility_semantics_test.dart` (أحجام اللمس والـsemantics)، `rtl_test.dart`
(‏`Directionality` فعلي في الشاشة).

> ملاحظة: التطبيق يستخدم مُفوِّض ترجمة يقرأ ARB من الأصل. عند غياب
> `localizationsDelegates` يعرض `AppLocalizations.of` النص العربي المتزامن
> (‏`kArabicStrings`)، لذلك لا تحتاج معظم الاختبارات إلى `pump` إضافي.
> لاختبار الإنجليزية صراحةً استخدم `_SyncDelegate` كما في `test/i18n_test.dart`.

## 3) Golden

```bash
flutter test test/golden                      # مقارنة بالـbaseline
flutter test test/golden --update-goldens     # إعادة توليد بعد تغيير واجهة/نص
```

11 golden: الشاشة الرئيسية للعميل (نهاري/ليلي/إنجليزي/خدمة أخرى/رحلة جاهزة)
والسوق (فارغ/ممتلئ/بلا منتجات). أي تغيير في النص العربي يظهر هنا — وهذا مقصود.
تُخزَّن الصور في `test/golden/goldens/`.

## 4) RTL وa11y

- `test/rtl_test.dart` — 4 اختبارات: الشاشة الرئيسية، السوق، واتجاه فعلي داخل الودجت.
- `test/accessibility_semantics_test.dart` — تسميات لكل عنصر تفاعلي، وحد أدنى 48dp.
- التقارير اليدوية: `docs/MANUAL_UI_TEST.md` (لا محاكي في CI — DEBT-051).

## 5) i18n

```bash
flutter test test/i18n_test.dart                  # 17 اختبارًا
flutter test test/i18n_hardcoded_guard_test.dart  # حارس النصوص المباشرة
dart run scripts/gen_l10n_fallback.dart           # بعد تعديل app_ar.arb
```

- `i18n_test` يتحقق من تطابق مفاتيح AR/EN، عدم وجود قيمة فارغة، صحة plurals
  العربية (0/1/2/3/11/100)، placeholders، وتنسيق المال والأرقام، ويعرض AR ثم EN
  في ودجت حقيقي، ويحفظ تبديل اللغة.
- الحارس يقارن عدد النصوص العربية المباشرة في `lib/` بـ`test/i18n_hardcoded_baseline.json`
  (161 ملفًا / 2662 نصًا): **الزيادة تفشل، النقص مسموح** — فلا يتراجع الغلاف.

## 6) قاعدة البيانات (RLS وRPC)

```bash
# 1) محليًا (Docker)
supabase start && supabase db reset           # 52 ترحيلًا
# 2) على مشروع التطوير — سكربت جاهز
bash scripts/rls_live_test.sh                 # يستخدم .env.local
```

`docs/RLS_LIVE_TESTS.md` يسرد 10 سيناريوهات: قراءة جار ممنوعة، كابتن غير مُسنَد
ممنوع، أدمن فقط لـ`admin_*`، `security_invoker` على كل view، إلخ.

## 7) الإدارة (Next.js)

```bash
cd admin
npm ci
npm run lint && npm run typecheck
npm test            # vitest
npm run build
npm run test:e2e    # Playwright عبر متصفح Browserless مُدار
```

**Browserless:** `npm run test:e2e` يشغّل `admin/e2e/browserless.smoke.spec.ts`
على متصفح Chrome مُدار لدى Browserless بدل Chromium محلي، فيعمل على أي جهاز بلا
تنزيل متصفحات. المفتاح يُقرأ من `BROWSERLESS_TOKEN` في البيئة أو من
`admin/.env.local` (فارغ في `.env.local.example`، و`.env.local` مستثنى من Git):

```bash
cd admin && BROWSERLESS_TOKEN=... npm run test:e2e   # أو ضعه في admin/.env.local
```

أنشئ المفتاح من https://browserless.io/account. عند وجوده يتصل Playwright بـ
`wss://production-sfo.browserless.io?token=…` عبر CDP (الطريقة الموصى بها في
[quick-start](https://docs.browserless.io/baas/quick-start)) ثم يفتح صفحة عامة
(example.com) ويتحقق من عنوانها؛ وبدونه تُتخطّى الحزمة برسالة واضحة ولا تفشل.
الحزمة تعمل بتسلسل (`workers: 1`) لأن الخطة المجانية تسمح بجلسة واحدة.

## 8) التكامل والحمل

- **Integration**: تتطلب staging + جهاز/محاكي (DEBT-051). السكربتات جاهزة في
  `integration_test/` لكنها **لم تُشغَّل** في هذه الجلسة.
- **k6**: `docs/LOAD_TESTING.md` — يحتاج staging و5,000 كابتن وهمي (DEBT-035، مؤجل).

## 9) ميزانيات الأداء

`docs/PERFORMANCE_BUDGETS.md`: بدء بارد < 3 ثوانٍ، إطار < 16ms، صور < 5MB،
استجابة RPC < 800ms (p95). أي تجاوز يُسجَّل كدين تقني، لا يُتجاهل.

## 10) قبل أي إصدار

```bash
flutter analyze && flutter test && flutter build apk --release
flutter build web --release
(cd admin && npm run build)
```

الأربعة يجب أن تنجح. البناء يفشل عند أول تحذير في `lib/` لأن التحليل نظيف.
