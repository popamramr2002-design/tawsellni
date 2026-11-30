# خطة الاختبار الشاملة — كل خدمة × كل طريقة دفع

> **الحالة:** خطة تنفيذ (لم تُنفَّذ كل الحالات في قاعدة حقيقية بعد). كل صف يصف ما يجب أن يحدث في
> قاعدة البيانات، لا ما تم التحقق منه. الحالات المنفَّذة آليًا مذكورة في القسم الأخير.
>
> **تاريخ:** 2026-11-29 · **قاعدة البيانات:** `myptlgscewojxsisulwt` · **آخر ترحيل:** 0054.

---

## 0) كيف تقرأ هذه الخطة

- **الخدمات (6):** Ride Intra، Ride Inter (بما فيها السفر)، Shipping، Grocery، School، Market.
- **طرق الدفع (15):** من ترحيل `0028_payments_extended.sql`، تُقرأ من `payment_methods.active`
  وأعمدة `app_settings.payment_*`، وتظهر في التطبيق فقط إذا فعّلها الأدمن.
- كل صف في مصفوفة الاختبار يحمل **معرّف مسار** (F1…F12) موصوفًا في القسم 2.
- عمود **DB Expected** يسمّي الجدول/الحالة المتوقعة. أي اختلاف = فشل.

### طرق الدفع الخمسة عشر

| # | الكود | الاسم | النوع | ما يحتاجه فعليًا |
|---|---|---|---|---|
| 1 | `vodafone` | فودافون كاش | wallet | رقم محفظة + إيصال تحويل |
| 2 | `orange` | أورنج كاش | wallet | رقم محفظة + إيصال |
| 3 | `etisalat` | اتصالات كاش | wallet | رقم محفظة + إيصال |
| 4 | `we` | وي كاش | wallet | رقم محفظة + إيصال |
| 5 | `instapay` | إنستا باي | bank | IPA/رقم + إيصال |
| 6 | `fawry` | فوري | cash | كود دفع/مرجع |
| 7 | `visa` | فيزا | card | بوابة بطاقات |
| 8 | `mastercard` | ماستركارد | card | بوابة بطاقات |
| 9 | `meeza` | ميزة | card | بوابة بطاقات |
| 10 | `apple` | آبل باي | card | Apple Pay |
| 11 | `google` | جوجل باي | card | Google Pay |
| 12 | `cash` | كاش | cash | لا شيء (تحصيل يدوي) |
| 13 | `wallet` | محفظة توصّلني | wallet | رصيد كافٍ |
| 14 | `valu` | فاليو | loyalty | تقسيط/موافقة |
| 15 | `points` | نقاط المكافآت | loyalty | رصيد نقاط |

---

## 1) الأدوار والحسابات

| الدور | ما يراه | ما يختبره |
|---|---|---|
| Rider (عميل) | Ride Intra/Inter, Shipping, Grocery, Market | اختيار أي طريقة مفعّلة، الدفع، التتبع، التقييم |
| Captain (كابتن) | Ride, Shipping, School trips | قبول الطلب، التحصيل، COD، المحفظة — **لا يرى «صنايعي»** |
| Parent (ولي أمر) | School فقط | دفع فواتير المدرسة، الغياب |
| Admin (إدارة) | كل الصفحات + 15 toggle | تفعيل/تعطيل طرق الدفع، مراجعة الإيصالات، الاسترداد |

> **قاعدة ثابتة (K):** «صنايعي» يظهر في درج الراكب فقط. أي ذكر له في شاشات/درج الكابتن = فشل.
> فتح `/handyman` بحساب كابتن يجب أن يحوّل إلى `/captain/dashboard`.

---

## 2) مسارات الدفع المرجعية

