# الدخول بكلمة مرور، والكود جنبها، والقفل بعد المحاولات الغلط

ثلاثة أشياء في تغيير واحد:

1. **شاشة الدخول** بقت: رقم الموبايل + كلمة مرور **ثمانية أرقام** على لوحة الأرقام.
   الكود فضل على نفس الشاشة كطريقة تانية للدخول، مش صفحة مخفية.
2. **الكود بقى ستة أرقام** في كل حتة: التوليد، التخزين، التحقق، العرض، وصفحة
   الإرسال اليدوي في اللوحة.
3. **قفل بعد المحاولات الغلط** على المسارين، لكل رقم ولكل IP، ومكتوب للمستخدم
   يستنى قد إيه.

> الطولان **مختلفان بالقصد**: الكود ستة (يتقرأ من رسالة ويتكتب بسرعة)، وكلمة المرور
> ثمانية (شخص بيختارها ويفتكرها). متساويهمش.

## ليه فيه دالة جديدة بدل `signInWithPassword` من التطبيق

Supabase Auth **مالهاش** دخول بـ«رقم + كلمة مرور». اللي عندها: بريد + كلمة مرور،
أو رقم + كود، أو مزوّد خارجي.

الحسابات في المشروع ده أصلًا حسابات بريد داخلية: كل حساب موبايل هو مستخدم Auth
بريده `<الرقم>@phone.tawsellni.app` (ده اللي `verify-otp` بيعمله من الأول). فالحل
الأمين هو نفس الفكرة:

- كلمة مرور المستخدم = **كلمة مرور حساب Auth بتاعه**. Supabase هي اللي بتخزّنها
  مشفّرة (bcrypt في `auth.users.encrypted_password`). إحنا **مش بنخزّن أي كلمة مرور**
  في جدول عندنا، ومفيش تشفير مكتوب بإيدينا.
- الدالة الجديدة `login-with-password` هي اللي بتحوّل الرقم للبريد الداخلي وبتنادي
  `signInWithPassword` بصلاحية السيرفر، وترجّع نفس شكل الجلسة اللي `verify-otp`
  بيرجّعه. التحويل نفسه مقصود إنه في السيرفر: التطبيق مش محتاج يعرف البريد الداخلي،
  والقفل لازم يكون حاجة التطبيق ما يقدرش يعديها.
- `set-password` بتستقبل الجلسة (يعني صاحب الرقم أثبت ملكيته بالكود) وبتخلي
  Supabase تحفظ كلمة المرور الجديدة، وبعدين بتسجّل `users.password_set_at`.

### نقطة واحدة لازم تتأكد منها بعد النشر

`verify-otp` كان بيبني الجلسة بكلمة السر الثابتة المشتقة من `OTP_PASSWORD_SECRET`.
لو المستخدم غيّر كلمة مروره، الكلمة الثابتة دي بتتغيّر ومش هتشتغل. عشان كده
`verify-otp` بقى يبني الجلسة من **لينك لمرة واحدة** (`admin.generateLink` +
`auth.verifyOtp(token_hash)`) — مش بيتبعت أي إيميل، اللينك بيتستهلك على السيرفر.
وفي حالة فشل المسار ده بيرجع للكلمة الثابتة (لوج `session minted with the legacy
account password`).

اختبر ده مرة واحدة بعد النشر (خطوة 5 تحت) — لو ظهر في اللوج إنه رجع للقديم، ابعت
لنا وإحنا نظبطه.

## الترحيل والترتيب

الترتيب مهم: **الـ migration الأول، بعدين الدوال**. لو الدوال اتنشرت الأول،
`login_guard_*` مش موجودة، والقفل بيسجّل خطأ في اللوج ويكمّل من غير قفل (مش هيقفل
الدخول على الناس، بس هيبقى مفتوح لحد ما الترحيل يتطبق).

1. **طبّق الترحيل** `supabase/migrations/20270149_password_login.sql`
   (SQL Editor في Supabase أو `supabase db push`). بيعمل:
   - `users.password_set_at` — هل الحساب اختار كلمة مرور؟
   - صف `app_settings.otp_login_enabled = true` (عام، شاشته تقرأه قبل أي جلسة).
   - جدول `login_guard` + ثلاث دوال قفل ذرّية (`login_guard_block`,
     `login_guard_fail`, `login_guard_clear`).
   - `admin_password_coverage()` و`admin_login_lockouts()` للوحة.
