# Тренировки, вторая волна: план

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** матч один на один (живой и виртуальный соперник) со сбросом между подходами, свой ритуал на таймере, библиотека упражнений и журнал с разбором матчей.

**Architecture:** матч — третий вид блока (`match`) в дневнике тренировок: те же `training_block`/`training_end`, плюс колонки соперника; логика (счёт матча, виртуальный соперник, статистика, журнал) — чистые функции в `packages/sync`, экраны только рисуют. Ритуал и отметки упражнений — новые таблицы канала `training_push`/`training_pull`. Карточки упражнений — JSON в ассетах приложения.

**Tech Stack:** Flutter/Dart (riverpod, go_router, drift), Supabase Postgres (plpgsql, pgTAP), gen-l10n (kk/ru/en).

**Spec:** `docs/superpowers/specs/2026-12-14-training-wave2-design.md`

## Global Constraints

- Каждая часть = миграционный PR, потом клиентский PR. Клиентский PR открывается только после того, как `migrate-cloud` применил миграцию к облаку (иначе веб, который выходит сам при мердже, шлёт колонки, которых нет, и сервер навсегда помечает строки `rejected`).
- Миграции только расширяющие (`-- nysana:migration expand`), `schema_version` — следующая минорная (`"4.10"`, `"4.11"` …; воркер сверяет точное значение — `server/worker/lib/src/config.dart` и тесты `worker_role`, `name_hide` правятся в той же миграции), pgTAP-тест на каждую в `supabase/tests/`.
- Старые клиенты: блок `kind = 'match'` читается ими как `ends` (`BlockKind.fromWire`), это допустимо; неизвестная таблица в `training_pull` не должна валить синхронизацию (задача 1 — до первой новой таблицы).
- Тексты — kk, ru, en сразу (`apps/nysana/lib/l10n/app_*.arb`); цвета только из `packages/ui` (тест-страж `no_color_literals_test.dart`).
- Flutter 3.38.6 (как в CI); `dart format`, `flutter analyze`, `dart test` в `packages/sync`, `flutter test` в `apps/nysana`.
- PR, закрывающий задачу карты, ставит её статус в `docs/architecture/map.json`: новые задачи T28 «Матч один на один», T29 «Ритуал перед выстрелом», T30 «Библиотека упражнений», T31 «Журнал и разбор матчей» (фаза «Тренировки»).
- Формат матча по умолчанию: 3 подхода; стрел — `TrainingTarget.arrowsPerEnd` мишени (Жамбы 5, Қалқан/Пута 9, «Орта Азия» 7 — черновик). Перестрелки подходом нет; ничья → `shootoff_winner`.
- Ситуации виртуального соперника и числа: «Догоняю» старт −3 (выбор −2), «Соперник давит» уровень + 1,5 попадания за подход, «Удержи» старт +2 и уровень + 1 попадание за подход, «Ровный» уровень стрелка. Уровень — попадания за последние `progressWindowDays` (28) дней на этой мишени и дистанции.
- Сброс: 30 с, дыхание вдох 4 — пауза 4 — выдох 6; в матче включён, в остальных блоках выключен; пропуск одним касанием.
- Самочувствие 1–5; старые `mood`: good → 4, ok → 3, bad → 2.
- Карточки упражнений: у каждой `source` (URL или «обзор приложений»), тексты kk и ru обязательны, пометка «Из открытых источников, тренер пока не проверял».

## Review Focus

- Матч на мишени с зонами (Қалқан түрік, «Орта Азия»): подходы соперника — список очков по зонам мишени, проверка как у своих (`opponent_scores` ⊂ зоны). Тест в задаче 3.
- Матч бросили на середине и нажали «Закончить»: блок с отстрелянными подходами остаётся, итог «не доигран», в статистику матчей не идёт. Тест в задачах 3 и 13.
- Исправление подхода соперника после следующего подхода: счёт и разница пересчитываются, ничья появляется/исчезает. Тест в задаче 3.
- Виртуальный соперник без истории и с уровнем 100 % / 0 %: уровень спрашивается, очки не выходят за 0…стрел. Тест в задаче 4.
- Синхронизация со старым клиентом: строка блока `match`, отредактированная клиентом без колонок соперника, не теряет их (данные строки хранятся целиком и отправляются как есть). Тест в задаче 3 (drift-хранилка, round-trip неизвестных полей).

---

