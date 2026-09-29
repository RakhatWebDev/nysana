### Task 3: Каркас пакета, конфиг, логи, CI

**Files:** `server/worker/{pubspec.yaml, analysis_options.yaml, dart_test.yaml}`, `lib/src/config.dart`, `lib/src/log.dart`, `test/unit/config_test.dart`, `test/unit/log_test.dart`; Modify `.github/workflows/*` — добавить шаг `server/worker`: `dart pub get && dart format --output=none --set-exit-if-changed . && dart analyze --fatal-infos && dart test test/unit` на каждый push и `dart test test/it` в задании с Supabase (как db_it).

**Interfaces:**
- `final class WorkerConfig { dbUrl, holder, httpPort, pollMs, recomputeBudgetMs, selfCheckEvery }`; `WorkerConfig.fromEnv(Map<String,String> env)` — бросает `ConfigError` с именем переменной при отсутствии `NYSANA_DB_URL`; значения по умолчанию из §2 спецификации.
- `final class Log { void info/warn/error/alarm(String msg, {String? tournamentId, String? stageId, int? seq, Object? error, StackTrace? stack}); }` пишет одну JSON-строку в `IOSink` (в тестах — буфер) с полями `ts, level, msg, tournament_id, stage_id, seq, epoch` (null-поля опускаются).

**Tests:** fromEnv с минимумом → значения по умолчанию; без `NYSANA_DB_URL` → `ConfigError('NYSANA_DB_URL')`; нечисловой `NYSANA_POLL_MS` → ошибка; лог: одна строка, валидный JSON, `level=alarm` для alarm, null-поля отсутствуют.

- [ ] Commit `feat(worker): package scaffold, config, json logs, ci`.

