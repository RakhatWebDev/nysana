### Task 6: Lease и fencing

**Files:** `lib/src/lease.dart`, `test/it/lease_test.dart`.

**Interfaces:** `final class Lease { Future<bool> tryAcquire(); int get epoch; Future<void> heartbeat(); Future<void> release(); }` — advisory lock (`pg_try_advisory_lock(7201)` в собственной сессии), после захвата `update worker_lease set epoch = epoch + 1, holder = @h, heartbeat_at = now() returning epoch` (внутри `proj_begin` не нужно: эпоха меняется до записи); `StaleEpoch` — исключение, когда `proj_begin` падает с `stale_epoch`; обработчик в `main` выходит с кодом 3.

**Tests (it):** первый `tryAcquire` → true, второй экземпляр → false, пока первый держит; после `release` второй захватывает, эпоха +1; запись первого с его старой эпохой → `StaleEpoch`, строки не записаны; heartbeat обновляет `heartbeat_at`.

- [ ] Commit `feat(worker): advisory lease with epoch fencing`.

