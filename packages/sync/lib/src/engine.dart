import 'dart:async';

import 'clock.dart';
import 'lease.dart';
import 'local_state.dart';
import 'model.dart';
import 'outbox.dart';
import 'receiver.dart';
import 'revocation.dart';
import 'sender.dart';
import 'session.dart';
import 'signing.dart';
import 'store.dart';
import 'transport.dart';

/// Ввод сейчас невозможен (нет автора, устройство отозвано, аренда
/// отозвана): экран объясняет причину [reason].
final class InputClosed implements Exception {
  const InputClosed(this.reason);
  final String reason;
  @override
  String toString() => 'InputClosed($reason)';
}

/// Итог одного цикла [SyncEngine.runOnce] — для экрана.
final class CycleReport {
  /// Этапы, чьё локальное состояние изменилось (пришли события или ответы).
  final Set<String> stages = {};

  /// Записи, получившие серверный статус.
  final List<OutboxEntry> acked = [];

  /// Авторы, которым нужен повторный вход для досылки.
  final Set<String> needsLogin = {};

  /// Изменения прав текущего автора.
  AccessChange? access;

  /// Поправка часов по ответу сервера и превышен ли порог (§5).
  Duration? clockOffset;
  bool clockSkewed = false;

  /// Сеть или сервер недоступны в этом цикле.
  bool offline = false;

  /// Шаги отзыва по авторам (§6.6).
  final Map<String, RevocationStep> revocation = {};

  /// Цикл прерван ошибкой (хранилище, неожиданный ответ): повтор — по
  /// таймеру опроса, записи `sent` возвращены в очередь.
  Object? error;

  /// Снимок области после `stage.started` перечитать не удалось (не сеть и
  /// не сессия: неожиданный ответ или хранилище). Остальной цикл выполнен;
  /// перечитывание повторится следующим циклом.
  Object? scopeError;
}

/// Движок синхронизации турнира (§2 `engine`): собирает модули и выполняет
/// один цикл «отправить → разобрать отзыв и права → получить → продлить
/// аренду → стереть досланное». Цикл запускают запись события, сигнал
/// служебного канала, таймер опроса и срок повтора отправки.
final class SyncEngine {
  SyncEngine({
    required this.tournamentId,
    required SyncStore store,
    required SyncTransport transport,
    required SessionVault vault,
    Clock clock = const SystemClock(),
    this.pollInterval = const Duration(seconds: 15),
    this.accessInterval = const Duration(minutes: 1),
    LeaseManager? leases,
    EventSigner signer = const Ed25519Signer(),
  }) : _store = store,
       _transport = transport,
       _clock = clock,
       outbox = Outbox(store, clock, signer: signer),
       sender = Sender(store, transport, clock),
       receiver = Receiver(store, transport),
       sessions = Sessions(store, vault, clock),
       local = LocalState(store),
       leases =
           leases ?? LeaseManager(store, transport, clock, signer: signer) {
    revocation = Revocation(store, transport, this.leases, clock);
  }

  final String tournamentId;
  final SyncStore _store;
  final SyncTransport _transport;
  final Clock _clock;

  /// Опрос без сигнала канала (§11: 15 с).
  final Duration pollInterval;

  /// Права перечитываются по сигналу `lease`/`assignment`, по ответу
  /// `not_authorized`/`out_of_scope` и не реже этого — на случай
  /// пропущенного сигнала.
  final Duration accessInterval;
  bool _accessDue = true;
  DateTime? _accessAt;

  final Outbox outbox;
  final Sender sender;
  final Receiver receiver;
  final Sessions sessions;
  final LocalState local;
  final LeaseManager leases;
  late final Revocation revocation;

  final _reports = StreamController<CycleReport>.broadcast();
  StreamSubscription<StaffSignal>? _signals;
  Timer? _poll;
  Timer? _retry;
  Future<void>? _running;
  bool _again = false;
  bool _stopped = true;

  /// Итоги циклов, запущенных [start].
  Stream<CycleReport> get reports => _reports.stream;

  /// Восстановление после падения процесса и запуск фоновой работы:
  /// записи `sent` без ответа снова `pending` (§3 п. 2).
  Future<void> start() async {
    await recover();
    _stopped = false;
    _signals = _transport.staffSignals(tournamentId).listen((s) {
      if (s.kind == 'lease' || s.kind == 'assignment') _accessDue = true;
      if (Receiver.wakesUp(s)) wake();
    });
    _poll = Timer.periodic(pollInterval, (_) => wake());
    wake();
  }

