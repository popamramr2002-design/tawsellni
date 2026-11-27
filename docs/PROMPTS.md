# برومتات التنفيذ — توصّلني

ستة برومتات مرتّبة، كل واحد يُرسل بعد الموافقة على تقرير سابقه. لا يُنفَّذ برومت
قبل الذي قبله: كل واحد يفترض أن الترحيل والشاشات السابقة مطبَّقة.

| # | البرومت | المخرج | يعتمد على |
|---|---------|--------|-----------|
| 1 | Performance Index Audit + Migration 0034 | 0034 + AUDIT + tests | Step 7 |
| 2 | Step 8 — Grocery + Cart + Checkout | 0035 + 4 شاشات + tests | 0034 |
| 3 | Step 9 — School + Parent | 0036 + 8 شاشات + tests | 0035 |
| 4 | Step 10 — Captain Screens | 0037 + 5 شاشات + tests | 0036 |
| 5 | Step 11 — Admin Console (Next.js) | 0038 + صفحات الأدمن | 0037 |
| 6 | Phase 12 — Backend Integration | تطبيق + تحقق + إغلاق الديون | 0038 + وصول DB |

قواعد ثابتة في كل برومت:

- **التحقق أولًا**: اقرأ الكود الفعلي واعرض ما قرأته قبل أن تكتب سطرًا.
- **لا تخمين ولا نسخ قوائم جاهزة**: كل جدول/عمود/مسار يُثبت من الملفات.
- **لا فهرس بدون مبرر**: كل فهرس له استعلام خلفه وتعليق سبعة حقول.
- **لا commit / لا push / لا نشر / لا أسرار في الكود أو الرد.**
- **الإبلاغ**: ما اختُبر فعلًا، وما لم يُختبر، وما هو مفترض.

---

## البرومت 1 — Performance Index Audit & Migration 0034

```text
التالي

Step 7 مكتمل. قبل Step 8 ننشئ الفهارس بشكل منهجي.

⚠️ migration 0033 يشمل فهارس جزئية على shipments و shipment_checkpoints.
Migration 0034 يجب ألا يكررها.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
TASK: Performance Index Audit & Migration 0034
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

المرحلة 1 — Audit (لا تكتب migration بعد):
1) اقرأ كل repositories + RLS policies 0023→0033
2) اقرأ المخطط الكامل + الفهارس الموجودة (0030 + 0033)
3) لكل استعلام: الملف:السطر + الجدول + الأعمدة + التكرار

المرحلة 2 — Audit Report:
جدول: | # | المصدر | الجدول | الأعمدة | نوع | التكرار | الأولوية |
+ 3 أقسام: ✅ موجودة / ⚠️ ناقصة / ❌ زائدة

المرحلة 3 — Migration 0034_performance_indexes.sql:
لكل فهرس تعليق سبعة حقول (INDEX / Table / Columns / Type / Reason /
Source / Priority) ثم:
CREATE INDEX IF NOT EXISTS idx_<table>_<cols> ON public.<table> (<cols>);

قواعد:
- لا تكرر 0030 أو 0033
- Composite: الأكثر انتقائية أولًا
- Partial: WHERE status IN (...)
- بحث عربي: GIN + pg_trgm
- لا CONCURRENTLY + TODO للجداول > 100K صف
- الأسماء: idx_<table>_<cols>

المرحلة 4 — supabase/verify_indexes.sql:
قائمة الفهارس + الأحجام + إحصاءات الاستخدام + الفهارس غير المستخدمة +
فحص التكرار.

المرحلة 5 — supabase/INDEX_STRATEGY.md:
جدول Audit + قائمة الفهارس بالأولوية + لماذا لا CONCURRENTLY + متى نراجع
+ كيف نستخدم EXPLAIN ANALYZE.

المرحلة 6 — test/migration_0034_test.dart:
- كل CREATE INDEX له IF NOT EXISTS
- كل فهرس له تعليق Priority + Reason
- لا DROP INDEX، لا فهرس مكرر من 0030/0033
- كل RLS policy لها فهرس، وكل FK رئيسي له فهرس

بعد الانتهاء: Audit + Migration + verify_indexes + INDEX_STRATEGY + tests +
المبررات المرفوضة. انتظر "التالي".
```

