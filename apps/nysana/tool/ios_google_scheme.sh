#!/usr/bin/env bash
# Writes ios/Flutter/GoogleClient.xcconfig (gitignored) from the build config:
# the address Google sign-in returns to the iPhone app by. Run before
# `flutter build ios` with the same --dart-define-from-file.
#
#   bash tool/ios_google_scheme.sh config/<name>.json
set -euo pipefail
config="${1:?config json}"
out="$(cd "$(dirname "$0")/.." && pwd)/ios/Flutter/GoogleClient.xcconfig"
id="$(jq -r '.NYSANA_GOOGLE_IOS_CLIENT_ID // ""' "$config")"
if [[ -z "$id" ]]; then
  rm -f "$out"
  echo "No iOS Google client id: the build has the email code only"
  exit 0
fi
[[ "$id" =~ ^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$ ]] \
  || { echo "NYSANA_GOOGLE_IOS_CLIENT_ID is not an iOS client id" >&2; exit 1; }
echo "NYSANA_GOOGLE_IOS_URL_SCHEME = com.googleusercontent.apps.${id%.apps.googleusercontent.com}" > "$out"
echo "Google sign-in scheme written"
