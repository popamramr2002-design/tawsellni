# Web build — Flutter Web on GitHub Pages

The app ships to the browser from `main` on every push, so a change can be
checked without building and installing an APK.

- URL: <https://popamramr2002-design.github.io/tawsellni/>
- Workflow: `.github/workflows/deploy-web.yml`
- Published branch: `gh-pages` (created by the workflow, never edited by hand)
- APK workflow: `.github/workflows/build-apk.yml` — unchanged, both run in parallel

## How the deploy works

1. `actions/checkout` → `subosito/flutter-action` with Flutter `3.50.1` (same
   version as the APK build).
2. `flutter pub get`.
3. `flutter analyze lib test` and `flutter test` run with `continue-on-error`:
   a golden mismatch caused by the CI font/renderer environment is reported but
   never blocks the deploy.
4. `flutter build web --release --base-href /tawsellni/` with
   `ENV=production`, `DEMO_MODE=false`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`.
5. `peaceiris/actions-gh-pages@v3` pushes `build/web` to `gh-pages`.

The base path is the repository name, so the app is served from
`/tawsellni/` — it is **not** at the domain root.

`web/index.html` contains `<base href="$FLUTTER_BASE_HREF">`. That is the
Flutter placeholder, not a hard-coded path: `flutter build web --base-href`
replaces it in the generated `build/web/index.html`. Do not replace it with a
literal `/` — that would break the Pages subpath.

The router uses the default hash strategy (`/#/route`), so deep links and a
page refresh do not need a `404.html` fallback on Pages.

## Enabling GitHub Pages (one time)

1. Repository → **Settings → Pages**.
2. **Build and deployment → Source**: *Deploy from a branch*.
3. **Branch**: `gh-pages`, folder `/ (root)` → **Save**.
4. Wait for the first successful workflow run, then open the URL above.

Notes:

- `gh-pages` only exists after the first successful run of the workflow.
- Pages from a **private** repository requires GitHub Pro/Team/Enterprise. On
  the free plan the repository must be public, or use another static host.
- No `CNAME` is configured, so the site stays on `*.github.io`.

## Secrets

The workflow reads the same two repository secrets the APK build already uses:

| secret | value |
|---|---|
| `SUPABASE_URL` | the project URL |
| `SUPABASE_ANON_KEY` | the anon (publishable) key |

Both are compiled into the JavaScript bundle as `--dart-define` values. That is
expected for a Supabase anon key — it is public by design — but it means **RLS
is the only thing protecting the data** on the web build.

## Local build

```bash
flutter build web --release --base-href /tawsellni/ \
  --dart-define=ENV=production --dart-define=DEMO_MODE=false \
  --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...

# Serve it under the same sub-path the build expects, or every asset 404s:
mkdir -p /tmp/site && rm -rf /tmp/site/tawsellni && cp -r build/web /tmp/site/tawsellni
cd /tmp/site && python -m http.server 8000
# → http://127.0.0.1:8000/tawsellni/
```

For day-to-day checks `flutter run -d chrome` is faster and keeps hot reload.

## What does not work the same on the web

| area | behaviour on web |
|---|---|
| **Push notifications** | `firebase_messaging` needs a web Firebase app, a VAPID key and a service worker (`firebase-messaging-sw.js`). None are configured, so push is silent; in-app notification rows still work. |
| **Local notifications** | `flutter_local_notifications` has no web implementation; the service catches the failure and logs it. |
| **Maps** | `flutter_map` + OpenStreetMap tiles render fine. There is no Google Maps plugin, so no Google basemaps/keys are involved. |
| **Geolocation** | The browser `geolocation` API works only on HTTPS (Pages is HTTPS) and only after the user grants permission. Accuracy is coarser than GPS and the "current location" button may time out indoors. |
| **Camera / gallery** | `image_picker` opens a file picker instead of the camera UI; captures go through the browser, so HEIC and huge photos are possible. Upload size limits still apply. |
| **Image compression** | `flutter_image_compress` runs its web (WASM) path; large images are slower to compress than on device. |
| **Deep links** | `tawsila://` links are a mobile concern; on web the hash route (`/#/ride/<id>`) is the address. |
| **Supabase auth redirects** | Any email-confirmation / OAuth redirect URL must list `https://popamramr2002-design.github.io/tawsellni/` in Supabase → Authentication → URL Configuration, or the browser lands on a blank page after confirming. |
| **Storage / uploads** | Work, but subject to bucket policies and browser CORS; PDFs open in a new tab instead of the native viewer. |
| **Offline** | No service worker caching by default — a refresh without network shows the browser error page. |
| **Bundle size / first load** | The CanvasKit renderer is a few MB; the first paint on a slow connection is noticeably slower than a native launch. |
