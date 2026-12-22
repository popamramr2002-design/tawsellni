# إشعارات الطلبات على تليفون المالك (Web Push)

لما سواق يطلب كود دخول والوضع اليدوي مفتوح، تليفون المالك بيهتز بإشعار حتى لو اللوحة مقفولة.
الضغط على الإشعار بيفتح صفحة **أكواد الدخول** (`/otp`) على طول، مش الصفحة الرئيسية.

التحديث كل 20 ثانية في `/otp` **شغّال زي ما هو**. الإشعار مش بديله، ده أسرع منه.

## ليه Web Push مش Firebase Cloud Messaging

المشروع فيه Firebase للتطبيق (Flutter)، لكن لنسخة الويب من اللوحة FCM كان هيضيف:

- تطبيق ويب جديد في Firebase Console، وملف `firebase-messaging-sw.js` تاني بيتنافس مع `sw.js` بتاعنا على نفس النطاق.
- شهادة Web Push (VAPID) **برضه**، لأن FCM للويب مبني على Web Push من الأصل.
- مفتاح Service Account كامل (private key) مخزّن على السيرفر.

ونفس المسار في الآخر: Chrome على أندرويد بيوصّل الـ push عن طريق FCM تحتيًا. فالطبقة الزيادة مش بتشتري حاجة.

المختار: **Web Push قياسي + VAPID**. مفتاح عام واحد في البناء، وزوج مفاتيح في أسرار الدالة، والصفوف المخزّنة هي `PushSubscription` عادية تقدر تستخدمها أي جهة إرسال بعدين.

## الملفات

| ملف | إيه اللي فيه |
|---|---|
| `supabase/migrations/20270105_admin_push_subscriptions.sql` | جدول `admin_push_subscriptions` + RLS + grants |
| `supabase/functions/_shared/webpush.ts` | تشفير `aes128gcm` + توقيع VAPID (WebCrypto فقط، بدون مكتبات) |
| `supabase/functions/_shared/webpush_test.ts` | اختبار ضد متجه RFC 8291 §5 |
| `supabase/functions/notify-otp-request/index.ts` | الدالة اللي الويبهوك بينادي عليها |
| `supabase/config.toml` | `verify_jwt = false` للدالة دي |
| `admin/lib/push.ts` | تسجيل الجهاز / إلغاء التسجيل / قراءة الحالة |
| `admin/components/push-toggle.tsx` | كارت «إشعارات الطلبات على الجهاز ده» |
| `admin/public/sw.js` | معالج `push` و`notificationclick` |
| `admin/scripts/generate-vapid-keys.mjs` | توليد زوج مفاتيح VAPID |
| `admin/lib/push.ts` | فيه المفتاح العام `VAPID_PUBLIC_KEY` (ثابت في الكود، مش سر) |

## خطوات النشر (بالترتيب، مرة واحدة)

### 1. الـ migration

```bash
supabase db push            # أو الصق الملف في SQL Editor
```

الملف `20270105_admin_push_subscriptions.sql` آمن يتنفّذ أكتر من مرة.

### 2. زوج مفاتيح VAPID

```bash
cd admin && node scripts/generate-vapid-keys.mjs
```

هيطبع `VAPID_PUBLIC_KEY` و`VAPID_PRIVATE_KEY`. سجّلهم في مكان آمن — المفتاح الخاص مينفعش يترجع تاني.

### 3. أسرار الدالة (أو الجدول المقفول — اقرأ اللي تحت)

```bash
supabase secrets set \
  VAPID_PUBLIC_KEY=... \
  VAPID_PRIVATE_KEY=... \
  VAPID_SUBJECT=mailto:owner@example.com \
  PUSH_WEBHOOK_SECRET=$(openssl rand -hex 32)
```

- `VAPID_SUBJECT`: رابط https للوحة (أو `mailto:` بإيميلك). بعض خدمات الـ push بترفض طلب من غير `sub`.
- `PUSH_WEBHOOK_SECRET`: أي سر عشوائي طويل. **نفس القيمة** هتتحط في الويبهوك في الخطوة 5.
- `SUPABASE_URL` و`SUPABASE_SERVICE_ROLE_KEY` بتتحقن تلقائيًا — متحطهاش.
`SUPABASE_URL` و`SUPABASE_SERVICE_ROLE_KEY` بتتحقن تلقائيًا — متحطهاش.

#### لو التوكن مش معاه صلاحية الأسرار (`edge_functions_secrets_write`)

Supabase بيفصل صلاحية أسرار الدوال عن صلاحية نشرها. التوكن اللي اتنشرت بيه الدالة كان معاه نشر
بس، فالقيم الأربعة اتحطّت في جدول مقفول بدل الأسرار: `public.admin_push_secrets` (migration
`20270106_push_secrets_table.sql`).

- RLS مفعّل و**من غير أي policy**، و`revoke` من `anon` و`authenticated`، و`grant` للـ`service_role`
  بس. يعني أي طلب معاه JWT مستخدم بيقرأ صفر صفوف، ومفيش RPC ولا view ولا دالة بتاخد JWT وبتقرأه.