| ID | المسار | الخطوات المختصرة |
|---|---|---|
| F1 | **Wallet** | اختيار «محفظة توصّلني» → التحقق من الرصيد → خصم → إنشاء الطلب |
| F2 | **Cash** | اختيار «كاش» → تأكيد → الطلب «غير مدفوع» حتى التحصيل |
| F3 | **Manual wallet** (فودافون/أورنج/اتصالات/وي/إنستا باي) | اختيار الطريقة → عرض رقم المنصة → رفع إيصال → `pending` → موافقة الأدمن |
| F4 | **Fawry** | اختيار فوري → مرجع دفع → `pending` حتى التأكيد |
| F5 | **Card** (فيزا/ماستركارد/ميزة) | اختيار البطاقة → بوابة → `paid` بعد الموافقة |
| F6 | **Apple/Google Pay** | نفس F5 عبر المحفظة الرقمية |
| F7 | **valU** | اختيار فاليو → خطة تقسيط → `pending`/`approved` |
| F8 | **Points** | اختيار النقاط → التحقق من الرصيد → خصم النقاط → الطلب |
| F9 | **COD** (شحن) | اختيار «الدفع عند الاستلام» → `payment_channel = cod` → `payment_status = cod_to_carrier` |
| F10 | **Coupon + payment** | تطبيق كوبون → إعادة حساب الإجمالي → الدفع بالمبلغ المخفَّض |
| F11 | **Refund** | إلغاء بعد الدفع → استرداد للمحفظة/البوابة → قيد عكسي |
| F12 | **Insufficient balance** | محفظة/نقاط أقل من الإجمالي → رفض واضح، لا طلب |

---

## 3) مصفوفة الاختبار (Service × Method)

> اختصار: **PM** = `payment_method` على صف الخدمة، **WS** = `wallet_transactions`،
> **MP** = إيصال الدفع اليدوي. «معلق» = لا تتغيّر الأرصدة قبل الموافقة.

### 3.1 Ride Intra — `/ride/intra`

| Service | Method | Flow | DB Expected |
|---|---|---|---|
| Ride Intra | wallet | F1 | `requests.payment_method='wallet'`، خصم في WS، رصيد المحفظة ينقص بمقدار الأجرة |
| Ride Intra | cash | F2 | `requests.payment_method='cash'`، لا WS، الحالة `unpaid/pending` |
| Ride Intra | vodafone | F3 | PM=`vodafone`، MP=`pending`، لا خصم |
| Ride Intra | orange | F3 | PM=`orange`، MP=`pending` |
| Ride Intra | etisalat | F3 | PM=`etisalat`، MP=`pending` |
| Ride Intra | we | F3 | PM=`we`، MP=`pending` |
| Ride Intra | instapay | F3 | PM=`instapay`، MP=`pending` |
| Ride Intra | fawry | F4 | PM=`fawry`، مرجع دفع، `pending` |
| Ride Intra | visa | F5 | PM=`visa`، `paid` بعد البوابة |
| Ride Intra | mastercard | F5 | PM=`mastercard`، `paid` |
| Ride Intra | meeza | F5 | PM=`meeza`، `paid` |
| Ride Intra | apple | F6 | PM=`apple`، `paid` |
| Ride Intra | google | F6 | PM=`google`، `paid` |
| Ride Intra | valu | F7 | PM=`valu`، خطة تقسيط، `pending` |
| Ride Intra | points | F8 | PM=`points`، خصم نقاط، `paid` |

### 3.2 Ride Inter / Travel — `/ride/inter`

| Service | Method | Flow | DB Expected |
|---|---|---|---|
| Ride Inter | wallet | F1 | نفس F1 + مضاعف الفئة (`tier=inter/travel`) مطبَّق على الأجرة |
| Ride Inter | cash | F2 | PM=`cash`، `pending` |
| Ride Inter | vodafone | F3 | PM=`vodafone`، MP=`pending` |
| Ride Inter | orange | F3 | PM=`orange`، MP=`pending` |
| Ride Inter | etisalat | F3 | PM=`etisalat`، MP=`pending` |
| Ride Inter | we | F3 | PM=`we`، MP=`pending` |
| Ride Inter | instapay | F3 | PM=`instapay`، MP=`pending` |
| Ride Inter | fawry | F4 | PM=`fawry`، `pending` |
| Ride Inter | visa | F5 | PM=`visa`، `paid` |
| Ride Inter | mastercard | F5 | PM=`mastercard`، `paid` |
| Ride Inter | meeza | F5 | PM=`meeza`، `paid` |
| Ride Inter | apple | F6 | PM=`apple`، `paid` |
| Ride Inter | google | F6 | PM=`google`، `paid` |
| Ride Inter | valu | F7 | PM=`valu`، تقسيط، `pending` |
| Ride Inter | points | F8 | PM=`points`، خصم نقاط، `paid` |

