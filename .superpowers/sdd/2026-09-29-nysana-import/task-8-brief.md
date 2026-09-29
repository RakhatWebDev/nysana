### Task 8: `import` — события

**Files:** `lib/src/import/events.dart`, `test/it/import_events_test.dart`.

**Contract:** §7.5 основной спецификации: `source: legacy_import`, роль `nysana_import`, без аренды и устройства, через `submit_events` (тот же триггер). `client_recorded_at` — из полей аудита, иначе ближайшее связанное событие с пометкой `time_inferred`. Квалификация: `score.entered` по подходам (стрелы или `end_total`) → `score.submitted` → подтверждение `legacy`; `tie.resolved(protocol)` для равенств внутри топ-N (порядок из протокола/expected); `tie.resolved(shootoff)` на границе; посев строит ядро (rank из Firestore не копируется); матчи: `roundScores`, `shootOff1/2`; победитель без счёта → `match.legacy_result(... flags: [legacy_no_score])`; протесты → `protest.filed` + `protest.legacy_decided`; этапы → `stage.legacy_certified`. Порядок: квалификация → воркер строит проекции → `stage.started` сетки (сверка посева, §13 подпроекта 2) → сетка. `event_id` — UUID v5 от ключа источника; повтор → `duplicate`. Каждый статус, кроме `accepted`/`duplicate`, — в `import_report.md`.

**Tests (it):** на синтетике все события приняты; заложенный победитель без счёта и `time_inferred` — в отчёте; повторный импорт — только `duplicate`; окна протеста импортированных единиц уже истекли.

- [ ] Commit `feat(atyrau): import events through the ingest trigger`.

**Controller rulings (after Tasks 2–3):** квалификация — `score.entered` с `input: end_total` (итог подхода); дуэли — стрелы из `arrowsByRound`, иначе итог. `protest.legacy_decided(outcome)` — исход из `precheck_decisions.yaml` (`protest_outcomes`); текст заметки старой системы не переносится (может содержать имена).

**From Tasks 2–3 fix round:** import refuses to run when any `FirestoreExport.issues` entry names a document in the import scope (athletes, matches, protests, bracket_config of the imported disciplines); issues outside the scope (e.g. unrelated documents) do not block. `archiveResults` are `ArchivedAthlete` (raw + optional parsed) and are never imported. Match protest `category` is already normalised (case-insensitive, from the match id).

**Note (after Tasks 4–6):** command handlers take `(args, out, err)`; raw values from source documents are never written to files — use the masking helper (`value #<hash8> (N chars)`) as precheck does.

**Controller ruling (after Task 1 review):** in the old app `shootOffScore_*` is a placement PRIORITY (judge_shootoff_screen.dart:95-101 writes `priority = groupSize - i`), not a shot score. Legacy priorities go into `tie.resolved.order` only — never into `shootoff_scores`. `shootoff_scores` only from the transcribed protocol's `shootoff` column when present (parsed per the Task 9 rule, e.g. `1+33`). A boundary `tie.resolved` rejected with `invalid_value` must appear in import_report.md with the core reason code (`boundaryShootoffScoreError`).

**Controller ruling (after Task 1 re-review):** `arrows` in `shootoff_scores` are always a full record from the first arrow of phase 1; when only part is known (e.g. the protocol's `1+33` column gives totals), send `total` alone without `arrows`. The core accepts late-phase readings on Jamby, so it cannot catch a mistyped phase-1 arrow — the producer must follow this rule.