- القارئ الوحيد هو `notify-otp-request` بالـ service role.
- الدالة بتقرأ **أسرار الدالة الأول، والجدول كخطة بديلة**. يعني أول ما تتحط الأسرار الحقيقية، هي
  اللي تكسب من غير أي تغيير في الكود، والجدول يتفضّى أو يتشال.
- `PUSH_WEBHOOK_SECRET` في نفس الجدول، والترigger بيقراه منه ويبعته في الهيدر، والدالة بتقارنه
  بمقارنة ثابتة الزمن.

الطريقة الأنيقة (لو حصل توكن بصلاحية الأسرار): شغّل أمر `supabase secrets set` فوق، والقيم هتكسب
تلقائيًا، وبعدها امسح صفوف `admin_push_secrets`.

### 4. نشر الدالة

```bash
supabase functions deploy notify-otp-request
```

`supabase/config.toml` فيه `verify_jwt = false` للدالة دي، لأن الويبهوك مش معاه JWT. الدالة بترفض أي طلب من غير `x-webhook-secret` الصح.

لازم الـ CLI، مش الـ Management API: الـ API بيخزّن الملف اللي تبعته زي ما هو، والدالة اللي فيها
`_shared/webpush.ts` محتاجة bundler يحل الـ import النسبي. الـ CLI بيعمل ده لوحده
(`Uploading asset ... index.ts` و`_shared/webpush.ts`).

### 5. الويبهوك (أو الـ trigger — نفس الحاجة)

من لوحة Supabase: **Database → Webhooks → Create a new hook** (في بعض النسخ: **Integrations → Webhooks**).

| الحقل | القيمة |
|---|---|
| Name | `otp-request-push` |
| Table | `public.otp_requests` |
| Events | `Insert` (بس) |
| Type | HTTP Request |
| Method | `POST` |
| URL | `https://<PROJECT_REF>.supabase.co/functions/v1/notify-otp-request` |
| HTTP Headers | `Content-Type: application/json` و `x-webhook-secret: <نفس PUSH_WEBHOOK_SECRET>` |
| Timeout | `5000` ms |

**الطريق اللي اتنفّذ فعلًا على المشروع:** مفيش ويبهوك من اللوحة. الويبهوك اتعمل من SQL عن طريق
`POST /v1/projects/{ref}/database/query` — لأن الويبهوك في Supabase مجرد trigger بينادي
`net.http_post`. الـ trigger اسمه `otp_requests_push` على `public.otp_requests` بعد كل INSERT،
وبيفلتر `delivery_mode = 'manual'` جوه Postgres، فالصف التلقائي مش بيعمل أي HTTP خالص.

`pg_net` مش متفعّل افتراضيًا على المشروع ده — لازم:

```sql
create extension if not exists pg_net;
```

(اتعملت مرة واحدة على `myptlgscewojxsisulwt`.)

الدالة بتتجاهل أي صف `delivery_mode = 'auto'` كمان، فمسار Meta التلقائي مش بيتغيّر من ناحيتين.

### 6. المفتاح العام في الكود + النشر

المفتاح **العام** متسجّل كـ constant في `admin/lib/push.ts` (`VAPID_PUBLIC_KEY`). مفيش GitHub secret
ومفيش متغيّر بيئة: المفتاح ده عام بالفطرة — كل متصفح بيستلمه في `applicationServerKey` وقت الاشتراك،
ومن غير المفتاح الخاص (اللي في أسرار الدالة بس) قيمته صفر.

- لو غيّرت الزوج: ولّد زوج جديد، والصق النص العام في `admin/lib/push.ts`، وحطّ الخاص في أسرار الدالة.
  كل جهاز بيعيد تسجيل نفسه أول ما يفتح اللوحة (اللوحة بتلاحظ اختلاف المفتاح لوحدها).
- بعدين push على `main` — الـ workflow `deploy-admin-web.yml` بيبني وينشر اللوحة على Pages.

### 7. على التليفون

1. افتح `https://popamramr2002-design.github.io/tawsellni/` في Chrome على أندرويد.
2. ثبّت اللوحة على الشاشة الرئيسية (قائمة Chrome ← «إضافة إلى الشاشة الرئيسية»).
3. سجّل الدخول كأدمن، وافتح صفحة **أكواد الدخول**.
4. في أول كارت: **«شغّل الإشعارات على الجهاز ده»** ← «السماح».
5. الكارت هيقول **«مفعّل على الجهاز ده»**.

المتصفح مش هيسأل عن الإذن من نفسه أبدًا. لو سأل من غير ما تدوس، Chrome بيرفض الطلب ويعتبره إزعاج، وبعد مرتين بيقفل الإشعارات للموقع نهائيًا.

### 8. تجربة سريعة من غير ما تستنى سواق

