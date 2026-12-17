# apps/nysana/edge — публичная страница турнира (T08)

`/t/<slug>` — результаты турнира по ссылке, без входа и без установки, для
кого угодно, включая иностранцев. Страница собирается на сервере Cloudflare
(Pages, «advanced mode» — `_worker.js/`), поэтому:

- открывается сразу на любом телефоне (лёгкий HTML без Flutter);
- превью ссылки в WhatsApp / Telegram / Facebook / X показывает название,
  даты, место и статус турнира (`og:*`);
- работает без JavaScript (скрипт нужен только кнопке «Поделиться»).

Что на странице: статус, название, даты, место; выбор программы
(`?p=<competition_id>`); для программы — **Итоги**, **Сетка** (раунды, счёт по
раундам, как решён матч, «сейчас раунд N»), **Квалификация** (место, делёж,
посев, прошёл в сетку, очки). Первым идёт раздел, ради которого обычно
приходят: итоги, если места есть; сетка, если началась; иначе квалификация —
как вкладки в приложении. Пока турнир идёт (`running`), страница сама
перезагружается раз в минуту.

Язык: `?lang=kk|ru|en`, иначе по языку браузера (иностранный браузер → en,
без заголовка → ru). Переключатель внизу.

Имена — как везде в публичных данных: решает `entry_display()` в базе
(основание организатора `results_publication = 'organizer'`, личное согласие,
«скрыть по просьбе» → «Участник № N»). Страница ничего не решает сама и
читает только публичные представления с anon-ключом — те же, что раздел
«Соревнования» приложения (`public_tournament`, `tournament_programs`,
`public_stage`, `public_entry`, `public_standing`, `public_bracket_match`,
`public_final_ranking`). Приватный турнир → «Турнир не найден».

Ещё воркер добавляет превью к ссылке приложения `/tournaments/<slug>`
(вставляет `<title>` и `og:*` в `index.html`; `og:url` ведёт на лёгкую
`/t/<slug>`). Все остальные пути — как раньше, файлы Flutter-сборки
(`env.ASSETS`).

Кэш на краю Cloudflare: 30 с, пока турнир идёт, 5 мин после.

`/o/<slug>/<match>` — табло матча для OBS и монтажа (T53, `overlay.mjs`):
страница 1920×1080 с прозрачным фоном и плашкой внизу слева (программа и
круг; посев, имя, регион, счёт раундов, сумма). Пока турнир идёт, `/o/overlay.js`
раз в 5 с перечитывает страницу и меняет плашку на месте (кэш 5 с; CSP
разрешает `connect-src 'self'`). `?round=N` — как было после раунда N, без
обновления; `?bg=green` — зелёный фон; `?lang=kk|ru|en`. Нет такого матча —
пустая прозрачная страница 404. В OBS: источник «Браузер», 1920×1080.

## Файлы

| Файл | Что |
|---|---|
| `index.js` | вход воркера (`export default { fetch }`) |
| `app.mjs` | маршруты, кэш, заголовки (CSP без inline-скриптов) |
| `data.mjs` | чтение через REST (PostgREST) с anon-ключом |
| `view.mjs` | чистые правила: имя/«Участник № N», раунды, сортировки — копия `packages/competitions` (`models.dart`, `program_view.dart`, `labels.dart`); меняете там — меняйте и здесь |
| `render.mjs` | HTML; каждое значение из базы через `esc()` |
| `overlay.mjs` | табло матча `/o/` для OBS; плашка та же, что PNG в админке (`scoreboard_image.dart`) |
| `i18n.mjs` | тексты kk/ru/en (таблицы и сетка — как в `competitions_*.arb`), даты |
| `config.mjs` | адрес Supabase и anon-ключ; в git пустой |

## Тесты

```sh
cd apps/nysana/edge
node --test "test/*.test.mjs"
```

CI: `.github/workflows/edge.yml`.

## Сборка и выкладка

`bash tool/build_demo_web.sh` кладёт `_worker.js/` в
`apps/nysana/build/web/` и пишет туда `config.mjs` из
`apps/nysana/config/demo.json` (только `NYSANA_API_URL` и `NYSANA_ANON_KEY`;
anon-ключ и так публичный — он же внутри веб-сборки приложения). Выкладка — как
раньше:

```sh
cd apps/nysana
npx wrangler pages deploy build/web --project-name nysana-live
```

Если собираете не скриптом (например, в PowerShell), после `flutter build web`
сделайте то же руками: скопируйте `edge/index.js` и `edge/*.mjs` в
`build/web/_worker.js/` и впишите адрес и ключ в
`build/web/_worker.js/config.mjs`. Вместо файла можно задать переменные
окружения проекта Pages `NYSANA_API_URL` и `NYSANA_ANON_KEY` (Settings →
Variables) — они важнее файла.

Проверка после выкладки: `https://nysana-live.pages.dev/t/altyn-orda-atyrau-2026`
и превью ссылки — например, отправить её себе в Telegram.

Локально: `npx wrangler pages dev build/web --binding NYSANA_API_URL=http://127.0.0.1:54321 --binding NYSANA_ANON_KEY=<anon>`.
