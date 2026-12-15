#!/usr/bin/env bash
# Builds a debug APK of the archers' app for mobile-agent-testers
# (github.com/pierridotite/mobile-agent-testers), whose stock Flutter build
# does not fit this monorepo: it would take Flutter stable instead of the
# pinned version and skip gen-l10n in the shared packages.
#
# The testers' workflow runs it from apps/nysana (its app_dir) as its
# android_build command:
#   -f app_dir=apps/nysana -f android_build='bash ../../tool/agent-testers/build-android.sh'
#   -f apk_path=build/app/outputs/flutter-apk/app-debug.apk
#
# The app config (config/<name>.json: NYSANA_API_URL and the anon key, never a
# service key) comes from the testers repo's BUILD_ARGS secret, which that
# workflow puts in BUILD_ARGS_SECRET, or from NYSANA_CONFIG_JSON. It is not
# printed.
set -euo pipefail
FLUTTER_VERSION=3.38.6
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)

if ! command -v flutter >/dev/null || ! flutter --version 2>/dev/null | grep -q "Flutter $FLUTTER_VERSION "; then
  dir="${RUNNER_TEMP:-/tmp}/flutter-$FLUTTER_VERSION"
  [ -x "$dir/bin/flutter" ] || git clone --depth 1 -b "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$dir"
  export PATH="$dir/bin:$PATH"
fi
flutter --version

config="${RUNNER_TEMP:-/tmp}/nysana-testers-config.json"
CONFIG_JSON="${NYSANA_CONFIG_JSON:-${BUILD_ARGS_SECRET:-}}" CONFIG_NAME=BUILD_ARGS APP=nysana \
  bash "$repo/tool/ci_web_config.sh" "$config"

for pkg in packages/ui packages/id packages/competitions apps/nysana; do
  (cd "$repo/$pkg" && flutter pub get && flutter gen-l10n)
done

# The ubuntu-24.04 image lacks the NDK and CMake versions Flutter asks for
# (same step as .github/workflows/app.yml).
if [ -n "${ANDROID_HOME:-}" ]; then
  { yes || true; } | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --install "ndk;28.2.13676358" "cmake;3.22.1" >/dev/null
fi

cd "$repo/apps/nysana"
flutter build apk --debug --target-platform android-x64 --dart-define-from-file="$config"
ls -l build/app/outputs/flutter-apk/app-debug.apk
