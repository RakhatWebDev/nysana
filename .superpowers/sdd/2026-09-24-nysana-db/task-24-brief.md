### Task 24: Синхронизация спецификации, README, полный прогон

**Files:**
- Modify: `docs/superpowers/specs/2026-09-24-nysana-db-design.md` (новый раздел 13)
- Modify: `docs/superpowers/specs/2026-09-23-nysanalive-core-design.md` (§2.8, §3.1, §3.6)
- Modify: `README.md`

**Interfaces:**
- Consumes: всё предыдущее.
- Produces: спецификация совпадает с кодом; в README есть инструкция по запуску БД и тестов.

- [ ] **Step 1: Раздел 13 дополнения**

Дописать в конец `docs/superpowers/specs/2026-09-24-nysana-db-design.md`:

```markdown
## 13. Уточнения, принятые при планировании

Дополняют разделы выше; перечислены в плане `docs/superpowers/plans/2026-09-24-nysana-db.md` («Решения плана»).

1. Причины карантина не обрывают конвейер (§6.2): они копятся, проверки на отказ продолжаются; сработал отказ — `rejected`, иначе `quarantined` с первой причиной по приоритету `manual_import`, `device_revoked`, `lease_expired`, `outside_assignment`, `authority_required`, `client_time_out_of_lease`. Шаги 1–5 обрывают конвейер, как и прежде.
2. `quarantine.resolved(accept)` заново проверяет дополнительные условия события; не прошедшее получает исход `reject` с причиной.
3. `manual_import` загружает человек с `quarantine.resolve` (`event_log.uploaded_by`), автор события — исходный; шаги прав 14–15 не выполняются.
4. Код `supersedes_target_other_unit` не используется: единица исправления берётся из цели; проверяются этап цели и класс цели (`supersedes_target_invalid`).
5. `stage.validated` дополнительно требует: нет открытых протестов (`open_protests`) и открытых окон протеста (`protest_window_open`).
6. `stage.scoring_closed` проверяет существующие стороны: ни одна не в `entered`.
7. Размер `payload` — `octet_length(payload::text)`.
8. Добавления к схеме: `event_log.side`, `level`, `uploaded_by`; `event_payload_schema.legacy_import_allowed`; `stage.scoring_closed_at`, `bracket_size`; `tournament.import_owned`; таблицы `stage_field`, `protest_case`, `ingest_rate`, `draw_ticket`, `platform_setting`, `event_type_rule`; `tournament_id`/`org_id` у проекций.
9. Внутреннее событие (автопротест при `disputed`) — вставка из `AFTER`-триггера журнала; права и окно протеста для него не проверяются.
10. `draw_lots` подтверждает своё событие билетом в `draw_ticket`.
11. Счётчики присваиваются только `accepted` и `quarantined`, после проверки условий.
12. `quarantine.resolved` блокирует этапы выбранных событий `FOR UPDATE` (а не `FOR SHARE`, §6.4).
13. Переутверждение правил, затрагивающее `certified`/`published` этапы, требует `authority_ref` на решение окончательной инстанции (жюри при включённых апелляциях, иначе решённый протест коллегии или перенесённое решение); без него — отказ `authority_required`. Вступившее переутверждение возвращает затронутые этапы `validated`/`certified`/`published` в `open` (опубликованный публикуется заново только после новой сертификации) и ставит воркеру `recompute_job(reason = rules_reapproved)` со списком этапов и их состоянием до отката — основа `rules_change_report`.
14. Исторический протест (`legacy_import`) переносится мимо окна протеста; решение — `protest.legacy_decided`.
15. Для события уровня этапа видимость в `events_since` — по дисциплине и категории области назначения (без мишени и делегации); события уровня турнира `events_since` не отдаёт.
16. `person_public` (§7) реализован не представлением, а грантами колонок `person` для вошедших (без даты рождения и идентификаторов); полные данные — `person_full`.
17. Разбор карантина блокирует этапы строго в порядке `stage_id`, затем единицы в порядке `id`.
18. Права на колонки `person` действуют для роли целиком: вошедшие не читают `birth_date`; полные данные — только `person_full` (`security definer`) для секретаря турнира, где человек заявлен, администратора федерации его страны и оператора.
```

- [ ] **Step 2: Правки основной спецификации**

В `docs/superpowers/specs/2026-09-23-nysanalive-core-design.md`:

- §3.6, блок `event_log`: после строки `on_behalf_of_person_id NULL, source text,` добавить строку

  ```
    side NULL, level NULL, uploaded_by NULL,     -- дополнение подпроекта 2, §13 п. 8
  ```

- §2.8, таблица блокировок: в конец таблицы добавить строку

  ```
  | `quarantine.resolved` | этапы выбранных событий `FOR UPDATE`, затем их единицы `FOR UPDATE` по `id` (дополнение подпроекта 2, §13 п. 12) |
  ```

- §3.4, блок `stage`: после `stage_event_no)` добавить `scoring_closed_at, bracket_size` с комментарием `-- ведёт триггер; дополнение подпроекта 2`.

- [ ] **Step 3: README**

Дописать в `README.md`:

````markdown
## База данных (подпроект 2)

Схема, триггер приёма, RLS и тесты — в `supabase/`. Supabase CLI закреплён в `package.json` (версия 2.117.0) и вызывается только через `npx`.

```bash
npm ci
npx supabase start -x studio,imgproxy,storage-api,edge-runtime,logflare,vector,mailpit,postgres-meta
npx supabase db reset          # применить все миграции
npx supabase test db           # pgTAP
(cd server/db_it && dart pub get && dart test)   # конкурентность и сверка каталога
```

Каталог событий и случаи соответствия генерирует ядро:

```bash
(cd packages/core && dart run tool/export_sql.dart)
```

Сгенерированные файлы (`supabase/migrations/*_core_catalog_v*.sql`, `supabase/tests/generated/*`) руками не правятся; тест ядра `test/export/generated_files_test.dart` падает, если они устарели.
````

- [ ] **Step 4: Полный прогон**

Run: `cd packages/core && dart pub get && dart format --output=none --set-exit-if-changed . && dart analyze --fatal-infos && dart test -p vm,chrome`
Expected: PASS.

Run: `cd packages/core && dart run tool/export_sql.dart && git status --porcelain ../../supabase`
Expected: пустой вывод — сгенерированные файлы совпадают с закоммиченными.

Run (корень): `npx supabase db reset && npx supabase test db`
Expected: `All tests successful.` и `Result: PASS`.

Run: `cd server/db_it && dart format --output=none --set-exit-if-changed . && dart analyze --fatal-infos && dart test`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add docs README.md
git commit -m "docs: sync specs with subproject 2 planning rulings; database section in README

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```
