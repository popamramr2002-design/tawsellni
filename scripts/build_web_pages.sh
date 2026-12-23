#!/usr/bin/env bash
# Web build for the Flutter app.
#
# Used in two places:
#   * Cloudflare Pages  -> `bash scripts/build_web_pages.sh`  (BASE_HREF unset, so `/`)
#   * GitHub Pages CI   -> `BASE_HREF=/tawsellni/app/ bash scripts/build_web_pages.sh`
#
# The Pages build image ships Node/Python/Ruby/Go but no Dart or Flutter SDK, so
# the SDK is cloned here at the version the APK workflow pins. In GitHub Actions
# `subosito/flutter-action` has already put `flutter` on PATH and that SDK is
# used instead, so the version is pinned in exactly one place per environment.
set -euo pipefail

FLUTTER_VERSION="${FLUTTER_VERSION:-3.50.1}"
# Where the site serves the app. `/` on Cloudflare Pages, `/tawsellni/app/` on
# GitHub Pages, where the admin panel owns the site root.
BASE_HREF="${BASE_HREF:-/}"

if ! command -v flutter >/dev/null 2>&1; then
  FLUTTER_ROOT="${FLUTTER_ROOT:-$HOME/flutter}"
  if [ ! -x "$FLUTTER_ROOT/bin/flutter" ]; then
    echo "Cloning Flutter $FLUTTER_VERSION into $FLUTTER_ROOT"
    git clone --depth 1 --branch "$FLUTTER_VERSION" \
      https://github.com/flutter/flutter.git "$FLUTTER_ROOT"
  fi
  # The clone is owned by a different uid than the one running the build.
  git config --global --add safe.directory "$FLUTTER_ROOT" || true
  export PATH="$FLUTTER_ROOT/bin:$PATH"
fi

flutter --version
flutter config --enable-web
flutter pub get

# The Supabase project comes from the environment, as it always has for the web
# build. When the values are absent the app boots in demo mode instead of
# failing. `web/index.html` also seeds the same values into localStorage before
# the engine starts, which is what the app prefers when both are present.
# The stamp the home screen prints. A capture without it cannot be told apart
# from a stale service-worker copy, and that has cost whole rounds of work.
BUILD_STAMP="${BUILD_STAMP:-$(git rev-parse --short HEAD 2>/dev/null || echo dev) $(date -u +%Y-%m-%dT%H:%MZ)}"
echo "Build stamp: $BUILD_STAMP"

flutter build web --release \
  --base-href "$BASE_HREF" \
  --dart-define=BUILD_STAMP="$BUILD_STAMP" \
  --dart-define=ENV=production \
  --dart-define=DEMO_MODE=false \
  --dart-define=SUPABASE_URL="${SUPABASE_URL:-}" \
  --dart-define=SUPABASE_ANON_KEY="${SUPABASE_ANON_KEY:-}"

# Pages reads `_headers` from the deployment root. `flutter build web` does not
# promise to carry underscore-prefixed files from `web/`, so copy it explicitly.
# GitHub Pages ignores the file; Cloudflare Pages serves the headers from it.
cp web/_headers build/web/_headers 2>/dev/null || true

echo "Built build/web with base href $BASE_HREF ($(du -sh build/web | cut -f1))"
