import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:nysana_core/nysana_core.dart' show coreVersion;
import 'package:postgres/postgres.dart';

import 'config.dart';
import 'http.dart';
import 'lease.dart';
import 'log.dart';
import 'loop.dart';
import 'pg_store.dart';
import 'recompute.dart';
import 'store.dart';

/// Коды выхода процесса (глобальные ограничения подпроекта 3).
abstract final class ExitCode {
  static const ok = 0;
  static const other = 1;
  static const schemaMismatch = 2;
  static const staleEpoch = 3;
  static const leaseLost = 4;
}

/// Период сердцебиения аренды (§4 шаг 5).
const heartbeatEvery = Duration(seconds: 5);

/// Верхняя граница экспоненциальной задержки повтора после ошибки БД (§12).
const maxBackoff = Duration(seconds: 30);

/// Весь жизненный цикл процесса воркера (§4, §5, §11): хранилище →
/// проверка `schema_version` → `/health`/`/metrics` → аренда (standby ждёт)
/// → возврат зависших заданий пересчёта и проверка версии ядра → цикл до
/// [stop]. Возвращает код выхода ([ExitCode]); `bin/worker.dart` только
/// передаёт его в `exit`.
///
/// [onHttp] получает поднятый HTTP-сервер (тесты узнают порт при
/// `httpPort: 0`).
Future<int> runWorker(
  WorkerConfig config, {
  required Log log,
  required Future<void> stop,
  void Function(HttpServer server)? onHttp,
}) async {
  var stopping = false;
  final stopped = Completer<void>();
  unawaited(
    stop.then((_) {
      stopping = true;
      if (!stopped.isCompleted) stopped.complete();
    }),
  );

  final PgStore store;
  try {
    store = await PgStore.connect(config.dbUrl);
  } on Object catch (e, st) {
    log.error('cannot connect to the database', error: e, stack: st);
    return ExitCode.other;
  }
  final status = WorkerStatus();
  final health = _HealthConnection(config.dbUrl);
  HttpServer? http;
  Connection? leaseConnection;
  Lease? lease;
  try {
    final schema = await store.schemaVersion();
    if (schema != expectedSchemaVersion) {
      log.error(
        'schema_version mismatch: database has $schema, '
        'worker expects $expectedSchemaVersion',
      );
      return ExitCode.schemaMismatch;
    }

    // Своё соединение: запрос на соединении store посреди его runTx
    // package:postgres отвергает, а /health не должен ждать цикл.
    http = await serveHttp(config.httpPort, status, health.stats);
    onHttp?.call(http);
    log.info('http listening on ${http.port}');

    leaseConnection = await openWorkerConnection(config.dbUrl);
    lease = Lease(leaseConnection, holder: config.holder);
    final wake = Waker();
    leaseConnection.channels['events'].listen((_) => wake.wake());

    // Standby: ждать блокировку, пробуя раз в pollMs (§4 шаг 2).
    while (!await lease.tryAcquire()) {
      if (stopping) return ExitCode.ok;
      await Future.any([
        Future<void>.delayed(Duration(milliseconds: config.pollMs)),
        stopped.future,
      ]);
      if (stopping) return ExitCode.ok;
      if (!await lease.isAlive()) {
        log.error('lease session lost while in standby');
        return ExitCode.leaseLost;
      }
    }
    final epoch = lease.epoch;
    log.epoch = epoch;
    status
      ..role = WorkerRole.active
      ..epoch = epoch;
    log.info('lease acquired');

    // Сразу после смены эпохи — до первого checkCoreVersion/recomputeStep
    // (task-14-brief): задания, зависшие в running у прежнего экземпляра.
    final requeued = await store.requeueRunningJobs();
    if (requeued > 0) log.warn('requeued $requeued running recompute job(s)');

    final queue = RecomputeQueue(
      store,
      epoch: epoch,
      coreVersion: coreVersion,
      log: log,
    );
    // §3: до первого прохода цикла — advanceCursor перезаписывает
    // worker_cursor.core_version, и расхождение потерялось бы.
    for (final tournamentId in await store.cursorTournaments()) {
      await queue.checkCoreVersion(tournamentId);
    }
    final loop = WorkerLoop(
      store,
      epoch: epoch,
      coreVersion: coreVersion,
      log: log,
      onFold: status.foldMs.observe,
    );

    var iteration = 0;
    var failures = 0;
    var lastHeartbeat = DateTime.now();
    while (!stopping) {
      if (!await lease.isAlive()) {
        log.error('lease session lost');
        return ExitCode.leaseLost;
      }
      if (!store.isOpen) {
        log.error('store connection lost');
        return ExitCode.other;
      }
      Duration pause;
      try {
        if (DateTime.now().difference(lastHeartbeat) >= heartbeatEvery) {
          await lease.heartbeat();
          lastHeartbeat = DateTime.now();
        }
        wake.reset();
        await loop.iterate();
        await queue.recomputeStep(
          Duration(milliseconds: config.recomputeBudgetMs),
        );
        iteration++;
        if (config.selfCheckEvery > 0 &&
            iteration % config.selfCheckEvery == 0) {
          await queue.selfCheck();
        }
        failures = 0;
        pause = Duration(milliseconds: config.pollMs);
      } on StaleEpoch {
        log.error('stale epoch: another instance holds the lease');
        return ExitCode.staleEpoch;
      } on Object catch (e, st) {
        // §12: ошибка БД — повтор с экспоненциальной задержкой.
        failures++;
        pause = Duration(
          milliseconds: min(
            maxBackoff.inMilliseconds,
            config.pollMs * pow(2, min(failures, 16)).toInt(),
          ),
        );
        log.error(
          'iteration failed, retrying in ${pause.inMilliseconds} ms',
          error: e,
          stack: st,
        );
      }
      if (stopping) break;
      await Future.any([
        Future<void>.delayed(pause),
        wake.next(),
        stopped.future,
      ]);
    }
    log.info('stopping');
    return ExitCode.ok;
  } on StaleEpoch {
    log.error('stale epoch: another instance holds the lease');
    return ExitCode.staleEpoch;
  } on Object catch (e, st) {
    log.error('worker failed', error: e, stack: st);
    return ExitCode.other;
  } finally {
    await http?.close(force: true);
    await health.close();
    if (lease != null && status.role == WorkerRole.active) {
      try {
        await lease.release();
      } on Object {
        // Сессия потеряна — блокировка ушла вместе с ней.
      }
    }
    try {
      await leaseConnection?.close();
    } on Object {
      // уже закрыто.
    }
    try {
      await store.close();
    } on Object {
      // уже закрыто.
    }
  }
}