### 3.3 Shipping — `/ship`

| Service | Method | Flow | DB Expected |
|---|---|---|---|
| Shipping | wallet | F1 | `shipments.payment_method='wallet'`، `payment_channel='wallet'`، خصم WS |
| Shipping | cash | F2 + F9 | PM=`cash`، COD متاح فقط إذا `payment_cash` مفعّل |
| Shipping | vodafone | F3 | PM=`vodafone`، MP=`pending` |
| Shipping | orange | F3 | PM=`orange`، MP=`pending` |
| Shipping | etisalat | F3 | PM=`etisalat`، MP=`pending` |
| Shipping | we | F3 | PM=`we`، MP=`pending` |
| Shipping | instapay | F3 | PM=`instapay`، MP=`pending` |
| Shipping | fawry | F4 | PM=`fawry`، `pending` |
| Shipping | visa | F5 | PM=`visa`، `paid` |
| Shipping | mastercard | F5 | PM=`mastercard`، `paid` |
| Shipping | meeza | F5 | PM=`meeza`، `paid` |
| Shipping | apple | F6 | PM=`apple`، `paid` |
| Shipping | google | F6 | PM=`google`، `paid` |
| Shipping | valu | F7 | PM=`valu`، `pending` |
| Shipping | points | F8 | PM=`points`، خصم نقاط |
| Shipping | COD (cash only) | F9 | `payment_channel='cod'`، `payment_status='cod_to_carrier'`، `cod_amount=total`، لا خصم من المحفظة |

### 3.4 Grocery — `/grocery` → `/cart` → `/checkout`

| Service | Method | Flow | DB Expected |
|---|---|---|---|
| Grocery | wallet | F1 | `grocery_orders.payment_method='wallet'`، خصم WS، `status` يبدأ الطلب |
| Grocery | cash | F2 | PM=`cash`، `pending` |
| Grocery | vodafone | F3 | PM=`vodafone`، MP=`pending` |
| Grocery | orange | F3 | PM=`orange`، MP=`pending` |
| Grocery | etisalat | F3 | PM=`etisalat`، MP=`pending` |
| Grocery | we | F3 | PM=`we`، MP=`pending` |
| Grocery | instapay | F3 | PM=`instapay`، MP=`pending` (مسموح في RPC 0050) |
| Grocery | fawry | F4 | PM=`fawry`، `pending` |
| Grocery | visa | F5 | PM=`visa`، `paid` (مسموح في RPC 0050) |
| Grocery | mastercard | F5 | PM=`mastercard`، `paid` |
| Grocery | meeza | F5 | PM=`meeza`، `paid` |
| Grocery | apple | F6 | PM=`apple`، `paid` |
| Grocery | google | F6 | PM=`google`، `paid` |
| Grocery | valu | F7 | PM=`valu`، `pending` |
| Grocery | points | F8 | PM=`points`، خصم نقاط |

> **مُعالَج (0055):** الـRPC الفعلي اسمه `place_grocery_order` (0050 أعاد تعريفه). الترحيل 0055
> يستبدل الشرط الرباعي بقراءة `payment_methods`: أي رمز من الخمسة عشر ما دام `active = true`
> يُقبل، والرمز المعطّل من الأدمن يُرفض بـ`invalid_payment_method`. 
> الإثبات: `supabase/verify_0056.sql` §6 و`supabase/test_0056_payment_rpc.sql` (كتل A–D).

### 3.5 School — `/school` → `/school/booking` → `/school/invoices`

| Service | Method | Flow | DB Expected |
|---|---|---|---|
| School | wallet | F1 | `school_subscriptions.payment_method='wallet'` أو فاتورة `paid`، خصم WS |
| School | cash | F2 | `payment_method='cash'`، فاتورة `pending` |
| School | vodafone | F3 | PM=`vodafone`، MP=`pending` |
| School | orange | F3 | PM=`orange`، MP=`pending` |
| School | etisalat | F3 | PM=`etisalat`، MP=`pending` |
| School | we | F3 | PM=`we`، MP=`pending` |
| School | instapay | F3 | PM=`instapay`، MP=`pending` |
| School | fawry | F4 | PM=`fawry`، فاتورة `pending` |
| School | visa | F5 | PM=`visa`، فاتورة `paid` |
| School | mastercard | F5 | PM=`mastercard`، `paid` |
| School | meeza | F5 | PM=`meeza`، `paid` |
| School | apple | F6 | PM=`apple`، `paid` |
| School | google | F6 | PM=`google`، `paid` |
| School | valu | F7 | PM=`valu`، تقسيط، `pending` |
| School | points | F8 | PM=`points`، خصم نقاط |