---

## البرومت 2 — Step 8: Grocery + Cart + Checkout

```text
التالي

تقييم Indexes: ممتاز. Migration 0034 نظيف، كل فهرس له مبرر. DEBT-014 موثقة.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Phase B — Step 8: Grocery + Cart + Checkout (4 شاشات)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

الهدف: 4 شاشات لخدمة السوبر ماركت بدل Placeholder، بنفس نمط Steps 6–7.

GroceryHomeScreen (/grocery): AppBar + عدّاد سلة، بحث بمهلة 300ms، شرائح
6 أقسام، شبكة منتجات بعمودين، زر "+"، Loading/Error/Empty.
ProductDetailScreen (/grocery/product/:id): صورة + اسم + وصف + سعر/وحدة +
عدّاد كمية + "أضف للسلة" + منتجات مشابهة.
CartScreen (/cart): بنود + حذف، حالة فارغة، كود خصم، ملخص (منتجات +
توصيل 15 + خدمة 3 − خصم = إجمالي)، CTA ثابت.
CheckoutScreen (/checkout): عنوان، موعد توصيل، ملاحظات، طرق الدفع، ملخص،
CTA ثابت، وحالة نجاح.

قواعد:
- علم واحد grocery_enabled (default false).
- domain: product_model, cart_model, order_model, coupon_model.
- data: GroceryRepository + Demo (6 أقسام/20 منتجًا/3 أكواد/طلبان) + Supabase hooks.
- providers: repository، products(family)، productById، search، cart (Notifier
  + SharedPreferences)، checkout (StateNotifier).
- Migration 0035: grocery_categories, grocery_products, grocery_orders
  (items jsonb) + RLS + فهارس بمبرر + seed + realtime محمي.
- لا تلمس market_screen / cart_sheet / product_card.
- Loading + Error + Empty + Keys + Semantics + RTL + أرقام عربية.

اختبارات: 8+ لكل من home / detail / cart / checkout / cart_model.
tech_debt.md: DEBT-015 (demo + عناوين ثابتة)، DEBT-016 (سلة على الجهاز)،
DEBT-017 (كوبون محلي).

بعد الانتهاء: flutter analyze + flutter test + Migration 0035 + DEBTs.
انتظر "التالي".
```

---

## البرومت 3 — Step 9: School + Parent