  /// Восстановление после падения процесса без фоновой работы.
  Future<void> recover() => _store.resetSent();

  Future<void> stop() async {
    _stopped = true;
    await _signals?.cancel();
    _poll?.cancel();
    _retry?.cancel();
    await _running;
    await _reports.close();
  }

  /// Просит цикл; запросы во время цикла сливаются в один следующий.
  void wake() {
    if (_stopped) return;
    if (_running != null) {
      _again = true;
      return;
    }
    _running = _loop();
  }

  Future<void> _loop() async {
    try {
      do {
        _again = false;
        CycleReport report;
        try {
          report = await runOnce();
        } on Object catch (e) {
          // Цикл один в полёте: отправки сейчас нет, и записи, оставшиеся
          // `sent` после сбоя, можно вернуть в очередь.
          report = CycleReport()..error = e;
          try {
            await _store.resetSent();
          } on Object {
            // Хранилище недоступно — вернёт recover() при следующем старте.
          }
        }
        if (!_reports.isClosed) _reports.add(report);
        _scheduleRetry();
      } while (_again && !_stopped);
    } finally {
      _running = null;
    }
  }

  void _scheduleRetry() {
    _retry?.cancel();
    final at = sender.notBefore;
    if (at == null || _stopped) return;
    _retry = Timer(at.difference(_clock.now()), wake);
  }

  /// Вход автора на устройстве (§5): текущий автор, устройство, аренда и
  /// снимок области. [previousSecret] — сессия предыдущего автора для
  /// фоновой досылки его очереди.
  Future<Lease> signIn(
    String userId, {
    required Map<String, Object?> scope,
    required String deviceLabel,
    required String platform,
    String? previousSecret,
  }) async {
    await sessions.switchTo(userId, previousSecret: previousSecret);
    // Права вошедшего перечитываются ближайшим циклом, а не через
    // accessInterval после прав предыдущего автора: его область могла
    // расшириться, пока он не работал на планшете (C2).
    _accessDue = true;
    final device = await leases.ensureDevice(
      userId,
      label: deviceLabel,
      platform: platform,
    );
    if (device.revokedAt != null) {
      // Вход на отозванном устройстве — только досылка (§6.6).
      throw const InputClosed('device_revoked');
    }
    return leases.startWork(userId, tournamentId, scope);
  }

  /// Запись события текущим автором (§3 п. 1). Истёкшая аренда ввод не
  /// закрывает (события уйдут в карантин); отозванные аренда или
  /// устройство — закрывают.
  Future<OutboxEntry> record({
    required String type,
    required Map<String, Object?> payload,
    String? stageId,
    String source = 'device',
    String? supersedesEventId,
    String? onBehalfOfPersonId,
    String? authorityRef,
  }) async {
    final user = await sessions.current();
    if (user == null) throw const InputClosed('signed_out');
    final device = await leases.device(user);
    if (device == null) throw const InputClosed('no_device');
    if (device.revokedAt != null) throw const InputClosed('device_revoked');
    final lease = await leases.lease(user, tournamentId);
    if (lease == null) throw const InputClosed('no_lease');
    if (lease.revoked) throw const InputClosed('lease_revoked');
    final entry = await outbox.record(
      tournamentId: tournamentId,
      stageId: stageId,
      type: type,
      payload: payload,
      authorUserId: user,
      authorPersonId: lease.personId,
      deviceId: device.deviceId,
      leaseId: lease.id,
      source: source,
      supersedesEventId: supersedesEventId,
      onBehalfOfPersonId: onBehalfOfPersonId,
      authorityRef: authorityRef,
      signingSeed: await leases.signingSeed(user, device.deviceId),
    );
    wake();
    return entry;
  }