## Часть 1. Матч один на один (T28)

### Задача 1. Канал пропускает неизвестные таблицы

**Files:**
- Modify: `packages/sync/lib/src/training/model.dart`, `packages/sync/lib/src/training/channel.dart`
- Test: `packages/sync/test/unit/training_channel_test.dart`

**Interfaces:**
- Produces: `TrainingTable? TrainingTable.tryWire(String s)`; канал пропускает строки с неизвестной таблицей в ответе `training_pull` и в `rejected` `training_push`, курсор `server_seq` при этом двигается.

- [ ] Тест `pull skips rows of unknown tables`: транспорт отдаёт `[{table: 'routines', seq: 5, row: {...}}, {table: 'sessions', seq: 6, row: {...}}]` → `sync()` не бросает, в хранилке одна сессия, следующий pull идёт с `after = 6`.
- [ ] Тест `push ignores rejected entries of unknown tables`.
- [ ] Прогнать — падает с `FormatException`.
- [ ] `tryWire` в `model.dart`; в `channel.dart:142` и `:163` — `tryWire`, `null` → `continue`.
- [ ] `dart test test/unit/training_channel_test.dart` — зелёный; коммит.

### Задача 2. Миграция матча

**Files:**
- Create: `supabase/migrations/20261215000100_training_match.sql`, `supabase/tests/training_match.test.sql`

**Interfaces:**
- Produces (колонки): `training_block.kind ∈ {count, ends, match}`; `training_block.opponent_kind text check in ('person','virtual')`, `opponent_name text ≤ 100`, `opponent_person_id text ~ '^KZ-[0-9]{4,}$'`, `virtual_scenario text check in ('catch_up','pressure','hold','even')`, `virtual_level numeric(4,3) 0..1`, `start_diff smallint -20..20`, `shootoff_winner text check in ('me','opponent')`, `reflection_tags text[] ⊂ {'trailing','pressure','led_relaxed','target_panic','steady'}`, `routine_helped text check in ('yes','no','skipped')`, `reflection_note text ≤ 500`; `training_end.opponent_hits smallint 0..arrows`, `opponent_scores smallint[]` (длина = `arrows`, значения 0–10).
- Правила: колонки соперника у блока не `match` — `null` (check); у `match` `opponent_kind` обязателен, `virtual_*` только при `virtual`; у подхода матча ровно одно из `opponent_hits`/`opponent_scores` по `scoring` блока, у остальных блоков оба `null` (`training_end_guard`); `training_end_guard` пускает подходы к `ends` и `match`.
- `training_push`: новые колонки в insert и `on conflict do update` для `blocks` и `ends`; `schema_version` → `"4.10"`.

- [ ] pgTAP `training_match.test.sql` (по образцу `training_stance.test.sql`): матч с живым соперником и подходом `hits`+`opponent_hits` принят; матч на `zones` с `opponent_scores` принят; `opponent_hits` у блока `ends` → `training_invalid`; `opponent_hits > arrows` → `training_invalid`; `virtual_scenario` у `person` → `training_invalid`; `training_pull` отдаёт новые колонки; `kind` неизменяем (`training_block_kind_immutable` по-прежнему).
- [ ] Прогнать `supabase test db` — падает.
- [ ] Миграция: drop/add check `kind`, колонки, check-ограничения, `create or replace` `training_end_guard` и `training_push` (копия последней версии из `20261214000100_training_end_stance.sql` + новые колонки), версия.
- [ ] `supabase test db` — зелёный; коммит. **PR «миграция матча», мердж, дождаться зелёного `migrate-cloud`.**

### Задача 3. Матч в дневнике

**Files:**
- Modify: `packages/sync/lib/src/training/diary.dart`
- Create: `packages/sync/lib/src/training/match.dart` (экспорт в `packages/sync/lib/nysana_sync.dart`)
- Test: `packages/sync/test/unit/training_match_test.dart` (дневник на `MemoryTrainingStore` и `DriftTrainingStore` в памяти, как `training_diary_test.dart`)

