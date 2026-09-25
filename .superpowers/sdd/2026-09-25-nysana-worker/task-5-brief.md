### Task 5: `PgStore` — чтение

**Files:** `lib/src/pg_store.dart`, `test/it/support/db.dart` (как `server/db_it/test/support/db.dart`: мир `tests.world`, `actAs`, `submit`), `test/it/pg_store_read_test.dart`.

**SQL-контракт `readAbove`:**
```sql
select l.*, nysana_private.admitted(l) as admitted
from public.event_log l
where l.tournament_id = @t
  and (l.tx_id, l.seq) > (@tx::xid8, @seq)
  and l.tx_id < pg_snapshot_xmin(pg_current_snapshot())
  and l.ingest_status <> 'rejected'
order by l.tx_id, l.seq
limit @limit
```
`admittedEventsOfStage`: `where l.stage_id = @s and nysana_private.admitted(l)`, порядок `(tx_id, seq)`.

Подключение: `Connection.open` с `NYSANA_DB_URL`, сразу `set role nysana_worker`.

**Tests (it):** события, закоммиченные в другой транзакции, отдаются по порядку; незакоммиченная транзакция держит горизонт — её события и события после неё не отдаются, пока она открыта; отклонённые не отдаются; `admitted` = true для принятого и для выпущенного из карантина, false для невыпущенного; `stageInputs` для неначатого этапа — `null`.

- [ ] Commit `feat(worker): postgres store — horizon reads and stage inputs`.