> **مُعالَج (0055 + 0056):** القيد الأصلي في 0022 (`cash/wallet`) استُبدل في 0055 بقيد الخمسة عشر،
> وأُضيف في 0056 قيد مقابل على `school_invoices`، كما صار `pay_school_invoice` يتحقق من
> `payment_methods.active` قبل المساس بالفاتورة. كل الاختبارات أدناه صالحة الآن دون تحفّظ.

### 3.6 Market (طازة) — `/market`

| Service | Method | Flow | DB Expected |
|---|---|---|---|
| Market | wallet | F1 | `payment_method='wallet'`، خصم WS |
| Market | cash | F2 | PM=`cash`، `pending` |
| Market | vodafone | F3 | PM=`vodafone`، MP=`pending` |
| Market | orange | F3 | PM=`orange`، MP=`pending` |
| Market | etisalat | F3 | PM=`etisalat`، MP=`pending` |
| Market | we | F3 | PM=`we`، MP=`pending` |
| Market | instapay | F3 | PM=`instapay`، MP=`pending` |
| Market | fawry | F4 | PM=`fawry`، `pending` |
| Market | visa | F5 | PM=`visa`، `paid` |
| Market | mastercard | F5 | PM=`mastercard`، `paid` |
| Market | meeza | F5 | PM=`meeza`، `paid` |
| Market | apple | F6 | PM=`apple`، `paid` |
| Market | google | F6 | PM=`google`، `paid` |
| Market | valu | F7 | PM=`valu`، `pending` |
| Market | points | F8 | PM=`points`، خصم نقاط |

---

## 4) الحالات الحدّية (Edge cases)

| # | الحالة | الخطوات | النتيجة المتوقعة |
|---|---|---|---|
| E1 | **0 طرق دفع مفعّلة** | الأدمن يعطّل الكل → يفتح الراكب شاشة الحجز | رسالة «لا توجد طرق دفع متاحة — تواصل مع الدعم»، لا حقل اختيار، زر الطلب معطّل |
| E2 | **طريقة واحدة مفعّلة** | أبقِ «كاش» فقط | القائمة تعرض كاش فقط؛ لا تظهر أي طريقة أخرى |
| E3 | **رصيد محفظة غير كافٍ** | إجمالي > الرصيد → اختيار المحفظة → تأكيد | رفض واضح، لا صف WS، لا طلب، الرصيد كما هو |
| E4 | **COD** | شحن + كاش مفعّل → «الدفع عند الاستلام» | `payment_channel=cod`، `cod_to_carrier`، `cod_amount`، لا خصم |
| E5 | **COD مع كاش معطّل** | الأدمن يعطّل كاش → فتح الشحن | خيار COD مخفي؛ أي مسودة قديمة ترجع للمحفظة تلقائيًا |
| E6 | **كوبون + دفع** | كوبون صالح + طريقة مدفوعة | الإجمالي بعد الخصم يُخصم/يُحصَّل، الكوبون يُستهلك مرة واحدة |
| E7 | **كوبون منتهٍ/مستخدم** | إدخال كوبون غير صالح | رفض، لا تغيير في الإجمالي، لا خصم |
| E8 | **استرداد محفظة** | دفع بالمحفظة → إلغاء قبل القبول | قيد عكسي في WS، الرصيد يعود، الطلب `cancelled` |
| E9 | **استرداد بوابة** | دفع بفيزا → إلغاء | حالة الاسترداد على البوابة/الطلب `refunded`، لا رصيد محفظة |
| E10 | **فشل تحميل إعدادات الدفع** | قطع الشبكة | fallback «كاش + محفظة» فقط مع تنبيه، لا شاشة فارغة |
| E11 | **تعطيل طريقة أثناء الحجز** | الراكب اختار فيزا ثم عطّلها الأدمن | عند الحفظ: رفض واضح أو إعادة تحقق، لا طلب بطريقة معطّلة |
| E12 | **كابتن يفتح /handyman** | تسجيل دخول كابتن → `/handyman` | تحويل إلى `/captain/dashboard`، لا شاشة صنايعي |
| E13 | **راكب يفتح /handyman** | تسجيل دخول راكب → `/handyman` | Placeholder «قريبًا: صنايعي» |
| E14 | **أدمن يحفظ 0 من 15** | تعطيل الكل → حفظ → إعادة فتح الصفحة | تبقى 0/15 بعد إعادة التحميل (الكتم في القاعدة) |
| E15 | **أدمن يعيد التفعيل** | تفعيل الكل → حفظ | 15/15 ويظهر كل شيء في التطبيق بعد 5 دقائق كحد أقصى (كاش) |