```text
التالي

تقييم Step 8: ممتاز. 4 شاشات grocery تعمل في demo، سلة محفوظة محليًا،
0035 نظيف.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Phase C — Step 9: School Transport + Parent Dashboard (8 شاشات)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

⚠️ التحقق أولًا: اقرأ lib/features/school/ كاملًا، و0022 + 0027، وDemoStore،
ومسارات /school و/parent في routes.dart وstep2_routes.dart، ثم أبلغ بما هو
موجود وما هو ناقص. القاعدة: وسّع الموجود ولا تكرره.

① SchoolHomeScreen (/school): بطاقة المدرسة/الخدمة، بطاقات الأبناء مع حالة
   اليوم (بانتظار/في الحافلة/في المدرسة/في المنزل/غائب) ومعلومات الخط
   والكابتن، اختصارات: تسجيل طالب، الفواتير، تسجيل غياب، تتبع.
② AddStudentScreen (/school/add-student): صورة اختيارية، الاسم، الصف،
   المدرسة/الخط، فصيلة الدم وملاحظات طبية، عنوان الاستلام من الخريطة،
   جهتا طوارئ بتحقق 11 رقمًا، خطة (شهري/فصلي/سنوي) وسعرها، ثم حفظ.
③ StudentTrackingScreen (/school/tracking/:id): حالة الرحلة الآن، الكابتن
   والمشرفة بأرقام الاتصال، تقدم اليوم، زر SOS، وإعادة تحميل.
   (لا خريطة حيّة بدون مصدر موقع — وثّق ذلك في DEBT.)
④ InvoicesScreen (/school/invoices): إجمالي مستحق، فلاتر الكل/غير مدفوعة/
   مدفوعة، بطاقات فواتير بحالة متأخرة، دفع عبر PaymentMethodSelector.
⑤ AbsenceReportScreen (/parent/absence/:studentId): التاريخ (اليوم أو
   7 أيام للخلف)، السبب، ملاحظات، إبلاغ المدرسة/المشرفة، تحقق ومنع التكرار.
⑥ SchoolTripScreen (/captain/school-trip/:id): الخط + المشرفة + قائمة
   الطلاب مع صعود/نزول/غياب، شريط تقدم، إنهاء الرحلة.
⑦ ParentDashboardScreen (/parent/dashboard): الأبناء، المستحق، آخر غياب،
   اختصارات، ورابط المحادثة.
⑧ ParentChatScreen (/parent/chat/:routeId): رسائل الخط مع المشرفة/الكابتن،
   ردود سريعة، إرسال.

قواعد:
- 3 أعلام default false: school_parent_enabled، school_tracking_enabled،
  school_captain_enabled؛ كل مسار يعود لـPlaceholderScreen عند الإطفاء
  (و/school يعود لشاشة الاشتراكات الحالية).
- domain: student, school_invoice, absence_report, student_trip, parent_message.
- data: توسيع SchoolRepository بـ students/addStudent/studentById/
  studentTrip/invoices/payInvoice/reportAbsence/captainRun/markAttendance/
  messages/sendMessage — demo + Supabase hooks.
- Migration 0036: أعمدة students الناقصة (blood_type, medical_notes,
  pickup_*, entrance_photo_url, emergency_contacts, line_id)، بيانات
  المشرفة على school_routes، جدولا absence_reports وschool_attendance،
  RLS لكل منهما، وفهارس بمبرر + استعلام تحقق.
- لا تلمس school_transport_screen / school_booking_screen /
  captain_school_screen (تُستدعى لا تُعاد كتابتها).
- Loading + Error + Empty + Keys + Semantics + RTL + أرقام عربية.

اختبارات: 8+ لكل شاشة + نماذج + migration_0036 (بنية SQL).
tech_debt.md: DEBT-018 (بيانات demo)، DEBT-019 (لا تتبع موقع حقيقي)،
DEBT-020 (دور ولي الأمر).

بعد الانتهاء: flutter analyze + flutter test + Migration 0036 + DEBTs.
انتظر "التالي".
```

---

## البرومت 4 — Step 10: Captain Screens

