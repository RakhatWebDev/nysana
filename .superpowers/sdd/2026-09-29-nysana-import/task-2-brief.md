### Task 2: Каркас `tools/atyrau`

**Files:** `tools/atyrau/pubspec.yaml`, `bin/atyrau.dart`, `lib/src/cli.dart`, `README.md` (заглушка), `.github/workflows/atyrau.yml`.

**Contract:** пакет чистого Dart, зависимости `nysana_core`, `nysana_worker` (path), `postgres`, `args`, `yaml`, `uuid`. Команды `precheck | import | recompute | compare | run | synth` с разбором аргументов и понятными ошибками; коды выхода: 0 — успех, 1 — ошибка, 2 — есть неописанные расхождения/нерешённые пункты precheck.

**Tests:** разбор аргументов каждой команды; неизвестная команда → код 1 и справка.

- [ ] Commit `feat(atyrau): tool scaffold and CI`.
