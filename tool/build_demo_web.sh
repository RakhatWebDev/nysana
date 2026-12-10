#!/usr/bin/env bash
# Веб-сборки приложения и админки для показа этапа 1 (задача 9).
#
#   bash tool/build_demo_web.sh
#
# Берёт apps/nysana/config/demo.json и apps/admin/config/demo.json (в git не
# попадают; форма — config/example.json рядом: адрес облачного Supabase,
# anon-ключ и web client id Google; никогда не service-role ключ).
# Результат: apps/nysana/build/web и apps/admin/build/web. Адреса — пути
# (/p/KZ-10001, /requests), поэтому хостинг должен отдавать index.html на
# любой неизвестный путь (SPA fallback).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"

for app in nysana admin; do
  cfg="$root/apps/$app/config/demo.json"
  if [[ ! -f "$cfg" ]]; then
    echo "Нет $cfg — скопируйте config/example.json и заполните." >&2
    exit 2
  fi
  if grep -qiE 'service_role|sb_secret_' "$cfg"; then
    echo "$cfg похож на секретный ключ: в сборку идёт только anon-ключ." >&2
    exit 2
  fi
done

for app in nysana admin; do
  echo "== apps/$app"
  (cd "$root/apps/$app" && flutter pub get >/dev/null \
    && flutter build web --release --dart-define-from-file=config/demo.json)
done
echo "Готово: apps/nysana/build/web и apps/admin/build/web"
