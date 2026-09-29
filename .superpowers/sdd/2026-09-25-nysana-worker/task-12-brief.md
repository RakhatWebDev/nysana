### Task 12: Проверка параметров

**Files:** `lib/src/params.dart`, `test/it/params_test.dart`.

**Contract:** выбор `select id, params from tournament_discipline where params_validated_hash is null and params_errors is null`; `validateParams`/`parseDisciplineParams` ядра; запись `update … set params_validated_hash = @h where id = @id and params = @p::jsonb` (или `params_errors = @e`), в транзакции с `proj_begin`. Хеш = `digestOf(params)` ядра — и именно его затем сверяет `rules.approve` (`params_validated_hash = payload.rules_hash`).

**Tests (it):** валидные параметры → хеш записан и `rules.approve` с этим хешем принимается; невалидные → `params_errors`; параметры изменились между чтением и записью → ничего не записано.

- [ ] Commit `feat(worker): discipline params validation`.

