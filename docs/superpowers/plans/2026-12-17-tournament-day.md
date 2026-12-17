# План: турнирный день

Спек: `docs/superpowers/specs/2026-12-17-tournament-day-design.md`.

## PR A — карточка матча и «Моё выступление» (шаг 1)

1. Миграция `20270103000100_tournament_day.sql` (4.38): `program_formats`,
   `match_preview`. pgTAP `supabase/tests/tournament_day.test.sql`:
   формат из параметров, непубличный турнир — пусто, скрытое имя — пусто,
   личные встречи по дереву слияний, трофеи без текущего турнира.
2. `packages/competitions`: модели `ProgramFormat`, `MatchPreview`;
   `CompetitionsRepository.programFormats` (в `TournamentData.formats`,
   ошибка функции — пустая карта, чтобы старая база не ломала страницу) и
   `matchPreview(matchId)`; фейк-репозиторий.
3. `view/match_card.dart`: чистый `buildMatchCardView(data, matchId)` —
   стороны (квалификация, посев, путь, точность, факты), без UI. Тесты.
4. `view/performance_story.dart`: `buildPerformanceStory(data, MyProgram)`
   — строки истории и данные картинки. Тесты.
5. Виджеты: `MatchCardPage` (обычный и крупный режим), `PerformanceStoryCard`,
   `story_image.dart` (рисование 1080×1350 `dart:ui`). `MatchCard` в сетке
   получает `onTap`.
6. Приложение: маршрут `/tournaments/:slug/match/:id` (вне оболочки,
   `?big=1`), нажатие на матч в сетке, «Поделиться» (`share_plus`).
7. l10n kk/ru/en, карта системы (задача «турнирный день»), CI зелёный.
8. Слить после PR 89 и PR 91 (порядок миграций), проверить на Атырау.

## PR B — голосование «Кто победит» (шаг 2)

Сделано: миграция 4.42 (4.39–4.41 заняли PR 93, 96, 95): `match_vote`, `predictor_alias`, `vote_setting` + функции;
pgTAP. Клиент: кнопки у матча, проценты после своего голоса, псевдоним при
первом голосе, вкладка «Прогнозы» (таблица). Админка: «Голосование с
круга». Веб `/t/`: проценты у матчей.

## PR C — «идёт на рекорд» (шаг 3, после PR 91)

Сделано раньше голосования (PR 91 уже в main). Миграция 4.39
`qualification_progress`; клиентский расчёт по `public_country_records`
(`view/record_pace.dart`); строка в таблице квалификации; звание рекордсмена
на карточке матча. Отметки рекордов в «Моём выступлении» — позже.
