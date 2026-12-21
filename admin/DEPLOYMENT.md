# نشر لوحة الإدارة — خطوات ثابتة

`freebuff-sites-build/` هو المجلد الذي يُرفع فعليًا عند النشر. تشغيل `npm run build`
وحده لا يحدّثه؛ لذلك لا تنشر أبدًا قبل تشغيل خطوة `prepare_next` والتحقق بالفحص الآلي.

## الخطوات (بهذا الترتيب دائمًا)

1. ابنِ المشروع وتأكد من الأنواع:
   ```bash
   cd admin
   npm run typecheck
   npm test
   npm run build
   ```
2. شغّل خطوة **prepare_next** الخاصة بـ Freebuff Sites على `repo/admin` (هي التي تبني
   OpenNext وتنسخ الأصول والعامل إلى `freebuff-sites-build/` وتحدّث `manifest.json`).
   لا تستخدم أمرًا يدويًا بديلًا عنها.
3. شغّل الفحص الإلزامي:
   ```bash
   npm run verify:sites
   ```
   يفشل الفحص (exit 1) إذا كان `freebuff-sites-build` أقدم من `.next` أو `.open-next`،
   أو إذا كان `manifest.json`/`entry.js` يشيران إلى أصول أو نسخة cache قديمة.
4. انشر manifest `admin/freebuff-sites-build/manifest.json` أولًا إلى **preview** ثم إلى
   **production**، وتأكد من ظهور `BUILD_ID` الجديد في الصفحة المنشورة.

## حماية إضافية

- `npm run deploy:sites` يشغّل `npm run verify:sites` ثم يطبع تعليمات النشر؛ لا تنشر
  بدون نجاحه.
- CI (`deploy-admin-web.yml`) يبني نسخة جديدة من الصفر ولا يعتمد على `freebuff-sites-build`.