---

## 5) ما يجب التحقق منه في قاعدة البيانات بعد كل حالة

1. **صف الخدمة** (`requests` / `shipments` / `grocery_orders` / `school_subscriptions`):
   `payment_method` و`payment_status` (و`payment_channel` للشحن).
2. **المحفظة** (`wallet_transactions`): قيد مدين/دائن واحد فقط لكل عملية، والرصيد يساوي مجموع القيود.
3. **الدفع اليدوي**: صف إيصال `pending` لا يغيّر أي رصيد قبل موافقة الأدمن.
4. **الكوبون**: `used_at`/عدّاد الاستخدام يتغيّر مرة واحدة فقط.
5. **الإشعار/التتبع**: الطلب يظهر للكابتن/الأدمن بالحالة الصحيحة بعد الدفع.
6. **RLS**: مستخدم آخر لا يقرأ الطلب ولا الإيصال ولا قيود المحفظة.

---

## 6) الاختبارات الآلية الحالية (مرجع)

| الملف | يغطي |
|---|---|
| `test/payment_method_selector_test.dart` | 15 طريقة، الفلترة حسب المفعّل، 0 → رسالة، fallback كاش+محفظة، حالات التحميل/الخطأ |
| `test/payment_settings_repository_test.dart` | قراءة الأعمدة، fallback JSONB، كاش 5 دقائق |
| `test/payment_methods_e2e_test.dart` | 15 طريقة × 4 خدمات = 60 حالة: الطريقة تصل للصف كما هي، وقيد الجدول يقبلها (يُقرأ من ملفات الترحيل نفسه) |
| `test/shipping_cod_selection_test.dart` | COD يظهر/يختفي حسب `payment_cash`، التحويل للمحفظة |
| `test/captain_drawer_test.dart` | درج الكابتن بلا «صنايعي» |
| `test/service_drawer_test.dart` | درج الراكب يحتفظ بـ«صنايعي» |
| `test/handyman_route_test.dart` | كابتن → `/handyman` → تحويل؛ لا مسار `/captain/handyman` |
| `admin/tests/admin_payments.test.tsx` | 15 toggle، تفعيل/تعطيل الكل، كتابة `payments.value.enabled` |
| `admin/tests/settings.test.tsx` | حفظ payment_methods وأعمدة المرآة |

---

## 7) ما لم يُغطَّ بعد (Known gaps)

- **تنفيذ اختبارات الـRPCs على قاعدة حقيقية:** لم تُشغَّل بعد (DEBT-065). الملفات جاهزة:
  `supabase/verify_0056.sql` (قراءة فقط) و`supabase/test_0056_payment_rpc.sql` (كتل rollback).
  الأسبقية الـ15 مسجَّلة نصًّا في الترحيلين، والاختبارات الوحدية تغطيها، لكن لا شيء منها
  أُثبت على `myptlgscewojxsisulwt` بعد.
- **بوابات الدفع الحقيقية:** لا توجد مفاتيح بوابات في البيئة؛ مسارات F4–F7 موثّقة كسلوك مستهدف.
- **الاسترداد (F11):** لا يوجد اختبار تكاملي حقيقي بعد.
- **تعدد المستخدمين:** اختبار RLS لكل خدمة بجلستين (راكب/كابتن) لم يُنفَّذ في هذه الدفعة.
- **COD end-to-end:** يختبر اختيار القناة وحفظها؛ التحصيل الفعلي من المستلم للمندوب لم يُختبر على جهاز.
