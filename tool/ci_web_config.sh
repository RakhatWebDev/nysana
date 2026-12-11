#!/usr/bin/env bash
# Writes a --dart-define-from-file config for a web build from the
# CONFIG_JSON environment variable (a GitHub secret) and checks it.
# Never prints the config itself.
#
#   CONFIG_JSON=... CONFIG_NAME=NYSANA_APP_CONFIG APP=nysana \
#     bash tool/ci_web_config.sh /tmp/web-config.json
set -euo pipefail
out="${1:?output path}"
name="${CONFIG_NAME:-config}"

fail() { echo "::error::$name: $1 (docs/deploy/web.md)" >&2; exit 1; }

[[ -n "${CONFIG_JSON:-}" ]] || fail "secret is not set"
jq -e 'type == "object"' >/dev/null 2>&1 <<<"$CONFIG_JSON" \
  || fail "is not a JSON object: paste the whole config/<name>.json"
if grep -qiE 'service_role|sb_secret_' <<<"$CONFIG_JSON"; then
  fail "looks like a secret key: a web build takes only the anon (publishable) key"
fi

need=(NYSANA_API_URL NYSANA_ANON_KEY)
# The archers' app makes profile links and QR codes from its own origin on
# the web; the console must be told where the archers' app lives.
[[ "${APP:-}" == admin ]] && need+=(NYSANA_PUBLIC_URL)
for key in "${need[@]}"; do
  jq -e --arg k "$key" '(.[$k] // "") | type == "string" and length > 0' \
    >/dev/null <<<"$CONFIG_JSON" || fail "$key is empty"
done
if ! jq -e '.NYSANA_API_URL | startswith("https://")' >/dev/null <<<"$CONFIG_JSON"; then
  fail "NYSANA_API_URL must start with https://"
fi

umask 077
printf '%s' "$CONFIG_JSON" > "$out"
echo "$name: $(jq -r 'keys | join(", ")' <<<"$CONFIG_JSON")"