**Interfaces:**
- Produces:
  - `enum BlockKind { count, ends, match }` (`fromWire`: `'match'` → `match`, прочее как было); `TrainingBlockInfo.isScored => kind != BlockKind.count` — всё, что сейчас проверяет `kind == BlockKind.ends`, переходит на `isScored` (`arrows`, `setup`, `lastSetup`, `_planned`, `_sameBlock`, `addEnd`/`_result`, прогресс).
  - `enum OpponentKind { person, virtual }`, `enum MatchScenario { catchUp, pressure, hold, even }` (wire `catch_up`, `pressure`, `hold`, `even`), `enum MatchSide { me, opponent }`.
  - `final class MatchSetup { BlockSetup block; OpponentKind opponent; String? opponentName; String? opponentPersonId; MatchScenario? scenario; double? level; int startDiff; }` (`block.plannedEnds` по умолчанию 3).
  - `TrainingEndInfo.opponentHits`, `.opponentScores`, `.opponentPoints`.
  - `final class MatchScore { int me; int opponent; int diff; int endsShot; int endsPlanned; MatchSide? winner; bool needsShootoff; bool finished; }`; `MatchScore matchScore(TrainingBlockInfo b)` в `match.dart`: `diff = me − opponent + startDiff`; `finished` — отстреляны все `planned_ends` и (diff ≠ 0 или задан `shootoff_winner`); `needsShootoff` — все подходы, diff = 0, победителя нет.
  - `TrainingBlockInfo`: `opponentKind`, `opponentName`, `opponentPersonId`, `scenario`, `level`, `startDiff`, `shootoffWinner`, `reflectionTags` (`List<String>`), `routineHelped`.
  - `TrainingDiary.addMatch(String sessionId, MatchSetup m) → Future<String>`; `addMatchEnd(String blockId, {int? hits, List<int>? scores, int? opponentHits, List<int>? opponentScores}) → Future<String>`; `updateEnd` получает те же `opponent*`; `setShootoffWinner(String blockId, MatchSide? side)`; `recentOpponents() → Future<List<String>>` (имена из прошлых матчей, новые первыми, без повторов, до 10).
- [ ] Тесты: матч Жамбы 3×5 — три подхода 4:5, 3:4, 5:3 → `MatchScore(me 12, opponent 12, diff 0, needsShootoff true)`; `setShootoffWinner(me)` → `winner me, finished`; `startDiff −3` сдвигает `diff`; подход соперника вне `0..arrows` → `RangeError`; на `qalqan_tr` `opponentScores [2,1,0,…]` принят, `[3,…]` → `ArgumentError`; правка подхода 1 соперника меняет `diff`; «Закончить» на 2-м подходе → блок остаётся, `finished false`; стрелы матча входят в `computeTrainingProgress` (своё, не соперника); drift round-trip: строка блока с полем `x_unknown` возвращается с ним же.
- [ ] Прогнать — падает.
- [ ] Реализация в `diary.dart` (`_addBlock` пишет колонки матча при `match`; `_result` дополняется результатом соперника по тому же `scoring`) и `match.dart`.
- [ ] `dart test` в `packages/sync` — зелёный; коммит.

### Задача 4. Виртуальный соперник

**Files:**
- Create: `packages/sync/lib/src/training/virtual_opponent.dart` (экспорт)
- Test: `packages/sync/test/unit/virtual_opponent_test.dart`

**Interfaces:**
- Consumes: `TrainingSessionView`, `TrainingTarget`, `progressWindowDays`.
- Produces:
  - `double? archerLevel(List<TrainingSessionView> sessions, {required String? targetKey, required double? distanceM, required DateTime now})` — доля попавших стрел (0..1) в блоках `ends`/`match` этой мишени и дистанции за 28 дней; меньше 30 стрел — `null`.
  - `final class VirtualOpponent { VirtualOpponent({required MatchScenario scenario, required double level, required List<int> zones, required int arrows, Random? random}); int get startDiff; ({int? hits, List<int>? scores}) nextEnd(); }`.
  - `startDiff`: catchUp −3 (−2 передаётся явно через `MatchSetup.startDiff`), hold +2, иначе 0.
  - `nextEnd` при `zones == [0,1]`: попадания ~ Binomial(arrows, p), `p = clamp(level + bonus/arrows, 0.05, 0.98)`, bonus: pressure 1.5, hold 1.0, иначе 0. При зонах: каждая стрела попадает с вероятностью p; попавшая получает зону, выбранную равномерно из ненулевых зон нижней половины, при pressure/hold — из верхней половины (у `qalqan_tr` нижняя = 1, верхняя = 2).