```text
التالي

تقييم Step 9: ممتاز. 8 شاشات مدرسية، 0036 نظيف، DEBT-018/019/020 موثقة.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Phase D — Step 10: Captain Screens (5 شاشات)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

⚠️ التحقق أولًا: اقرأ lib/features/captain/ كاملًا (home, active_trip,
mode, scheduled, route_preview, levels, profile, widgets)، وطرق
data/captain_repository.dart (nearbyRequests, scheduledRequests, setActive,
profile, levels, violations, submitOffer, acceptRequest, advanceTrip,
completeTrip, pushLocation, activeTrip, ratings, earnings)،
وdomain/entities/captain_models.dart، وdomain/commission.dart،
وlib/features/wallet/presentation/withdraw_screen.dart،
وlib/features/docs/domain/entities/captain_document.dart.
القاعدة: لا تعِد بناء active_trip أو captain_home — وسّعهما.

① PinEntryScreen (/captain/pin/:id): 4 خانات، تحقق عبر المستودع، 3 محاولات
   ثم قفل مؤقت، نجاح → /captain/trip/:id.
② CaptainVehicleScreen (/captain/vehicle): بيانات المركبة + الصور +
   المستندات وحالة كل مستند (معتمد/قيد المراجعة/مرفوض + السبب).
   Read-only بعد الاعتماد.
③ CaptainStatsScreen (/captain/stats): فترة (اليوم/7/30)، أرباح، رحلات،
   معدل قبول، ساعات الذروة، متوسط التقييم وآخر التقييمات — الحساب في
   المستودع لا في الشاشة، وبلا حزم رسم جديدة.
④ WithdrawScreen (/captain/withdraw): تحقق أولًا هل withdraw_screen الحالي
   يغطيه؛ إن كان يغطيه اربط المسار فقط. الرصيد، الحد الأدنى، المبلغ، الطريقة،
   تأكيد، وسجل آخر العمليات.
⑤ ActiveTripScreen — إكمال الناقص: شريط الحالات، زر لكل انتقال صالح،
   PIN قبل البدء، pushLocation كل 5 ثوانٍ أثناء started، وملخص الأجرة
   والعمولة عند الإنهاء.

Migration 0037: تحقق من المخطط ثم أضف الناقص فقط (pin_attempts /
pin_locked_until إن لم يوجدا، withdrawal_requests، أعمدة صور المركبة) +
RLS + فهارس بمبرر.
أعلام: captain_pin_enabled، captain_vehicle_enabled، captain_stats_enabled،
captain_withdraw_enabled (default false) + enable_feature_flags.sql.

اختبارات: 8+ لكل شاشة + النماذج.
tech_debt.md: DEBT-021 (PIN في demo)، DEBT-022 (إحصاءات في العميل)،
DEBT-023 (الموقع في المقدمة فقط).

بعد الانتهاء: analyze + test + 0037 + DEBTs. انتظر "التالي".
```

---

## البرومت 5 — Step 11: Admin Console (Next.js)

```text
التالي

تقييم Step 10: ممتاز. رحلة الكابتن مكتملة، 0037 نظيف، DEBT-021/022/023.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Phase E — Step 11: Admin Console (Next.js)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

⚠️ التحقق أولًا: اقرأ admin/package.json (Next 15، React 19، منفذ 3100)،
وadmin/app/layout.tsx، وadmin/lib/**، وadmin/components/**، والصفحات
الموجودة (captains, complaints, documents, finance, levels, login, market,
market-zones, news, payments, reports, schools, service-art, settings)،
وطريقة حماية الصفحات وis_admin() في الترحيلات. لا صفحة مكرّرة.

الهدف: لوحة تُشغّل التطبيق بلا SQL يدوي، عربية وRTL، وبـRLS الإدارة فقط.

الصفحات المفقودة:
① /services CRUD للخدمات (ride, ship, grocery, school, market)
② /pricing كل معاملات التسعير في شاشة واحدة مع تحقق نطاقات
③ /vehicles مراجعة مركبات الكباتن (approve/reject + سبب)
④ /locations محافظات وأحياء + إحداثيات + تفعيل
⑤ /users قائمة وبحث ودور وحجب (بلا أي سر أو توكن)
⑥ /orders مراقبة حيّة لـ rides + shipments + grocery_orders بفلاتر
⑦ /coupons رموز خصم: نسبة/مبلغ، حد أدنى، صلاحية، تفعيل
⑧ /emergency تنبيهات SOS وحالة المعالجة
⑨ /grocery تصنيفات ومنتجات البقالة (stock/active)
⑩ /school-routes مسارات المدارس: سعة، مشرفة، كابتن، سعر

قواعد:
- Server Components للقراءة، Route Handlers/Server Actions للكتابة.
- لا service_role في المتصفح؛ NEXT_PUBLIC_SUPABASE_URL و
  NEXT_PUBLIC_SUPABASE_ANON_KEY فقط، وكل كتابة محمية بـis_admin().
- تأكيد قبل الحذف/التعطيل، ولا حذف صلب لبيانات مرتبطة.
- جدول + بحث + فلاتر + ترقيم keyset، وLoading/Empty/Error لكل صفحة.
- RTL + خط عربي + أرقام وتواريخ متسقة مع التطبيق. بلا حزم جديدة.

Migration 0038: view/RPC للـKPIs + audit_log إن لم يوجد + أعمدة ناقصة فقط،
RLS، وفهارس بمبرر.

التحقق: npm ci ثم npm run lint ثم npm run build، وتشغيل next dev -p 3100
والتأكد من الاستجابة؛ وأبلغ أن جلسة الأدمن الحقيقية لم تُختبر.
tech_debt.md: DEBT-024 (لا سجل تدقيق كامل)، DEBT-025 (لا تصدير CSV)،
DEBT-026 (لا E2E للوحة).

بعد الانتهاء: lint + build + الصفحات + 0038 + DEBTs. انتظر "التالي".
```