  /// Один цикл работы. Не бросает на сбоях сети — они в отчёте.
  Future<CycleReport> runOnce() async {
    final report = CycleReport();
    final user = await sessions.current();
    final authors = {?user, ...await sessions.saved()};

    // 1. Отправка: свой автор и фоновые сохранённые сессии.
    final flush = await sender.flush(authors: authors);
    report
      ..acked.addAll(flush.acked)
      ..needsLogin.addAll(flush.needsLogin)
      ..offline = flush.failed;
    report.stages.addAll([for (final e in flush.acked) ?e.stageId]);
    final serverNow = flush.serverNow;
    if (serverNow != null) {
      final offset = await recordServerTime(_store, _clock, serverNow);
      report
        ..clockOffset = offset
        ..clockSkewed = offset.abs() > clockSkewWarning;
    }

    // 2. Отзыв устройства и смена прав.
    for (final a in flush.deviceRevoked) {
      await revocation.onDeviceRevoked(a);
    }
    if (user != null && flush.permissionsChanged.contains(user)) {
      await _refreshAccess(user, report);
    }

    // 3. Получение от имени текущего автора.
    if (user != null) {
      final pull = await receiver.pull(user, tournamentId);
      report.stages.addAll(pull.stages);
      if (pull.needsLogin) report.needsLogin.add(user);
      report.offline = report.offline || pull.failed;
      // Снимок области (§4) перечитывается при новом stage.started, а не
      // только на «Начать работу»: судья, получивший аренду до фактического
      // старта этапа, иначе остаётся с пустым локальным полем/сеткой до
      // следующего продления аренды, часами позже (I3). Повод — отметка,
      // записанная вместе со страницей: перечитывание повторяется каждым
      // циклом, пока не удастся.
      if (!pull.failed &&
          await _store.meta(scopeStaleKey(tournamentId)) == true) {
        await _reloadScope(user, report);
      }
      final at = _accessAt;
      if (!pull.failed &&
          report.access == null &&
          (_accessDue ||
              at == null ||
              !_clock.now().isBefore(at.add(accessInterval)))) {
        await _refreshAccess(user, report);
        // Область расширилась — курсор возвращён к началу: дотянуть
        // события новой части области сразу, не следующим циклом.
        if (report.access?.cursorReset ?? false) {
          final again = await receiver.pull(user, tournamentId);
          report.stages.addAll(again.stages);
          if (again.needsLogin) report.needsLogin.add(user);
          report.offline = report.offline || again.failed;
        }
      }
      try {
        await leases.renewIfDue(user, tournamentId);
      } on StartWorkRefused {
        // Продлить нельзя (назначение снято, турнир окончен): ввод
        // продолжится до конца срока, затем события уйдут на проверку.
      } on SessionExpired {
        report.needsLogin.add(user);
      }
    }

    // 4. Отзыв: досылка или стирание по каждому автору устройства.
    for (final a in {...authors, ...flush.deviceRevoked}) {
      final alive = !report.needsLogin.contains(a);
      final step = await revocation.step(a, tournamentId, sessionAlive: alive);
      if (step != RevocationStep.none) report.revocation[a] = step;
      // Досылка отозванного устройства — следующим циклом.
      if (step == RevocationStep.drain) _again = true;
      // Стирание снимает и секрет сохранённой сессии автора (§12): строку
      // сессии стёр purgeAuthor, секрет в SessionVault — здесь (I4).
      if (step == RevocationStep.wiped) await sessions.forget(a);
    }
    await sessions.dropDrained();
    return report;
  }

  /// Перечитывает снимок области (§4) для нового `stage.started`. Отметка
  /// снимается только вместе с записью снимка; при любой ошибке остаётся,
  /// и остальной цикл выполняется.
  Future<void> _reloadScope(String user, CycleReport report) async {
    try {
      final snapshot = await _transport.loadScope(user, tournamentId);
      await _store.transaction((tx) async {
        await tx.putScope(tournamentId, snapshot);
        await tx.putMeta(scopeStaleKey(tournamentId), null);
      });
    } on TransportUnavailable {
      report.offline = true;
    } on SessionExpired {
      report.needsLogin.add(user);
    } on Object catch (e) {
      report.scopeError = e;
    }
  }

  Future<void> _refreshAccess(String user, CycleReport report) async {
    try {
      report.access = await revocation.refresh(user, tournamentId);
      _accessDue = false;
      _accessAt = _clock.now();
    } on TransportUnavailable {
      report.offline = true;
    } on SessionExpired {
      report.needsLogin.add(user);
    }
  }

  /// Локальное состояние этапа для экрана.
  Future<LocalStage?> stage(String stageId) =>
      local.stage(tournamentId, stageId);
}
