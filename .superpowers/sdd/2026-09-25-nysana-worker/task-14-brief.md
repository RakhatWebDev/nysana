### Task 14: HTTP, main, Dockerfile

**Files:** `lib/src/http.dart`, `bin/worker.dart`, `Dockerfile`, `test/unit/http_test.dart`.

**Contract:** §11 спецификации: `/health` JSON (`role, epoch, horizon_age_ms, tournaments[{id, cursor_lag_ms}], stages_with_error, quarantine_open, recompute_queued`), 503 без БД; `/metrics` — текст Prometheus. `main`: config → проверка `schema_version` (≠ ожидаемой → код 2) → lease (standby ждёт) → цикл; сигнал `SIGTERM` → штатный выход 0. Dockerfile: `dart compile exe` в образе `dart:3.10`, запуск из `scratch`/`debian-slim`.

**Tests:** unit — формат `/health` и `/metrics` на подменных данных; 503 при недоступном store.

- [ ] Commit `feat(worker): health, metrics, entrypoint and container`.

