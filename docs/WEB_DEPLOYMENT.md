# نشر تطبيق Tawsellni (Flutter) على Cloudflare Pages

دليل خطوة بخطوة لرفع التطبيق (ويب) على Cloudflare Pages مع بقاء المستودع خاصاً.

## 0) المتطلبات المسبقة

- حساب Cloudflare (مجاني يكفي).
- حساب GitHub (المستودع `popamramr2002-design/tawsellni`).
- Flutter SDK مُثبّت محلياً (لتجربة البناء قبل الرفع — اختياري لكن مُستحسن).
- مشروع Supabase (للحصول على `SUPABASE_URL` و`SUPABASE_ANON_KEY`).

## 1) تأكد من وجود ملفات البناء (محلية)

قبل الرفع، تأكد أن هذه الملفات موجودة في جذر المشروع (إن لم تكن موجودة، أنشئها كما هي أدناه):

### `scripts/build_web_pages.sh`

```bash
#!/usr/bin/env bash
# Cloudflare Pages build for the web app.
set -euo pipefail

FLUTTER_VERSION="${FLUTTER_VERSION:-3.50.1}"
FLUTTER_ROOT="${FLUTTER_ROOT:-$HOME/flutter}"

if [ ! -x "$FLUTTER_ROOT/bin/flutter" ]; then
  echo "Cloning Flutter $FLUTTER_VERSION into $FLUTTER_ROOT"
  git clone --depth 1 --branch "$FLUTTER_VERSION" \
    https://github.com/flutter/flutter.git "$FLUTTER_ROOT"
fi

git config --global --add safe.directory "$FLUTTER_ROOT" || true
export PATH="$FLUTTER_ROOT/bin:$PATH"

flutter --version
flutter config --enable-web
flutter pub get

flutter build web --release \
  --base-href / \
  --dart-define=ENV=production \
  --dart-define=DEMO_MODE=false \
  --dart-define=SUPABASE_URL="${SUPABASE_URL:-}" \
  --dart-define=SUPABASE_ANON_KEY="${SUPABASE_ANON_KEY:-}"

cp web/_headers build/web/_headers

echo "Built build/web with base href / ($(du -sh build/web | cut -f1))"
```

### `web/_headers`

```text
/*
  X-Content-Type-Options: nosniff
  X-Frame-Options: SAMEORIGIN
  Referrer-Policy: strict-origin-when-cross-origin
  Permissions-Policy: geolocation=(self), camera=(self), microphone=()

/
  Cache-Control: no-cache

/index.html
  Cache-Control: no-cache

/flutter_bootstrap.js
  Cache-Control: no-cache

/flutter_service_worker.js
  Cache-Control: no-cache

/manifest.json
  Cache-Control: no-cache

/assets/*
  Cache-Control: public, max-age=31536000, immutable

/canvaskit/*
  Cache-Control: public, max-age=31536000, immutable

/icons/*
  Cache-Control: public, max-age=604800
```

> **ملاحظة:** `_redirects` **غير مطلوب** لأن الراوتر يستخدم hash URLs (`/#/route`). Cloudflare يخدم `/index.html` تلقائياً.

## 2) أودع التغييرات وادفعها إلى GitHub

Cloudflare يبني من GitHub، لذا **يجب** أن تكون الملفات في `main`:

```bash
git add scripts/build_web_pages.sh web/_headers
git rm .github/workflows/deploy-web.yml   # إن كان لا يزال موجوداً
git commit -m "ci(web): switch deployment to Cloudflare Pages"
git push origin main
```

تحقق:

```bash
git log origin/main --oneline -1
git ls-tree -r --name-only origin/main | grep build_web_pages
```

## 3) أنشئ مشروع Cloudflare Pages

1. افتح <https://dash.cloudflare.com> → **Workers & Pages** → **Create** → **Pages** → **Connect to Git**.
2. امنح صلاحية تطبيق Cloudflare على GitHub واختر **Only select repositories** → `popamramr2002-design/tawsellni`. (المستودع يبقى خاصاً — Pages على الخطة المجانية يدعم المستودعات الخاصة.)
3. **Project name**: `tawsellni` (يصبح `https://tawsellni.pages.dev`؛ إن كان محجوزاً اختر اسماً آخر).
4. **Production branch**: `main`.

## 4) إعدادات البناء

| الحقل | القيمة |
|---|---|
| Framework preset | **None** |
| Build command | `bash scripts/build_web_pages.sh` |
| Build output directory | `build/web` |
| Root directory | *(فارغ)* |
| Build system version | v3 (الافتراضي) |

> **لماذا سكربت؟** صورة بناء Cloudflare Pages **لا تحتوي Flutter/Dart** (اللغات: Go, Node, Bun, Python, Ruby). السكربت يستنسخ Flutter `3.50.1` بنفسه. أول بناء يأخذ 5–8 دقائق.