```bash
curl -sS -X POST "https://<PROJECT_REF>.supabase.co/functions/v1/notify-otp-request" \
  -H "Content-Type: application/json" \
  -H "x-webhook-secret: $PUSH_WEBHOOK_SECRET" \
  -d '{"type":"INSERT","table":"otp_requests","record":{"id":"00000000-0000-0000-0000-000000000000","phone":"201012345678","delivery_mode":"manual","created_at":"2026-12-22T19:00:00Z","expires_at":"2099-01-01T00:00:00Z"}}'
```

المتوقع: `{"ok":true,"sent":1,"removed":0,"failed":0,"devices":1}` وإشعار على التليفون عنوانه
«كود دخول مطلوب — 01012345678».

ولو بعت `"delivery_mode":"auto"` في نفس الطلب، الرد: `{"skipped":"auto"}` وولا إشعار.

## إزاي بيشتغل

1. السواق يطلب كود → `request-otp` بيكتب صف في `otp_requests` بـ `delivery_mode = 'manual'`.
2. الويبهوك بيبعت الصف للدالة `notify-otp-request`.
3. الدالة بتقرأ كل اشتراكات الأجهزة، وبتشفّر رسالة JSON لكل واحد بمفتاحه، وتبعتها لخدمة الـ push بتاعته.
4. الـ service worker بيصحى، وبيعرض الإشعار (العنوان فيه رقم السواق بالصيغة المحلية `01xxxxxxxxx`).
5. الضغط على الإشعار بيفتح `/otp/` جوه نطاق اللوحة.

**الكود نفسه مش في الإشعار.** الإشعار بيظهر على شاشة القفل، والكود ده كود دخول حساب. الباب اللي بيفتحه الضغطة هو اللي فيه الكود.

## الأعطال الشائعة

| الأعراض | السبب | الحل |
|---|---|---|
| الكارت بيقول «مش متظبّط» | `VAPID_PUBLIC_KEY` في `admin/lib/push.ts` فاضي | حطّ المفتاح العام وأعد النشر |
| الكارت بيقول «مرفوض من المتصفح» | إذن الإشعارات اتقفل للموقع | Chrome ← القفل جنب العنوان ← الإشعارات ← السماح |
| الدالة بترجع `{"ok":true,"sent":0,"devices":0}` | مفيش جهاز مشترك | افتح `/otp` على التليفون وفعّل الإشعارات |
| الدالة بترجع 401 | `x-webhook-secret` مش مطابق | نفس القيمة في الويبهوك وفي `PUSH_WEBHOOK_SECRET` |
| الدالة بترجع 500 `vapid_not_configured` | أسرار VAPID ناقصة في الاثنين | `supabase secrets set ...` أو راجع `admin_push_secrets` |
| `schema "net" does not exist` عند الإدخال | `pg_net` مش متفعّل | `create extension if not exists pg_net;` |
| الدالة بترجع `BOOT_ERROR` | اتنشرت من الـ Management API مش من الـ CLI | `supabase functions deploy notify-otp-request` |
| الإشعار بيوصل والضغط مش بيفتح حاجة | نسخة قديمة من `sw.js` في الكاش | اقفل اللوحة وافتحها مرتين؛ `VERSION` اتغيّر لـ v2 فهيتحدث لوحده |

سجل الأخطاء لكل جهاز موجود في الجدول نفسه:

```sql
select id, created_at, last_success_at, last_error, failure_count
  from public.admin_push_subscriptions order by created_at desc;
```

الصفوف اللي بترجع 404/410 من خدمة الـ push بتتشال تلقائيًا (المتصفح لغى الاشتراك).

## تبديل المفاتيح والرجوع

- **تبديل زوج VAPID**: كل الاشتراكات القديمة بتبقى مش صالحة. اللوحة بتلاحظ عدم التطابق في المفتاح
  أول ما تفتح، وبتعيد التسجيل بنفس الإذن من غير ما تسأل تاني. لازم تفتح اللوحة على كل جهاز مرة.
- **إيقاف الميزة كلها**: احذف الويبهوك. الدالة والجدول يقعدوا مكانهم من غير أي أثر، والتحديث كل 20
  ثانية بيفضل شغّال زي الأول.
- **إيقاف جهاز واحد**: من الكارت، «إيقاف الإشعارات على الجهاز ده». بيمسح الصف ويلغي الاشتراك في المتصفح.

## الأمان

- `admin_push_subscriptions`: RLS مفعّل. الأدمن بيقرأ ويعدّل صفوفه بس (`user_id = auth.uid()` و`is_admin()`)،
  و`anon` مالوش أي وصول — `endpoint` بيعتبر capability، اللي معاه يقدر يبعت إشعارات للجهاز ده.
- المفتاح الخاص VAPID في أسرار الدالة بس. ولا حاجة سرية في الريبو: المفتاح العام في `admin/lib/push.ts`
  عام بالفطرة، زي أي مفتاح public في الويب.
- الدالة بتفشل مقفولة (401) لو `PUSH_WEBHOOK_SECRET` مش متظبّط، فمافيش نسخة نص-منشورة تقدر تبعت إشعارات.
