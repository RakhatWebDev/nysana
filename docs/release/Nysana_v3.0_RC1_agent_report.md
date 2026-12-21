# Nysana Live v3.0 RC1: отчёт об интеграции

Дата: 21.12.2026. Вся работа сделана локально. В удалённый репозиторий ничего не отправлено, облачная база Supabase не менялась, приложение не публиковалось.

## 1. Итог

RC1 интегрирован в ветку `feat/nysana-v3-rc1` поверх актуального `main` (#113). Все существующие функции сохранены: волны тренировок 1–3, клуб, доска, расписание, турниры, Nysana ID и QR, лига, судейство, админка.

Release gate `verify` проходит полностью. Фаза `local-db` прошла на изолированной локальной базе (pgTAP, server, sync, id) с двумя исключениями:

- интеграционные тесты `packages/competitions` на Windows не запускаются;
- одна проба в `tools/atyrau` падает, но этот код RC1 не трогает.

Ветка готова к ревью и CI. До пилота нужна ручная приёмка на реальном Android с тестовыми аккаунтами (раздел 6).

## 2. Ветка, база и применённый патч

| | |
|---|---|
| Репозиторий | `RakhatWebDev/nysana`, рабочая копия `C:\Users\rzhus\nysana-wt\v3rc1` |
| Ветка | `feat/nysana-v3-rc1`, только локально, не запушена |
| Начальный HEAD | `09389db` (origin/main, #113 «раскладка Тренировок») |
| Точная база патча | `2709a53` (#112): `inspect_checkout.py` показал совпадение 85/85 с базой «original» |
| Патч | `from_original`: применён к `2709a53` без конфликтов и без `--reject`/`--force` (коммит `31cdf5c`). После применения `inspect_checkout.py` вернул `ALREADY_TARGET` |

Почему так. На `09389db` патч не ложится: #113 переделал `training_screen.dart`. Поэтому патч наложен на свою точную базу, а результат влит в ветку от `main` обычным merge.

Коммиты поверх `09389db`:

1. `31cdf5c` feat: Nysana Live v3.0 RC1 (патч handoff from_original на базе #112)
2. `9f32d2f` Merge RC1 с макетом Тренировок #113
3. `7b88696` chore: gen-l10n и dart format; release gate на Windows и очистка внешних env
4. `ff4c09f` fix(RC1): анализатор, схема 4.46, тесты под новую раскладку
5. `68a82db` test(admin): ожидание HTML-экранирования
6. последний коммит: этот отчёт и доработка gate (локальные ключи для IT-тестов)

## 3. Что исправлено сверх патча

**Конфликт слияния, один файл:** `apps/nysana/lib/features/training/training_screen.dart`. Макет #113 оставлен как есть: синяя карточка прогресса, плитки, `CustomScrollView`. В него добавлено то, что RC1 приносит на этот экран: `JourneyEntry` под плитками и шкала цели `NysanaMeter` в синей карточке.

**Схема БД.** Новые миграции RC1 не поднимали `schema_version`, хотя воркер и тесты его сверяют. Что сделано:
- в конец `20270112000100_live_arena.sql` добавлено `schema_version = "4.46"`;
- в воркере выставлено `expectedSchemaVersion = '4.46'`;
- в 8 pgTAP-тестах ожидание 4.45 заменено на 4.46.

Это соглашение репозитория: каждая миграция поднимает версию.

**Анализатор, 12 замечаний.**
- `await ref.refresh(x.future)` заменено на `invalidate` + `read` в arena и journey, 3 места.
- Через `dart fix`: фигурные скобки, null-aware элементы, объявление функции.
- В admin-тесте указан явный тип списка.

**Тесты из handoff, 7 штук.** Шесть из них падают и на «чистом» патче без моих правок, то есть это ошибки самого handoff.
- training, judge, lessons, journey, progress: элементы теперь ниже первого экрана, а тестам не хватало прокрутки. Добавлены `ensureVisible`/`scrollUntilVisible` и `pumpAndSettle`.
- profile: RC1 намеренно сделал пустые блоки лиги и тренировок ссылками. Ожидания теста приведены к новому поведению.
- admin protocol_export: Dart `htmlEscape` кодирует `/` как `&#47;`, а тест ждал `/`. Вывод безопасен: `<script>` в HTML не попадает, CSV-формулы нейтрализуются. Ни одна гарантия не ослаблена.

**Release gate (`tool/v3_release_gate.py`).**
- На Windows не находились `flutter.bat` и `npx.cmd`, добавлен `shutil.which`.
- Перед DB-тестами из окружения убираются все внешние `NYSANA_*`, `SUPABASE_*` и `PG*`.
- Адреса API и Mailpit берутся из `supabase status` и проверяются на loopback (`127.0.0.1`/`localhost`). Ключи не печатаются.
- В фазу `local-db` добавлены `tools/atyrau -t it` и IT-наборы `packages/id` и `packages/competitions`.

**Проверено, изменений не потребовалось:**
- `published_program_protocol` работает как security invoker и доступен только authenticated.
- `live_arena` принимает только канонический YouTube URL; это security definer с проверкой прав.
- Live-обновление опрашивает сервер, только пока экран виден и приложение активно.

## 4. Результаты по фазам

Окружение: Windows 11, Flutter 3.38.6 / Dart 3.10.7 (как в CI), Supabase CLI 2.117.0, Docker Desktop.

| Фаза | Команда | Результат |
|---|---|---|
| static | `py -3 tool/v3_release_gate.py static` | **PASS**: 9 ARB, 205 dart-файлов, 86 миграций |
| prepare | `… prepare` | **PASS**: gen-l10n, dart format |
| verify (итог) | `… verify` | **PASS** |
| packages/ui | analyze + test | 0 замечаний, 150/150 |
| apps/nysana | analyze + test + build web | 0 замечаний, 291/291, web release собран |
| apps/admin | analyze + test + build web | 0 замечаний, 111/111, web release собран |
| packages/ui/example | pub get + test + build web | 3/3, web собран |
| local-db: pgTAP | `npx supabase test db` | **PASS**: 76 файлов, 1861 тест |
| local-db: server/db_it | `dart test` | **PASS** 15/15 |
| local-db: server/worker | `dart test -t it` | **PASS** 51/51. В одном прогоне `recompute_test` упал; отдельно и в повторном полном прогоне прошёл, тест нестабилен |
| local-db: packages/sync IT | `flutter test -t it` | **PASS** 23/23 |
| local-db: packages/id IT | `flutter test -t it --run-skipped` | **PASS** 4/4 |
| local-db: packages/competitions IT | то же | **BLOCKED на Windows**: тесту нужен `psql`, на машине его нет, и `signUp` в setUpAll вернул пустого пользователя. В Linux CI запускается штатно |
| local-db: tools/atyrau IT | `dart test -t it` | 19 PASS, **1 FAIL**: `compare_test`, «final review probe 5», ожидался код выхода 1, получен 0. Ни RC1, ни мои коммиты `tools/atyrau` не меняли (`git diff 09389db..HEAD -- tools/atyrau` пуст). Стоит сверить с `main` в CI |

Тесты шли на отдельной базе: локальный проект `nysana-rc1` в Docker, API на порту 54321. Старую локальную базу `nysana` я остановил, данные не удалял: том `supabase_db_nysana` сохранён.

Логи verify: `C:\Users\rzhus\nysana-wt\rc1_artifacts\verify3.log` (финальный прогон) и `verify2.log`.

## 5. Визуальная проверка

Снимал настоящий Flutter web: release-сборку на локальной базе, только с anon key, в headless Chrome с масштабом 2x. Снимки лежат вне репозитория: `C:\Users\rzhus\nysana-wt\rc1_artifacts\screenshots\`, 17 файлов.

Что покрыто:
- светлая и тёмная тема;
- RU, KK, EN;
- телефон 390×844, узкий экран 320×640, планшет 1024×768;
- экраны: главная гостя, турниры, Live Arena, тренировки и клуб гостя, лига, профиль гостя.

Что видно:
- Live Arena и карточка на главной показывают идущий турнир со статусом «Идёт / Өтуде / Live».
- В тёмной теме контраст в порядке.
- Переводы на месте, обрезанного текста в контенте нет.
- Турниры «T»/«Venue» и счётчик «102» на снимках — тестовые данные, которые IT-тесты оставили в локальной базе. Это не ошибка приложения.

Мелкие визуальные замечания. Оба были и до RC1, я их не трогал:
- в KK подпись вкладки «Менің клубым» на телефоне 390 px переносится на две строки;
- на 320 px «Тренировки» переносится как «Тренировк|и».

Лечится короткой подписью для нижней панели. Выбор формулировки — продуктовое решение.

Экраны после входа (журнал тренировок, Archer Journey, клуб с ролями) я не снимал: для этого нужны тестовые аккаунты с данными. Их поведение покрыто widget-тестами (291 тест nysana).

## 6. Матрица ручной приёмки (24 сценария из RELEASE_CHECKLIST)

«Авто» значит, что сценарий покрыт автотестами, но руками на живом стенде не пройден.

| № | Сценарий | Статус | Чем покрыто |
|---|---|---|---|
| 1 | Гость: главная | PASS | скриншоты + widget-тесты |
| 2 | Вход и Nysana ID | частично | id IT 4/4, widget; руками вход не проходил |
| 3 | Главная спортсмена | авто | widget-тесты |
| 4 | Традиционные мишени (Пута и др.) | авто | тесты каталога и тренировок |
| 5 | Запись тренировки | авто | training-тесты 11/11 |
| 6 | Офлайн и синхронизация | авто | sync IT 23/23 |
| 7 | Роли клуба | авто | pgTAP (RLS) + widget |
| 8 | Club League | PASS / авто | скриншот лиги + profile-тест |
| 9 | Регистрация | авто | pgTAP, db_it |
| 10 | Судейство | авто | judge-тест, pgTAP |
| 11 | Турнир, итоговые места | частично | worker IT 51/51; competitions IT на Windows заблокирован |
| 12 | Итоговый протокол HTML/CSV | авто | admin protocol-тесты, pgTAP |
| 13 | Приватность протокола | авто | pgTAP + тест «hidden остаётся скрытым» |
| 14 | Live Arena | PASS | скриншоты + arena-тесты |
| 15 | Трансляция YouTube | авто | pgTAP live_arena (только канонический URL) |
| 16 | Live-обновление | авто | тесты live_refresh и visible_route |
| 17 | Ошибка загрузки | авто | widget-тесты ErrorBanner и повтора |
| 18 | Профиль | авто | profile-тест |
| 19 | Archer Journey | авто | journey-тесты |
| 20 | Смена аккаунта | авто | widget-тесты сброса состояния |
| 21 | Доступ к подопечным | авто | pgTAP (ward/RLS) |
| 22 | Визуальная проверка | PASS с замечаниями | раздел 5; крупный шрифт не проверял |
| 23 | Устройства | НЕ ПРОВЕРЕНО | на машине нет Android SDK (ANDROID_HOME пуст); проверен только web |
| 24 | Пилот | НЕ ПРОВЕРЕНО | нужны люди и тестовые аккаунты |

## 7. Ограничения

- macOS и iOS не собирались и не проверялись: машина на Windows.
- Android APK не собран: нет Android SDK.
- `packages/competitions` IT на Windows в статусе BLOCKED: нет `psql`. В CI на Linux тест запускается.
- `tools/atyrau` probe 5: одно падение в коде, который RC1 не менял. Нужно сверить с `main` в CI.
- `server/worker` `recompute_test` нестабилен: одно падение на три прогона.
- Пилот и ручная приёмка с ролями ученика, тренера, судьи, организатора и зрителя не проводились.
- Миграции 20270111000100 и 20270112000100 в облако **не применены**. По правилу проекта они уходят через CI после мерджа в `main`, поэтому мердж этой ветки означает выкатку схемы 4.46 в прод.

## 8. Инструкции владельцу

**Посмотреть изменения:**

```powershell
cd C:\Users\rzhus\nysana-wt\v3rc1
git log --oneline 09389db..HEAD
git diff 09389db..HEAD --stat
```

**Запустить приложение локально** (нужны Docker и локальная база):

```powershell
cd C:\Users\rzhus\nysana-wt\v3rc1
npx supabase start
npx supabase migration up
cd apps\nysana
flutter run -d chrome --dart-define-from-file=config/local.json
```

`npx supabase start` поднимает твою прежнюю локальную базу `nysana` с её данными. `migration up` докатывает на неё две миграции RC1, ничего не стирая. Файл `apps/nysana/config/local.json` уже создан, git его игнорирует. В нём только локальный URL и anon key; ключ у прежней базы тот же стандартный локальный.

**Повторить проверки:**

```powershell
py -3 tool/v3_release_gate.py verify
py -3 tool/v3_release_gate.py local-db
```

**Принять.** Если всё устраивает, ветку нужно запушить и открыть PR. Я этого не делал, жду твоего «да». После зелёного CI и мерджа миграции сами уйдут в облако.

**Откатить.**
- До пуша: просто не использовать ветку, `main` не тронут. Удалить ветку: `git worktree remove C:\Users\rzhus\nysana-wt\v3rc1`, затем `git branch -D feat/nysana-v3-rc1`.
- После мерджа: `git revert -m 1 <merge-коммит>`. Миграции RC1 только добавляют объекты (view, функции, live_arena), поэтому откат кода безопасен. Если понадобится откатить схему, это делается отдельной миграцией.

**Локальные базы после работы.** Изолированный стенд `nysana-rc1` я остановил, временную правку `supabase/config.toml` откатил. Прежняя база `nysana` не тронута (том `supabase_db_nysana`) и запускается как обычно: `npx supabase start` из `C:\Users\rzhus\nysana-wt\main`.

**Временные вещи:**
- worktree `C:\Users\rzhus\nysana-wt\rc1base` (ветка `tmp/rc1-base`): точка, где применялся патч. После ревью можно удалить: `git worktree remove C:\Users\rzhus\nysana-wt\rc1base`, затем `git branch -D tmp/rc1-base`.
- `C:\Users\rzhus\nysana-wt\rc1_artifacts\`: скриншоты и логи gate.
