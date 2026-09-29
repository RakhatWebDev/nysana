import 'package:postgres/postgres.dart';

/// Ключ advisory-блокировки воркера (§4): единственный активный экземпляр
/// держит `pg_advisory_lock(lockKey)` на отдельной сессии.
const int leaseLockKey = 7201;

/// Транзакция воркера начата `nysana_private.proj_begin(epoch)`, и БД
/// ответила `stale_epoch` (P0001, §4): эпоха аренды уже другая — другой
/// экземпляр стал главным, а этот зомби ничего не записал. `main` ловит это
/// исключение и выходит с кодом 3.
final class StaleEpoch implements Exception {
  const StaleEpoch();

  @override
  String toString() => 'StaleEpoch: another worker instance holds the lease';
}

/// `nysana_private.proj_begin(epoch)` в сессии [s] (обычно первая инструкция
/// пишущей транзакции воркера, §4 шаг 4) — переводит `stale_epoch` из БД в
/// [StaleEpoch]; любая другая ошибка идёт дальше как есть.
Future<void> projBegin(Session s, int epoch) async {
  try {
    await s.execute(
      Sql.named('select nysana_private.proj_begin(@epoch)'),
      parameters: {'epoch': epoch},
    );
  } on ServerException catch (e) {
    if (e.code == 'P0001' && e.message == 'stale_epoch') {
      throw const StaleEpoch();
    }
    rethrow;
  }
}

/// Единственный активный экземпляр воркера (§4): advisory lock на выделенной
/// сессии [_connection] плюс эпоха fencing в `worker_lease`. [_connection] не
/// используется ни для чего другого — блокировка сессионная, потеря сессии
/// теряет и блокировку.
final class Lease {
  Lease(this._connection, {required this.holder});

  final Connection _connection;

  /// `worker_lease.holder` — метка процесса (`NYSANA_WORKER_HOLDER`).
  final String holder;

  int? _epoch;

  /// Эпоха, полученная последним успешным [tryAcquire]. Читать до первого
  /// успешного захвата — ошибка использования.
  int get epoch {
    final e = _epoch;
    if (e == null) {
      throw StateError('Lease.epoch read before a successful tryAcquire()');
    }
    return e;
  }

  /// `pg_try_advisory_lock` на этой сессии (§4 шаг 2); при успехе —
  /// `epoch = epoch + 1` в `worker_lease` (шаг 3: кеши воркера сбрасываются
  /// заново с новой эпохой, это уже забота вызывающего). `worker_lease` не
  /// под `proj_guard` (в отличие от прочих `proj_*`-таблиц, задача 3
  /// подпроекта) — эпоха меняется этим же обновлением, без `proj_begin`.
  /// `false`, если блокировку уже держит другой экземпляр.
  Future<bool> tryAcquire() async {
    final locked = await _connection.execute(
      Sql.named('select pg_try_advisory_lock(@key)'),
      parameters: {'key': leaseLockKey},
    );
    if (locked.first.first != true) return false;
    try {
      final result = await _connection.execute(
        Sql.named('''
          update public.worker_lease
          set epoch = epoch + 1, holder = @holder, heartbeat_at = now()
          where singleton
          returning epoch
        '''),
        parameters: {'holder': holder},
      );
      _epoch = result.first.first! as int;
    } on Object {
      // Блокировка без эпохи бесполезна и мешала бы другому экземпляру:
      // отпускаем её (если сессия ещё жива) и отдаём ошибку вызывающему.
      try {
        await _connection.execute(
          Sql.named('select pg_advisory_unlock(@key)'),
          parameters: {'key': leaseLockKey},
        );
      } on Object {
        // Сессия потеряна — блокировка ушла вместе с ней.
      }
      rethrow;
    }
    return true;
  }

  /// Сессия блокировки жива (§4 шаг 6): `select 1` на ней. `false` —
  /// соединение потеряно, а с ним и блокировка; `main` выходит с кодом 4.
  Future<bool> isAlive() async {
    if (!_connection.isOpen) return false;
    try {
      await _connection.execute('select 1');
      return true;
    } on Object {
      return false;
    }
  }

  /// `heartbeat_at = now()` (§4 шаг 5); не проверяет и не меняет эпоху.
  Future<void> heartbeat() async {
    await _connection.execute(
      'update public.worker_lease set heartbeat_at = now() where singleton',
    );
  }

  /// Отпускает advisory lock. Эпоха в БД остаётся: следующий `tryAcquire`
  /// (этим же или другим экземпляром) увеличит её сам.
  Future<void> release() async {
    await _connection.execute(
      Sql.named('select pg_advisory_unlock(@key)'),
      parameters: {'key': leaseLockKey},
    );
    _epoch = null;
  }
}
