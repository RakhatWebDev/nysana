# План: открытый тур недели и кубок областей

Спецификация: `docs/superpowers/specs/2026-12-17-open-round-design.md`.

## PR 1 — база (схема 4.35)

1. Миграция `supabase/migrations/20261231000100_open_round.sql`:
   - `training_comp.open_week` + триггер проверки формата и неизменности;
   - `training_push` от версии `20261230000100_training_gear.sql` + `open_week`;
   - `club.region` (20 кодов) + `club_set_region`, `my_clubs` с `region`;
   - `nysana_private.training_trust`;
   - `nysana_private.open_round_season`, `nysana_private.open_round_exclusion`;
   - `nysana_private.open_round_results(from, to)` — попытки, первая попытка,
     свидетели, снятие;
   - `open_round_week`, `open_round_season`, `region_cup`;
   - `operator_open_round_seasons/_season_save/_season_delete/_week/_exclude`;
   - `schema_version` 4.35 (тесты, `server/worker/lib/src/config.dart`).
2. pgTAP `supabase/tests/open_round.test.sql`: формат доски, неизменность
   недели, первая попытка, три свидетеля, гость не в зачёте, пол, места с
   равенством, сезон best N, снятие оператором, кубок скрыт/виден, область
   только у руководителя.

## PR 2 — клиент (после мерджа PR 88, чтобы не конфликтовать в l10n)

1. `packages/sync`: `BoardSetup.openWeek`, `startOpenRoundBoard`,
   `BoardView.openWeek`, запрет «Ещё серия/круг/сетка» на доске тура,
   `openRoundWeekOf(DateTime)` (понедельник UTC+5), `TrainingTrust`.
2. `packages/club`: `OpenRoundRepository` (`week`, `season`, `regionCup`),
   модели, `ClubSummary.region`, `setRegion`, фейк для тестов.
3. Приложение: кнопка «Открытый тур» на странице клуба, метка на доске,
   экран `/open-round` (неделя/сезон, пол), карточка на главном, кубок
   областей (скрыт, пока `visible == false`), выбор области у руководителя,
   пометка доверия в истории и на тренировке. Тексты kk/ru/en.
4. Админка: экран «Открытый тур» — сезоны (создать/изменить/удалить),
   результаты недели со «Снять/Вернуть».
5. Карта системы `docs/architecture/map.json`: задачи открытого тура и кубка;
   плюс будущие задачи из брейншторма (рейтинг федерации, датчик попадания,
   доступность для пара-лучников).