## 5) إضافة الأسرار (Secrets)

**Workers & Pages → tawsellni → Settings → Variables and Secrets → Add** — لكل متغير على حدة:

| الاسم | القيمة | النوع | البيئة |
|---|---|---|---|
| `SUPABASE_URL` | رابط مشروع Supabase | Secret | Production and Preview |
| `SUPABASE_ANON_KEY` | مفتاح anon (publishable) | Secret | Production and Preview |

- تُحقن وقت **البناء** عبر `--dart-define` (تصبح داخل حزمة JavaScript — طبيعي لمفتاح anon، لكن **RLS وحدها تحمي البيانات** في نسخة الويب).
- **لا تضع `service_role` هنا أبداً.**
- بعد تعديل أي متغير: **Deployments → Retry deployment** (التعديل لا يؤثر على نشر قائم).

## 6) أضف دومين Cloudflare إلى Supabase

**Supabase → Authentication → URL Configuration:**

- **Site URL**: `https://tawsellni.pages.dev`
- **Redirect URLs**:
  - `https://tawsellni.pages.dev/**`
  - `https://*.tawsellni.pages.dev/**`

بدونها تعود تأكيدات البريد/OAuth إلى صفحة بيضاء.

## 7) انشر (أول مرة)

- في Cloudflare: **Save and Deploy** (أو ادفع commit — كل push إلى `main` يُطلق بناءً).
- راقب **Deployments → View build log**. التقدم المتوقع:
  1. `Cloning repository...`
  2. `Cloning Flutter 3.50.1...` (2–3 دقائق)
  3. `flutter pub get`
  4. `flutter build web --release`
  5. `Built build/web with base href /`

## 8) الرابط النهائي

- الإنتاج: **`https://tawsellni.pages.dev`**
- معاينة لكل فرع: `https://<branch>.tawsellni.pages.dev` (مثلاً `freebuff-task.tawsellni.pages.dev`)

## 9) إعدادات إضافية (اختيارية)

- **Preview deployments**: كل push إلى أي فرع يُطلق preview. لتجنب استنزاف 500 build/شهر (الخطة المجانية)، قيد **Builds** في Settings إلى Production branch فقط.
- **Custom domain**: Settings → Custom domains → أضف دومينك (Cloudflare يُنشئ شهادة SSL تلقائياً).
- **حذف فرع `gh-pages` القديم** (إن وُجد): `git push origin --delete gh-pages`.

## 10) استكشاف الأخطاء

| المشكلة | السبب / الحل |
|---|---|
| `bash: scripts/build_web_pages.sh: No such file` | الملف غير مُودَع/مدفوع. نفّذ `git add` + `commit` + `push` (الخطوة 2). |
| `fatal: unable to access 'https://github.com/...'` | Cloudflare لا يملك صلاحية على المستودع. أعد ربط GitHub App واختر المستودع. |
| بناء بطيء جداً (>10 min) | استنساخ Flutter normal. تحقق من أن `FLUTTER_ROOT` لم يُتجاوز بمسار خاطئ. |
| صفحة بيضاء بعد OAuth/تأكيد بريد | إعدادات Supabase (الخطوة 6) غير مكتملة. |
| `X-Frame-Options` يمنع iframe | عدّل `web/_headers` (غيّر `SAMEORIGIN` إلى `ALLOW-FROM` إن لزم — نادر). |
| تغيير Secrets لا يؤثر | **Retry deployment** (الخطوة 5). |

## 11) بناء محلي (للتحقق قبل الرفع)

```bash
bash scripts/build_web_pages.sh
# ثم خدمة build/web (مثلاً python -m http.server 8080 -d build/web)
```

أو:

```bash
flutter build web --release --base-href /
```

## ملاحظات أخيرة

- **`--base-href /`** (وليس `/tawsellni/`). Pages يخدم المشروع على جذره. تمرير المسار القديم → 404 لكل الأصول.
- `.github/workflows/build-apk.yml` **لم يُلمس** — يبقى موازياً (بناء APK).
- `web/manifest.json` ما زال قالب Flutter ("A new Flutter project.") — عدّله لاحقاً (اسم/وصف/لون `#0175C2`) إن أردت.
- `lib/core/config/app_config.dart`: `demoMode => !hasSupabase || ...` — بناء بلا Secrets يعمل في وضع demo (لا يُعطّل النشر).

---
*أُعدّ هذا الدليل بناءً على إعدادات Cloudflare Pages (build image v3: Ubuntu 22.04, لا Flutter/Dart) وبنية تطبيق Tawsellni (hash routing, Supabase).*