- [ ] Тесты с `Random(1)`: 1000 подходов `even`, level 0.6, 9 стрел → среднее 5.4 ± 0.3; `pressure` выше `even` минимум на 1.2; level 1.0 и 0.0 — всё в `0..arrows`; зоны «Орта Азия» — только из `[0..5]`; `archerLevel` без истории → `null`, 50 стрел 30 попаданий → 0.6; стрелы старше 28 дней не считаются.
- [ ] Прогнать — падает; реализовать; зелёный; коммит.

### Задача 5. Экран матча и сброс

**Files:**
- Modify: `apps/nysana/lib/features/training/block_sheet.dart`, `session_screen.dart`, `training_providers.dart`, `apps/nysana/lib/l10n/app_{kk,ru,en}.arb`, `docs/architecture/map.json`
- Create: `apps/nysana/lib/features/training/match_sheet.dart` (лист «Новый матч»: мишень, дистанция, подходов, стрел, соперник — поле имени с чипами `recentOpponents`, «Сканировать ID» (сканер из профиля, тот же QR `/p/KZ-…`), «Виртуальный» → ситуации; без уровня — вопрос «Сколько из N ты обычно попадаешь?»), `match_card.dart` (таблица «Я / соперник», счёт и разница цветом из `packages/ui`: отстаю / равно / веду; два `_HitsPad` или зоны по очереди «свои → соперника»; у виртуального подход соперника показан до ввода своего; ничья → «Кто ближе к центру?»; кнопка таймера), `reset_strip.dart` (полоса «Сброс 30 с» после подхода матча, кроме последнего; карточка с анимацией дыхания 4-4-6 и фразой-якорем; закрывается сама через 30 с, «Пропустить»)
- Test: `apps/nysana/test/features/training/match_test.dart`

**Interfaces:**
- Consumes: задачи 3, 4. Фраза-якорь до части 2 — строка l10n `trainingResetDefaultAnchor` («Свой ритуал. Одна стрела»).
- Produces: `Future<MatchSetup?> showMatchSheet(BuildContext, {required List<String> recentOpponents, required double? Function(String? targetKey, double? distanceM) levelOf})`; виджеты `MatchCard`, `ResetStrip({required String anchor, required VoidCallback onDone})`.

- [ ] Виджет-тесты (харнес с `MemoryTrainingStore`, как `training_test.dart`): «+ Блок» → «Матч» → имя «Ерлан» → три подхода → счёт 12:12 и вопрос «Кто ближе к центру?» → «Я» → «Победа»; виртуальный «Догоняю» — разница −3 до первого подхода и подход соперника виден до ввода своего; после 1-го подхода появляется «Сброс 30 с», «Пропустить» убирает; после последнего — нет; обычный блок — полосы нет.
- [ ] Прогнать — падает; реализовать; `flutter test`, `flutter analyze`, `dart format` — зелёные.
- [ ] `map.json`: T28 → done (задача добавлена в `tasks` и в сценарий тренировок). Коммит, **клиентский PR части 1**.

## Часть 2. Ритуал (T29)

### Задача 6. Миграция ритуала

**Files:** Create `supabase/migrations/20261216000100_training_routine.sql`, `supabase/tests/training_routine.test.sql`

**Interfaces:**
- Produces: `training_routine (id uuid pk, owner_id, steps jsonb, anchor_phrase text ≤ 120, client_updated_at, deleted_at, server_seq, server_updated_at)`; `steps` — массив 1..8 объектов `{title: text 1..60, seconds: int 1..60 | null}` (check-функция); RLS и права как у `training_template`; `training_push` раздел `routines` (после `goals` в массивах ключей); `training_pull` отдаёт `routines`; `schema_version` `"4.11"`.
- [ ] pgTAP: ритуал из 3 шагов принят и отдан pull-ом; 9 шагов, пустое `title`, `seconds 0` → `training_invalid`; чужой — не виден. Красный → миграция → зелёный; коммит, PR, мердж, ждать `migrate-cloud`. (Задача 1 уже в проде — старые клиенты пропустят `routines`.)

### Задача 7. Ритуал в дневнике

**Files:** Modify `model.dart` (`TrainingTable.routines`, после `goals`), `diary.dart`; Create `packages/sync/lib/src/training/routine.dart`; Test `packages/sync/test/unit/training_routine_test.dart`

