#!/usr/bin/env bash
# Cloudflare Pages build for the web app.
#
# The Pages build image ships Node/Python/Ruby/Go but no Dart or Flutter SDK, so
# the SDK is cloned here at the version the APK workflow pins. Everything below
# runs in the Pages build container (Ubuntu 22.04, git + curl available).
#
# Build command in the Pages dashboard:  bash scripts/build_web_pages.sh
# Output directory:                      build/web
set -euo pipefail

FLUTTER_VERSION="${FLUTTER_VERSION:-3.50.1}"
FLUTTER_ROOT="${FLUTTER_ROOT:-$HOME/flutter}"

if [ ! -x "$FLUTTER_ROOT/bin/flutter" ]; then
  echo "Cloning Flutter $FLUTTER_VERSION into $FLUTTER_ROOT"
  git clone --depth 1 --branch "$FLUTTER_VERSION" \
    https://github.com/flutter/flutter.git "$FLUTTER_ROOT"
fi

# The clone is owned by a different uid than the one running the build.
git config --global --add safe.directory "$FLUTTER_ROOT" || true
export PATH="$FLUTTER_ROOT/bin:$PATH"

flutter --version
flutter config --enable-web
flutter pub get

# Pages serves the project at its own root (`https://<project>.pages.dev/`), so
# the base href is `/` — not the `/tawsellni/` sub-path GitHub Pages needed.
# The values below come from the Pages project's environment variables; when
# they are absent the app boots in demo mode instead of failing.
flutter build web --release \
  --base-href / \
  --dart-define=ENV=production \
  --dart-define=DEMO_MODE=false \
  --dart-define=SUPABASE_URL="${SUPABASE_URL:-}" \
  --dart-define=SUPABASE_ANON_KEY="${SUPABASE_ANON_KEY:-}"

# Pages reads `_headers` from the deployment root. `flutter build web` does not
# promise to carry underscore-prefixed files from `web/`, so copy it explicitly.
cp web/_headers build/web/_headers

echo "Built build/web with base href / ($(du -sh build/web | cut -f1))"
