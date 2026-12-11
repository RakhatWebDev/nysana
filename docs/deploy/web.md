# Автодеплой веба на Cloudflare Pages

Workflow [`deploy-web.yml`](../../.github/workflows/deploy-web.yml) собирает
приложение и админку из `main` и выкладывает их:

| Что | Папка | Проект Cloudflare Pages | Адрес |
|---|---|---|---|
| Приложение лучника | `apps/nysana` | `nysana-live` | nysana-live.pages.dev |
| Админка оператора | `apps/admin` | `nysana-admin` | nysana-admin.pages.dev |

Когда запускается: после мерджа в `main`, если менялись `apps/nysana`,
`apps/admin`, `packages/` или сам workflow. Вручную: GitHub → Actions →
deploy-web → Run workflow. Тесты и анализ здесь не повторяются, они идут на
пулл-реквесте (`app.yml`, `admin.yml`).

Workflow сам спрашивает у Cloudflare, какая ветка у проекта «боевая»
(production branch), и выкладывает под ней, поэтому заменяется живой сайт, а
не создаётся превью.

В сборку приложения кладётся и `_worker.js/` из `apps/nysana/edge`
(публичная страница турнира `/t/<slug>`), как в `tool/build_demo_web.sh`:
его `config.mjs` пишется из `NYSANA_APP_CONFIG` (адрес Supabase и anon-ключ).
Пока `apps/nysana/edge` нет в `main`, этот шаг пропускается. Если адрес проекта в Cloudflare не совпадает с таблицей,
поправьте `project:` в матрице workflow.

## Секреты (один раз, делает владелец)

GitHub → репозиторий → Settings → Secrets and variables → Actions →
New repository secret. Четыре секрета:

1. **`CLOUDFLARE_API_TOKEN`.** Cloudflare → My Profile → API Tokens →
   Create Token → Create Custom Token. Permissions: Account → Cloudflare
   Pages → Edit. Account Resources: свой аккаунт. Срок можно не ставить.
   Токен показывается один раз: сразу вставьте его в секрет.
2. **`CLOUDFLARE_ACCOUNT_ID`.** Cloudflare → Workers & Pages: Account ID в
   правой колонке. Или `npx wrangler whoami` на ПК.
3. **`NYSANA_APP_CONFIG`.** Целиком содержимое JSON-файла, с которым
   приложение собиралось вручную (`apps/nysana/config/demo.json` или
   похожий). Форма — `apps/nysana/config/example.json`.
4. **`NYSANA_ADMIN_CONFIG`.** То же для админки (`apps/admin/config/…`).
   В ней `NYSANA_PUBLIC_URL` обязателен: `https://nysana-live.pages.dev`.

В конфигах только anon (publishable) ключ. Workflow откажется собирать, если
увидит `service_role` или `sb_secret_`, и не печатает конфиг в лог.

## Проверка

После секретов: Actions → deploy-web → Run workflow на `main`. Оба задания
зелёные — открыть оба адреса и обновить страницу. В Cloudflare → проект →
Deployments новая выкладка с коммитом из `main`.

Ручная выкладка `wrangler` с ПК больше не нужна. Она по-прежнему работает,
но следующий мердж в `main` её перезапишет.
