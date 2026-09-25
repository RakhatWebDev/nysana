### Task 9: Запись проекций и каналы

**Files:** `lib/src/projection.dart`, `lib/src/broadcast.dart`, `test/unit/projection_test.dart`, `test/it/write_test.dart`.

**Interfaces:** `StageWrite diffStage(ProjectionSet next, ProjectionSet current)` — upsert изменившихся строк, delete исчезнувших; `PgStore.writeStage` — одна транзакция: `select nysana_private.proj_begin(@epoch)`, delete/upsert по таблицам, upsert `proj_stage_status`, затем `realtime.send(payload, 'projection', 't:<tid>:public', false)` только если турнир `public` и `realtime.send(..., 't:<tid>:staff', true)` — форматы §8 спецификации.

**Отсутствующая таблица ≠ пустая (решение контролёра после ревью 7–8):** ключ таблицы, отсутствующий в `ProjectionSet.tables`, означает «эта свёртка таблицу не ведёт» — диф её не трогает (ни upsert, ни delete); пустой список означает «строк нет» — существующие строки этапа удаляются. Для error-набора трогается только `proj_stage_status`.

**Tests:** unit — отсутствующая таблица не порождает delete, пустая — порождает; диф: неизменная строка не пишется; исчезнувшая удаляется; jsonb-поля сравниваются канонически. it — после записи строки видны; сообщение в `realtime.messages` появляется только после коммита (вторая сессия до коммита не видит); приватный турнир — нет сообщения в публичном канале; `stale_epoch` откатывает всё.

- [ ] Commit `feat(worker): diffed projection writes with commit-bound broadcasts`.