2. **انشر الدوال**:
   ```bash
   supabase functions deploy request-otp
   supabase functions deploy verify-otp
   supabase functions deploy login-with-password
   supabase functions deploy set-password
   ```
   الأسرار: `login-with-password` و`set-password` مش محتاجين أسرار جديدة
   (`SUPABASE_URL` و`SUPABASE_SERVICE_ROLE_KEY` بيتحقنوا من المنصة).
3. **انشر التطبيق** (Flutter build عادي) واللوحة.
4. **افتح صفحة «أكواد الدخول»** في اللوحة: فيها مفتاحين — «الإرسال اليدوي» زي ما هو،
   و«اعرض الدخول بكود» الجديد. تحت المفتاح الجديد بتشوف كام حساب لسه مالكش كلمة مرور.
5. **اختبر بالترتيب** (من الأسهل للأصعب):
   ```bash
   # 1) كود ستة أرقام + تحقق + جلسة (المسار اللي بيشتغل النهاردة)
   curl -s -X POST "$SUPABASE_URL/functions/v1/request-otp" \
     -H "Authorization: Bearer $ANON" -H 'Content-Type: application/json' \
     -d '{"phone":"01012345678","channel":"whatsapp"}'
   # المتوقع: 200 وفيه resend_after، أو 403 {"error":"otp_disabled"} لو المفتاح مقفول
   # أو 200 {"status":"request_received"} لو الوضع اليدوي مفتوح

   # 2) الكود الغلط خمس مرات: الخامسة بترجّع 429 وفيه retry_after
   curl -s -i -X POST "$SUPABASE_URL/functions/v1/verify-otp" \
     -H "Authorization: Bearer $ANON" -H 'Content-Type: application/json' \
     -d '{"phone":"01012345678","code":"000000"}'

   # 3) كلمة مرور غلط: 401 وبعدها 429
   curl -s -i -X POST "$SUPABASE_URL/functions/v1/login-with-password" \
     -H "Authorization: Bearer $ANON" -H 'Content-Type: application/json' \
     -d '{"phone":"01012345678","password":"00000001"}'

   # 4) حساب لسه مالكش كلمة مرور: 409 {"error":"password_not_set"}
   ```
6. **صفحة `/otp`**: اقفل المفتاح الجديد وشوف الطلب بيترفض من الخادم
   (`403 otp_disabled`) مش من الشاشة بس.

## الأرقام اللي بتحكم

| البند | القيمة | فين |
|---|---|---|
| طول الكود | 6 | `OTP_LENGTH` في `_shared/otp_code.ts`، `AppConfig.otpLength` |
| طول كلمة المرور | 8 | `PASSWORD_LENGTH` في `_shared/phone.ts`، `AppConfig.passwordLength` |
| محاولات الكود الواحد | 3 | `OTP_MAX_CODE_ATTEMPTS` |
| غلط لكل رقم / ١٥ دقيقة | 5 | `PASSWORD_MAX_FAILURES_PHONE` / `OTP_MAX_FAILURES_PHONE` |
| غلط لكل IP / ١٥ دقيقة | 20 | `PASSWORD_MAX_FAILURES_IP` / `OTP_MAX_FAILURES_IP` |
| مدة القفل | 15 دقيقة | `LOCK_SECONDS` |
| نافذة العد | 15 دقيقة | `WINDOW_SECONDS` |
| طلب كود لكل رقم | 5 في الساعة | `RATE_POLICIES['request-otp-phone']` |
| طلب كود لكل IP | 1 كل 45 ثانية | `RATE_POLICIES['request-otp']` |
| محاولات كلمة المرور لكل IP | 10 في الدقيقة | `RATE_POLICIES['login-password']` |

القفل بيتصفّر لما الدخول ينجح (للرقم بس، الـ IP بينتهي بنافذته)، ولما القفل ينتهي
العدّاد بيبدأ من جديد — مش محاولة واحدة كل ربع ساعة.

## المخاطرة اللي لازم تعرفها

قفل «لكل رقم» معناه إن حد يعرف رقم شخص يقدر يقفله ١٥ دقيقة بخمس كلمات مرور غلط.
ده مقصود ومحدود: القفل على مسار كلمة المرور بس، والكود بيفضل شغال لنفس الرقم في نفس
الوقت. ولو القفل نفسه اتقفل من اللوحة، مفيش طريقة للدخول — عشان كده صفحة المفتاح
بتقول كام حساب لسه مالكش كلمة مرور قبل ما تقفله.
