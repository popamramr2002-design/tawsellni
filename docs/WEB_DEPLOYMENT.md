# Web build — Flutter Web on Cloudflare Pages

The web build is hosted on Cloudflare Pages so the repository can stay
**private** (GitHub Pages needs a paid plan for private repositories; Pages on
Cloudflare is free for private repos).

- Project name: `tawsellni` → <https://tawsellni.pages.dev>
- Build script: `scripts/build_web_pages.sh`
- Output directory: `build/web`
- Branch: `main` (production), every other branch gets a preview deployment
- APK workflow: `.github/workflows/build-apk.yml` — unchanged, runs in parallel

The GitHub Pages workflow (`deploy-web.yml`) was removed; it published to the
`gh-pages` branch, which is no longer used. To bring it back:
`git show b5d3e63:.github/workflows/deploy-web.yml`.

## 1. Connect the repository

1. <https://dash.cloudflare.com> → **Workers & Pages** → **Create** →
   **Pages** → **Connect to Git**.
2. Authorize the Cloudflare GitHub app. Choose **Only select repositories** and
   pick `popamramr2002-design/tawsellni` — the repo stays private.
3. **Begin setup**:
   - Project name: `tawsellni` (this becomes the `*.pages.dev` subdomain; if it
     is taken, pick another and the URL follows it).
   - Production branch: `main`.
4. **Build settings** (see §2), then **Save and Deploy**.

## 2. Build settings

| field | value |
|---|---|
| Framework preset | **None** |
| Build command | `bash scripts/build_web_pages.sh` |
| Build output directory | `build/web` |
| Root directory | *(leave empty — repository root)* |
| Build system version | v3 (default) |

The Pages build image ships Node, Python, Ruby and Go but **no Flutter/Dart
SDK**, so the script clones Flutter `3.50.1` (the same version the APK workflow
pins) into `$HOME/flutter` and adds it to `PATH`. That adds roughly 2–3 minutes
to the first build; later builds in the same container reuse the clone when
Cloudflare keeps the build cache warm.

The script runs:

```bash
flutter pub get
flutter build web --release --base-href / \
  --dart-define=ENV=production \
  --dart-define=DEMO_MODE=false \
  --dart-define=SUPABASE_URL="$SUPABASE_URL" \
  --dart-define=SUPABASE_ANON_KEY="$SUPABASE_ANON_KEY"
cp web/_headers build/web/_headers
```

`--base-href /` because Pages serves the project at its own root. The GitHub
Pages build needed `/tawsellni/`; passing that here would 404 every asset.

`web/index.html` keeps `<base href="$FLUTTER_BASE_HREF">`. That is Flutter's
placeholder and `--base-href` replaces it in the generated
`build/web/index.html`. Never hard-code a literal path there.

## 3. Secrets / environment variables

Workers & Pages → `tawsellni` → **Settings** → **Variables and Secrets** →
**Add**, once per variable, type **Secret**, environment **Production and
Preview**:

| name | value |
|---|---|
| `SUPABASE_URL` | the project URL |
| `SUPABASE_ANON_KEY` | the anon (publishable) key |

Both are consumed at **build time** by `--dart-define`, so they end up inside
the JavaScript bundle. That is expected for a Supabase anon key — it is public
by design — but it means **RLS is the only thing protecting the data** in the
web build. The service-role key must never be added here.

Changing a variable only affects the next deployment: open **Deployments** →
**Retry deployment** (or push a commit) after editing one.

Optional: `FLUTTER_VERSION` overrides the SDK version the script installs
(default `3.50.1`).

## 4. Extra files

| file | needed? | why |
|---|---|---|
| `web/_headers` | **yes** (committed) | Cache policy for the entry points and hashed assets, plus `nosniff` / `SAMEORIGIN` / `Referrer-Policy`. Copied to `build/web/_headers` by the build script — Pages only reads it from the output root, and `flutter build web` does not guarantee it carries underscore-prefixed files. |
| `_redirects` | **no** | The router uses the default hash strategy (`/#/wallet`), so every URL is `/index.html` on the server. A `/* /index.html 200` fallback would only mask genuine 404s for missing assets. Add one only if the app switches to `usePathUrlStrategy()`. |
| `wrangler.toml` | **no** | Not used by a Git-connected project with no Functions. |
| `404.html` | **no** | Same reason as `_redirects`. |

## 5. URL

- Production: <https://tawsellni.pages.dev>
- Preview per branch: `https://<branch>.tawsellni.pages.dev`
  (branch names are slugified; `freebuff/task` becomes `freebuff-task`)
- Custom domain: optional, **Custom domains** tab; still free, adds HTTPS
  automatically.

The URL only exists after the first successful deployment.

## Supabase configuration

Add the Pages origin to **Authentication → URL Configuration**:

- Site URL: `https://tawsellni.pages.dev`
- Redirect URLs: `https://tawsellni.pages.dev/**` and
  `https://*.tawsellni.pages.dev/**` (preview deployments)

Without this, an email-confirmation or OAuth redirect lands on a blank page.
Local development keeps `http://localhost:*` in the same list.

## Local build

```bash
bash scripts/build_web_pages.sh        # writes build/web
cd build/web && python -m http.server 8000
# → http://127.0.0.1:8000/
```

For day-to-day checks `flutter run -d chrome` is faster and keeps hot reload.
Deploying by hand (when not going through Git):

```bash
npx wrangler pages deploy build/web --project-name tawsellni
```

## What does not work the same on the web

| area | behaviour on web |
|---|---|
| **Push notifications** | `firebase_messaging` needs a web Firebase app, a VAPID key and `firebase-messaging-sw.js`. None are configured, so push is silent; in-app notification rows still work. |
| **Local notifications** | `flutter_local_notifications` has no web implementation; the service catches the failure and logs it. |
| **Maps** | `flutter_map` + OpenStreetMap tiles render fine. No Google Maps plugin, so no Google keys are involved. |
| **Geolocation** | Browser `geolocation` works only on HTTPS and after permission. Accuracy is coarser than GPS; the "current location" button can time out indoors. |
| **Camera / gallery** | `image_picker` opens a file picker instead of the camera UI; HEIC and very large photos are possible. Upload limits still apply. |
| **Image compression** | `flutter_image_compress` uses its web (WASM) path — slower than on device for large images. |
| **Deep links** | `tawsila://` links are a mobile concern; on web the hash route (`/#/ride/<id>`) is the address. |
| **Storage / uploads** | Work, subject to bucket policies and browser CORS; PDFs open in a new tab instead of the native viewer. |
| **Offline** | No service-worker caching configured — a refresh without network shows the browser error page. |
| **Bundle size** | CanvasKit is a few MB; first paint on a slow connection is noticeably slower than a native launch. |

## Troubleshooting

| symptom | cause |
|---|---|
| Build fails: `flutter: command not found` | The build command is not `bash scripts/build_web_pages.sh`, or `FLUTTER_VERSION` names a tag that does not exist. |
| Blank page, 404s for `main.dart.js` / `canvaskit` | `--base-href` is not `/`. |
| Blank page, console `Failed to fetch` on Supabase | `SUPABASE_URL` / `SUPABASE_ANON_KEY` missing, or RLS/auth redirect URL not configured. |
| Old bundle after a deploy | `_headers` not deployed — check `build/web/_headers` exists after the build. |
| Build times out | Flutter SDK clone plus a cold `pub get`; retry once, the clone is cached afterwards. |