/// Соединение `/health`/`/metrics`: открывается при первом запросе и заново
/// после разрыва — пока БД недоступна, каждый запрос получает 503.
final class _HealthConnection {
  _HealthConnection(this._dbUrl);

  final String _dbUrl;
  Future<PgStore>? _store;

  Future<HealthStats> stats() async {
    final pending = _store ??= PgStore.connect(_dbUrl);
    try {
      final store = await pending;
      if (!store.isOpen) throw StateError('health connection closed');
      return await store.healthStats();
    } on Object {
      if (identical(_store, pending)) _store = null;
      rethrow;
    }
  }

  Future<void> close() async {
    final pending = _store;
    _store = null;
    try {
      await (await pending)?.close();
    } on Object {
      // не открылось или уже закрыто.
    }
  }
}

/// Пробуждение цикла по `LISTEN events` (§5.2 шаг 1). [reset] — перед
/// проходом цикла: всё закоммиченное до него проход и так прочитает.
/// Уведомление, пришедшее во время прохода, не теряется — следующее [next]
/// завершается сразу.
final class Waker {
  bool _pending = false;
  Completer<void>? _waiter;

  void wake() {
    _pending = true;
    final w = _waiter;
    if (w != null && !w.isCompleted) w.complete();
  }

  void reset() => _pending = false;

  Future<void> next() {
    if (_pending) return Future.value();
    final w = _waiter = Completer<void>();
    return w.future;
  }
}