---

## البرومت 6 — Phase 12: Backend Integration Sprint

```text
التالي

تقييم Step 11: ممتاز. اللوحة تبني، 0038 نظيف، DEBT-024/025/026.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Phase F — Phase 12: Backend Integration (بلا ميزات جديدة)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

⚠️ التحقق أولًا:
- tech_debt.md كاملًا في جدول: البند | الحالة | ما يلزم للإغلاق | يحجب الإطلاق؟
- عدد الترحيلات الفعلي وverify_migrations.sql وscripts/build_apply_all.sh
- supabase/enable_feature_flags.sql
- supabase/functions/*: request-otp، verify-otp، share-ride، trigger-sos،
  validate-pin — ماذا تفعل ومن يستدعيها فعلًا
- demo_store.dart، demoModeProvider، supabase_providers.dart

① تطبيق المخطط: bash scripts/build_apply_all.sh ثم لصق APPLY_ALL.sql في
   Dashboard → SQL Editor → Run، ثم تشغيل verify_migrations.sql وإبلاغ
   النتيجة الحقيقية (عدد الترحيلات، RLS، الفهارس، الجداول).
② الأعلام: enable_feature_flags.sql، وترتيب تشغيل مقترح مع smoke test لكل
   علم قبل تفعيله (use_new_shells آخرًا).
③ وصل المستودعات: demo عند غياب المشروع وSupabase عند وجوده، بلا تغيير في
   التوقيعات؛ وإصلاح فروق الأنواع في fromMap/toInsert لا في الشاشات.
④ RLS Matrix بأربعة أدوار (راكب/كابتن/ولي أمر/أدمن): قراءة/إدراج/تعديل/حذف،
   بما فيها محاولة قراءة صفوف مستخدم آخر (يجب أن تفشل) + رموز الأخطاء.
⑤ Realtime: تحديثان متزامنان، واختبار fallback التحديث الدوري عند إطفاء
   realtime_enabled.
⑥ Edge Functions: تحقق من الحاجة الفعلية؛ لا طباعة أسرار؛ وأبلغ إن كان
   النشر يحتاج CLI/توكن غير متاحين (ولا تحاول تسجيل الدخول).
⑦ EXPLAIN ANALYZE لكل استعلام CRITICAL: قبل/بعد، والفهارس غير المستخدمة،
   وإغلاق DEBT-014 بأرقام فعلية.
⑧ إغلاق الديون: حالة لكل بند (مغلق/مفتوح + السبب)، ولا بند يُحذف بلا إغلاق.
⑨ E2E يدوي موثّق: راكب → كابتن → PIN → رحلة → دفع/تقييم؛ شحنة → تتبع؛
   بقالة → سلة → دفع؛ ولي أمر → طالب → فاتورة → غياب؛ كابتن → سحب → finance.

قواعد: لا commit / push / نشر / أسرار. لا تغيير سلوك مرئي؛ أي إصلاح خارج
نطاق الوصل يُسجَّل في tech_debt.md.

المخرج: جدول الديون، RLS Matrix، أرقام EXPLAIN، ما اختُبر وما لم يُختبر،
وخطوات إطلاق مرتّبة.
```
