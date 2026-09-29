### Task 5: `precheck`

**Files:** `lib/src/precheck.dart`, `test/precheck_test.dart`.

**Contract:** проверки §7.2 основной спецификации (только 0/1 в `shots`; длина подхода/раунда по пресету: 7×9 / 7×9 / 5×5 в квалификации, 3×9 / 3×9 / 3×5 в дуэли; ввод итогом 0–9; сумма `shots` = итог; перестрелки согласованы с `winnerId`) + манифест. Каждый пункт отчёта имеет стабильный id (от пути документа и вида проверки) и место для решения владельца в `precheck_decisions.yaml` (`data_error | format_param | fix`); `precheck` с нерешёнными пунктами → код 2. `precheck_report.md` — без имён.

**Tests:** на синтетике найдены ровно заложенные случаи; с файлом решений — код 0; id пунктов стабильны между запусками.

- [ ] Commit `feat(atyrau): precheck with owner decisions`.

**Controller rulings (after Tasks 2–3):** в квалификации Firestore — одно число на подход (стрел нет), поэтому проверка «только 0/1 в shots» — только для дуэлей (`arrowsByRound`); квалификация — ввод итогом подхода 0–N, это отдельный пункт отчёта вида `format_param` с предложенным решением «импорт квалификации итогом подхода». Каждый протест со статусом `resolved` — пункт отчёта; решение владельца `protest_outcomes: {<protest id>: upheld|rejected}` в `precheck_decisions.yaml`; без исхода — код 2.

**From the Tasks 2–3 review (Minor 8):** reopening a duel in the old app deletes `roundScores`/shoot-off values but not `arrowsByRound` — stale arrows can survive a reopen. The duel check "sum of arrows = round total" must account for this (compare only rounds that have a current `roundScores` entry; stale `arrowsByRound` rounds → info, not a discrepancy).

**From Tasks 2–3 fix round:** `readExport` no longer throws on unknown enum values; they are in `FirestoreExport.issues` (`ExportIssue`: doc path, field, raw value; the field parses as null / the list element is left out). Precheck lists every issue as an unresolved item (exit 2 until decided). Info-level warnings (`WarningLevel.info`, e.g. null round values, the permission-denied `athletes/*/results` downgrade) go into the report without blocking.
**From the Tasks 2–3 re-review:** (1) the `athletes/*/results` permission-denied downgrade is emitted as a plain warning by the reader — precheck must classify it as info (expected, no action), or change the reader to `warnings.info(...)`; (2) a reopened match (`reopenedAt` set) whose rounds were re-entered may have stale `arrowsByRound` even where `roundScores` exists — arrows disagreeing with the round total after a reopen → info, not a discrepancy.
