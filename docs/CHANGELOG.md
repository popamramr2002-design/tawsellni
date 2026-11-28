# CHANGELOG — توصّلني

الصيغة: [Keep a Changelog](https://keepachangelog.com/) · الإصدارات تتبع المراحل،
و`pubspec.yaml` يبقى `1.0.0+1` حتى أول إصدار متجر.

---

## v0.4.0 — Phase 12 Part H (2026-11-27)

**i18n + Polish + Documentation. لا ميزات جديدة.**

### Added
- مفوض ترجمة كامل بلا codegen: `AppLocalizations` يقرأ ARB من الأصول، `context.l10n.t(key)`
  مع placeholders وplurals عربية وإنجليزية.
- `lib/core/l10n/app_ar_strings.dart` (مُولَّد من ARB) ليعطي النص العربي متزامنًا في
  أول إطار وفي الاختبارات.
- تبديل اللغة في `/more` مع حفظ في `SharedPreferences` وإعادة بناء فورية.
- خيار «الأرقام العربية ٠١٢٣» (افتراضيًا معطّل) يطبَّق على المال والأعداد.
- `AppErrors.message(error, l10n)` — خريطة code → ARB key + نص عربي احتياطي.
- حارس ضد النصوص المباشرة: `test/i18n_hardcoded_guard_test.dart` + baseline.
- `scripts/gen_l10n_fallback.dart`، و`docs/ARCHITECTURE.md`، `docs/API.md`،
  `docs/TESTING.md`، `docs/CHANGELOG.md`، `docs/FAQ.md`.

### Changed
- 12 شاشة مهاجَرة إلى ARB (auth، الرئيسية، حجز وتتبع الرحلة، السلة/السوق/المنتج/
  تتبع الطلب، `more`)، والنصوص المشتركة في `EmptyState`/`ErrorState`/`RetryButton`.
- 31 اختبارًا جديدًا (17 i18n + 14 Polish/state) → **945**.
- الرسائل التقنية لا تصل للمستخدم: لا `Error 500` ولا كود خام ولا stack trace.

### Fixed
- انهيار الصورة الرمزية في الشاشة الرئيسية عندما يكون اسم المستخدم فارغًا
  (`characters.first` على نص فارغ).
- `debugPrint` في `main.dart` و`backend_connector.dart` و`notification_service.dart`
  استُبدل بـ`AppLogger` (يمسح PII).
- تعارض `TextDirection` بين `intl` و`material_ui`، و`GlobalMaterialLocalizations`
  عبر `material_ui`.

### Security
- لم يُمَس أي ترحيل أو سياسة RLS. **F0.1 (`security_invoker`) كما هو.**

---

## v0.3.0 — Phase 12 Part A–G (2026-11-26 → 2026-11-27)

### Added
- آلة حالة الرحلة الكاملة، PIN، SOS، مشاركة الرحلة، سجل التدقيق، 2FA للإدارة.
- السوق/البقالة: سلة، كوبونات (‏`TAWSEL10` بحد 100 ج.م)، جدولة، idempotency.
- المحفظة والتقارير (`wallet_report`، `platform_report`، `monthly_report`).
- المدرسة: خطوط، اشتراكات، فواتير، قبول ولي الأمر.
- خطط النطاق: PostGIS (`nearby_captains`)، broadcast للمواقع (ADR-002)، ذاكرة مؤقتة (ADR-003).
- لوحة إدارة Next.js: نظرة عامة، طوابير، تقارير، إدارة مستخدمين.
- `supabase/APPLY_ALL.sql` (52 ترحيلًا) + `docs/RLS_LIVE_TESTS.md` + `docs/MANUAL_UI_TEST.md`.
- 918 اختبارًا، 11 golden، 10 سيناريوهات RLS.

### Fixed
- 3 أخطاء حقيقية: تسريب ملكية في عرض، خطأ في احتساب العمولة عند الإلغاء بعد البدء،
  وتكرار طلب عند إعادة المحاولة بلا idempotency key.

---

## v0.2.0 — Phase 6–10 (2026-11-2x)

### Added
- لوحات الكابتن وولي الأمر والإدارة، تتبع حيّ، دردشة الرحلة، التقييم.
- OTP عبر واتساب/SMS (Edge Functions)، تحقق PIN، فحص احتيال، `health`.
- حفظ offline، إعادة محاولة، circuit breaker، مراقبة (`AppLogger` + sink للاختبار).
- وضع تجريبي كامل (`DemoRepository`) يعمل بلا خلفية.

### Changed
- فصل الطبقات: `domain` نقي، `data` يحوّل كل خطأ إلى `AppException`.

---

## v0.1.0 — Phase 1–5 (2026-11-1x)

### Added
- هيكل المشروع، نظام التصميم (ألوان/مسافات/نصوص Cairo)، التنقل بـgo_router.
- تسجيل الدخول بالهاتف، اختيار الدور، MainShell للعميل.
- أول 20 ترحيلًا: المستخدمون، الأدوار، الخدمات، الطلبات، العروض، الرحلات.
- RLS من اليوم الأول + `security_invoker` على كل view.

---

## قادم — Part I (Production)

نشر، مراقبة، نسخ احتياطي، متاجر التطبيقات. لم يبدأ بعد.
