### Task 7: `import` — структура и реестр

**Files:** `lib/src/import/structure.dart`, `lib/src/import/registry.dart`, `test/it/import_structure_test.dart`.

**Contract:** §7.3–7.4 основной спецификации: организация ALTYN ORDA, `tournament` (`closed` в конце импорта), категории, 3 дисциплины × 2 категории на пресетах Task 1, этапы, делегации, `entry`/`entry_member`, `target_assignment` (`target_puta/_jamby/_qalqan`, иначе `targetAssignment`). Люди — через `person_claim` → `resolve_person_claim`; решения (`link`/`create`) сохраняются в `registry_decisions.yaml` и переиспользуются. Идентификаторы детерминированы: UUID v5 от ключей источника. Все записи — ролью, которой разрешено по подпроекту 2 (`nysana_import` / операции оператора организации); где прав не хватает — не обходить, а описать в отчёте исполнителя.

**Tests (it, локальный Supabase):** на синтетике структура создана; повторный запуск ничего не дублирует; сохранённые решения реестра применяются; `consent_status = unknown` у импортированных.

- [ ] Commit `feat(atyrau): import structure and registry`.

**Controller ruling (after Tasks 2–3):** параметры дисциплин импортируемого турнира — пресет Task 1, но квалификация `input: end_total` (старая система хранила только итог подхода); параметры новых турниров не меняются.

**Note (after Tasks 4–6):** command handlers take `(args, out, err)`; raw values from source documents are never written to files — use the masking helper (`value #<hash8> (N chars)`) as precheck does.

**Note (after Task 1):** the importer must set `settings.protest_board.quorum = 'majority'` on the tournament it creates (DB default is 'all').
