### Task 13: `proj_protest`

**Files:** `lib/src/protests.dart`, `test/it/protests_test.dart`.

**Contract:** для грязного этапа — строки `proj_protest` из `protest_case` этапа: `protest_event_id` (событие подачи), `unit_id`, `status`, `deadline` (дедлайн стороны), `signatures` = последние подписи по людям (`[{person_id, outcome, event_id}]`, канонически отсортированы), `appeal_status` null.

**Tests (it):** протест подан → строка `open` с дедлайном; две подписи разных исходов → `disagreement` и обе подписи; переподпись → решение.

- [ ] Commit `feat(worker): protest mirror projection`.

