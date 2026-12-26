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

# One rule, in one place: a build with no Supabase project in it boots in demo
# mode — the «وضع تجريبي» banner and the 1234 login code — and that app must
# never be published. Every host that serves this repo calls this script, so the
# refusal lives here rather than in each host's config. A local build with no
# environment fails too, which is the point: a local build that quietly becomes
# the demo app is how somebody tests the wrong app for an hour.
#
# Two paths can give the app its project, and the rule covers both:
#   1. `SUPABASE_URL` + `SUPABASE_ANON_KEY` in the environment (compiled in by
#      `--dart-define` below);
#   2. the seeding in `web/index.html`, which writes the same two values into
#      localStorage before the engine starts. A host that builds without the
#      environment — Freebuff does — serves a real project through this path.
# Refusing on the environment alone would fail a working deploy, and a guard
# that cries wolf on a working path is a guard somebody removes.
SEED_FILE="${WEB_INDEX_HTML:-web/index.html}"
seeded=0
if [ -f "$SEED_FILE" ] &&
   grep -qE 'https://[A-Za-z0-9.-]+\.supabase\.co' "$SEED_FILE" &&
   grep -q 'setup.supabase.anon_key' "$SEED_FILE"; then
  seeded=1
fi

if [ -n "${SUPABASE_URL:-}" ] && [ -n "${SUPABASE_ANON_KEY:-}" ]; then
  echo "Supabase project: from the environment (SUPABASE_URL / SUPABASE_ANON_KEY)."
elif [ "$seeded" -eq 1 ]; then
  echo "Supabase project: from the seeding in $SEED_FILE (no SUPABASE_URL / SUPABASE_ANON_KEY in the environment; the app reads localStorage)."
else
  echo "::error title=No Supabase project::Neither the environment (SUPABASE_URL / SUPABASE_ANON_KEY) nor the seeding in $SEED_FILE provides a project ref. The app would ship in demo mode — the demo banner and the 1234 login code — at a real URL. Refusing to build."
  exit 1
fi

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