**Interfaces:**
- Produces: `final class RoutineStep { String title; int? seconds; }`; `final class Routine { String id; List<RoutineStep> steps; String? anchorPhrase; }`; `TrainingDiary.routine() → Future<Routine?>` (последний по `client_updated_at` неудалённый); `saveRoutine(List<RoutineStep> steps, String? anchor)` (правит тот же `id`, если есть); шаблон из 7 шагов — строки l10n в UI (задача 8).
- [ ] Тесты: сохранить → прочитать; пересохранить — тот же `id`; 0 и 9 шагов → `ArgumentError`; синк в памяти доходит до транспорта разделом `routines`. Красный → реализация → зелёный; коммит.

### Задача 8. Экран ритуала и полоса на таймере

**Files:** Create `apps/nysana/lib/features/training/routine_screen.dart` (маршрут `/training/routine`; шаблон из 7 шагов спецификации при первом открытии; перетаскивание, удаление, «+ шаг», секунды, фраза-якорь); Modify `router.dart`, `training_screen.dart` (вход «Мой ритуал»), `end_timer_screen.dart` (полоса шагов, переключатель «Показывать ритуал» в prefs `nysana.training.showRoutine`, по умолчанию вкл., если ритуал есть), `reset_strip.dart` (фраза из ритуала), arb, `map.json` (T29 → done); Test `apps/nysana/test/features/training/routine_test.dart`

- [ ] Тесты: первый вход — 7 шагов шаблона, «Сохранить» → в дневнике ритуал; таймер показывает шаги через «·»; выключатель прячет; сброс в матче показывает свою фразу. Красный → реализация → зелёный (`flutter test`, `analyze`, `format`); коммит, клиентский PR.

## Часть 3. Библиотека упражнений (T30)

### Задача 9. Карточки упражнений

**Files:** Create `apps/nysana/assets/training/drills.json`, `apps/nysana/lib/features/training/drills.dart`; Modify `apps/nysana/pubspec.yaml` (assets); Test `apps/nysana/test/features/training/drills_test.dart`

**Interfaces:**
- Produces: `enum DrillKind { mind, technique }`; `enum DrillSituation { trailing, pressure, leading, targetPanic, beforeCompetition, everyTraining }`; `final class Drill { String id; DrillKind kind; Set<DrillSituation> situations; int minutes; int level /*1–3*/; Map<String, String> title; Map<String, List<String>> steps; List<(String phase, int seconds)>? breathing; String source; String? blockPurpose /* для «В тренировку»: 'technique' */; }`; `List<Drill> parseDrills(String json)` (бросает `FormatException` с id карточки).
- Содержимое: 7 карточек «Голова» и 5 «Техника» из спецификации, тексты своими словами kk и ru (en = ru до перевода интерфейса), `source` — URL World Archery / Psychology Today или `"apps-review"`; `breathing` у «Сброс 30 с» `[("in",4),("hold",4),("out",6)]` и квадратного `[("in",4),("hold",4),("out",4),("hold",4)]`.
- [ ] Тесты: файл из ассетов парсится; у каждой карточки есть `kk` и `ru` в `title` и `steps`, `source` непустой, id уникальны; битый JSON → `FormatException`. Красный → реализация → зелёный; коммит.

### Задача 10. Отметка «Сделал»

**Files:** Create `supabase/migrations/20261217000100_training_drill_log.sql`, `supabase/tests/training_drill_log.test.sql`; Modify `model.dart` (`TrainingTable.drillLog`, wire `drill_log`), `diary.dart`; Test `packages/sync/test/unit/training_drill_log_test.dart`

**Interfaces:**
- Produces: таблица `training_drill_log (id uuid, owner_id, drill_id text ~ '^[a-z0-9_]{1,64}$', done_on date, session_id uuid null → training_session, client_updated_at, deleted_at, server_seq, server_updated_at)`, push/pull раздел `drill_log`, `schema_version` `"4.12"`; `TrainingDiary.logDrill(String drillId, {String? sessionId}) → Future<String>`, `drillLog({DateTime? since}) → Future<List<DrillLogEntry>>` (`DrillLogEntry { String id; String drillId; DateTime doneOn; String? sessionId; }`).
- [ ] pgTAP (принято, плохой `drill_id` → `training_invalid`, pull отдаёт) — красный → миграция → зелёный; **миграционный PR, мердж, ждать `migrate-cloud`**; затем тесты дневника → реализация → зелёный; коммит.

### Задача 11. Экран библиотеки

**Files:** Create `drills_screen.dart` (маршрут `/training/drills`, вкладки «Голова»/«Техника», фильтр ситуаций чипами, пометка «Из открытых источников, тренер пока не проверял»), `drill_screen.dart` (`/training/drills/:id`: шаги, дыхательная анимация с отсчётом по `breathing`, иначе таймер на `minutes`; «Сделал» → `logDrill`; у `technique` «В тренировку» → блок `count` с `purpose technique` в идущей тренировке или новой); общий виджет дыхания вынести из `reset_strip.dart` в `breathing.dart`; Modify `router.dart`, `training_screen.dart`, arb, `map.json` (T30 → done); Test `drills_screen_test.dart`

- [ ] Тесты: 7 и 5 карточек во вкладках; фильтр «отстаю» оставляет только помеченные; «Сделал» пишет запись; «В тренировку» добавляет блок. Красный → реализация → зелёный; коммит, клиентский PR.

## Часть 4. Журнал и статистика матчей (T31)

### Задача 12. Миграция самочувствия

**Files:** Create `supabase/migrations/20261218000100_training_mood_scale.sql`, `supabase/tests/training_mood_scale.test.sql`

- Produces: `training_session.mood_before smallint 1..5`, `mood_after smallint 1..5`, push/pull; `schema_version` `"4.13"`.
- [ ] pgTAP (1 и 5 приняты, 0 и 6 → `training_invalid`) — красный → миграция → зелёный; PR, мердж, ждать `migrate-cloud`.

### Задача 13. Журнал и статистика в `packages/sync`

**Files:** Modify `diary.dart`; Create `packages/sync/lib/src/training/journal.dart`; Test `packages/sync/test/unit/training_journal_test.dart`

**Interfaces:**
- Produces:
  - `TrainingSessionInfo.moodBefore`, `.moodAfter` (`int?`; у старых: `moodAfter` из `mood` good 4 / ok 3 / bad 2); `startSession({BlockSetup? first, int? moodBefore})`; `setMoodBefore(String sessionId, int? v)`; `finish(..., int? moodAfter, ...)` пишет `mood_after` (старое `mood` больше не пишется); значения вне 1..5 → `RangeError`.
  - `setMatchReflection(String blockId, {List<String> tags = const [], String? routineHelped, String? note})` пишет `reflection_tags`, `routine_helped`, `reflection_note` (колонки из задачи 2); `TrainingBlockInfo.reflectionNote`.
  - `final class MatchStats { int wins; int losses; int comebacks; int trailedAfterFirst; int heldLeads; int ledAfterFirst; String? topTag; MatchStats live; MatchStats virtual; }`; `MatchStats computeMatchStats(List<TrainingSessionView> sessions)` — только `finished` матчи; «после 1-го подхода» — `diff` после первого подхода с учётом `startDiff`.
  - `sealed class JournalEntry { DateTime at; }` → `JournalSession`, `JournalMatch`, `JournalDrill`; `List<JournalEntry> journalEntries(List<TrainingSessionView> sessions, List<DrillLogEntry> drills)` — новые первыми.
- [ ] Тесты: старое `mood: 'bad'` → `moodAfter 2`; статистика на наборе из 5 матчей (2 отыгрыша из 3 отставаний, 1 удержание из 2, не доигранный не считается, живой/виртуальный раздельно, `topTag` — самый частый); журнал по датам. Красный → реализация → зелёный; коммит.

### Задача 14. Экраны журнала

**Files:** Modify `training_screen.dart` (при «Начать» — строка «Как ты сейчас?» 1–5, пропускаемая), `finish_sheet.dart` (шкала 1–5 вместо смайлов), `match_card.dart` (после итога — «Разобрать матч»: чипы «Где поплыл?», «Ритуал помог?», заметка; всё необязательно), `progress_screen.dart` (карточка «Матчи» по `computeMatchStats`, скрыта при 0 матчей); Create `journal_screen.dart` (`/training/journal`); Modify `router.dart`, arb, `map.json` (T31 → done); Test `journal_test.dart`

- [ ] Тесты: «Начать» → 3 → в сессии `moodBefore 3`; «Закончить» со шкалой; разбор матча сохраняет теги; журнал показывает тренировку, матч и упражнение по датам; карточка «Матчи» показывает «Отыгрался 2 из 3». Красный → реализация → зелёный; коммит, клиентский PR.
