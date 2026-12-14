import 'dart:async';
import 'dart:convert';

import 'package:nysana_sync/nysana_sync.dart';

/// One end of one archer on the judge's screen.
final class JudgeEnd {
  const JudgeEnd({
    required this.total,
    required this.arrows,
    required this.status,
    this.reason,
  });

  final int? total;
  final List<int?>? arrows;

  /// The end's state (platform spec §9): not sent, unofficial, confirmed by
  /// the server, published, or a problem for the head judge.
  final ScreenStatus status;

  /// The server's reason when the end was rejected or quarantined.
  final String? reason;
}

/// What the judge sees for one stage: ends by `<entryId>:<end>`.
final class JudgeBoard {
  const JudgeBoard({
    this.ends = const {},
    this.unsent = 0,
    this.offline = false,
    this.inputClosed,
  });

  final Map<String, JudgeEnd> ends;

  /// Ends written on this phone and not yet answered by the server.
  final int unsent;
  final bool offline;

  /// Why input is closed (`lease_revoked`, `device_revoked`, …); null while
  /// the judge may enter ends.
  final String? inputClosed;

  JudgeEnd? end(String entryId, int end) => ends['$entryId:$end'];
}

/// Work could not start: `start_work` refused, the device is revoked, or
/// the server cannot be reached ([code] `offline`).
final class JudgeDeskError implements Exception {
  const JudgeDeskError(this.code);
  final String code;
  @override
  String toString() => 'JudgeDeskError($code)';
}

/// The judge's side of one tournament: lease, end entry and the offline
/// queue. The app runs it on the sync engine ([EngineJudgeDesk]); widget
/// tests use a fake.
abstract interface class JudgeDesk {
  /// A lease for this tournament with exactly [scope] is held and not
  /// revoked.
  Future<bool> isWorking(Map<String, Object?> scope);

  /// «Начать работу»: device, lease and the scope snapshot.
  Future<void> startWork(Map<String, Object?> scope);

  /// Writes one end (`score.entered` + `score.submitted`). Exactly one of
  /// [total] and [arrows].
  Future<void> enterEnd({
    required String stageId,
    required String entryId,
    required int end,
    int? total,
    List<int>? arrows,
  });

  Future<JudgeBoard> board(String stageId);

  /// Fires after each sync cycle and each written end.
  Stream<void> get changes;

  /// Sends the queue and pulls news now.
  Future<void> syncNow();

  Future<void> close();
}

/// [JudgeDesk] on [SyncEngine] for the signed-in [userId].
final class EngineJudgeDesk implements JudgeDesk {
  EngineJudgeDesk({
    required this.engine,
    required this.store,
    required this.transport,
    required this.userId,
    required this.platform,
    required this.deviceLabel,
  }) {
    _reports = engine.reports.listen((r) {
      _offline = r.offline;
      _changes.add(null);
    });
  }

  final SyncEngine engine;
  final SyncStore store;
  final SyncTransport transport;
  final String userId;

  /// `device_platform`: android, ios or web (the server takes no judges
  /// from the web in v1).
  final String platform;
  final String deviceLabel;

  final _changes = StreamController<void>.broadcast();

  static bool _sameScope(Map<String, Object?> a, Map<String, Object?> b) =>
      jsonEncode(_sorted(a)) == jsonEncode(_sorted(b));

  static Object? _sorted(Object? v) => switch (v) {
    final Map<Object?, Object?> m => {
      for (final k in (m.keys.map((k) => '$k').toList()..sort()))
        k: _sorted(m[k]),
    },
    final List<Object?> l => [for (final x in l) _sorted(x)],
    _ => v,
  };

  late final StreamSubscription<CycleReport> _reports;
  bool _offline = false;
  bool _running = false;

  String get _tournamentId => engine.tournamentId;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<bool> isWorking(Map<String, Object?> scope) async {
    final lease = await engine.leases.lease(userId, _tournamentId);
    // One lease per tournament: work on another programme of the same
    // tournament (another assignment) needs a lease with its own scope.
    final working =
        lease != null &&
        !lease.revoked &&
        _sameScope(lease.scope, scope) &&
        await engine.sessions.current() == userId;
    if (working) await _run();
    return working;
  }

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    await engine.start();
  }

  @override
  Future<void> startWork(Map<String, Object?> scope) async {
    try {
      await engine.signIn(
        userId,
        scope: scope,
        deviceLabel: deviceLabel,
        platform: platform,
      );
    } on StartWorkRefused catch (e) {
      throw JudgeDeskError(e.code);
    } on InputClosed catch (e) {
      throw JudgeDeskError(e.reason);
    } on TransportUnavailable {
      throw const JudgeDeskError('offline');
    } on SessionExpired {
      throw const JudgeDeskError('signed_out');
    }
    await _run();
  }

  @override
  Future<void> enterEnd({
    required String stageId,
    required String entryId,
    required int end,
    int? total,
    List<int>? arrows,
  }) async {
    assert((total == null) != (arrows == null), 'total or arrows');
    final subject = {'subject': 'end', 'entry_id': entryId, 'end': end};
    try {
      await engine.record(
        stageId: stageId,
        type: 'score.entered',
        payload: {
          'subject': subject,
          'value': arrows != null
              ? {'kind': 'arrows', 'arrows': arrows}
              : {'kind': 'total', 'total': total},
        },
      );
      await engine.record(
        stageId: stageId,
        type: 'score.submitted',
        payload: {'subject': subject},
      );
    } on InputClosed catch (e) {
      throw JudgeDeskError(e.reason);
    }
    _changes.add(null);
  }

  @override
  Future<JudgeBoard> board(String stageId) async {
    var local = await engine.stage(stageId);
    if (local == null && !_offline) {
      // The scope snapshot is not here yet (first cycle still running).
      await engine.runOnce();
      local = await engine.stage(stageId);
    }
    String? closed;
    final lease = await engine.leases.lease(userId, _tournamentId);
    final device = await engine.leases.device(userId);
    if (device?.revokedAt != null) {
      closed = 'device_revoked';
    } else if (lease == null) {
      closed = 'no_lease';
    } else if (lease.revoked) {
      closed = 'lease_revoked';
    }
    if (local == null) {
      return JudgeBoard(offline: _offline, inputClosed: closed);
    }
    final keys = {
      for (final u in local.unitScores)
        if (u.side == 1 && u.unitKey.startsWith('end:')) u.unitKey: u,
    };
    final server = <String, ServerUnitScore>{};
    final ids = [for (final k in keys.keys) ?local.unitIdByKey[k]];
    if (ids.isNotEmpty && !_offline) {
      try {
        for (final s in await transport.unitScores(
          userId,
          _tournamentId,
          ids,
        )) {
          if (s.side == 1) server[s.unitId] = s;
        }
      } on Object {
        // Unofficial until the server answers.
      }
    }
    // The latest own `score.entered` per end: its server answer wins over
    // the unit's state when it was refused.
    final latest = <String, OutboxEntry>{};
    for (final e in await store.outbox(
      tournamentId: _tournamentId,
      authorUserId: userId,
    )) {
      final env = e.envelope;
      if (env['type'] != 'score.entered' || env['stage_id'] != stageId) {
        continue;
      }
      final subject = ((env['payload'] as Map?)?['subject'] as Map?) ?? {};
      latest['end:${subject['entry_id']}:${subject['end']}'] = e;
    }
    final ends = <String, JudgeEnd>{};
    for (final MapEntry(key: key, value: u) in keys.entries) {
      final unit = unitStatus(
        local,
        key,
        server: switch (local.unitIdByKey[key]) {
          final id? => server[id],
          null => null,
        },
      );
      final own = latest[key];
      final status = own == null ? unit : eventStatus(own, unit: unit);
      ends[key.substring(4)] = JudgeEnd(
        total: u.total,
        arrows: u.arrows,
        status: status,
        reason: own?.serverStatus?.reason,
      );
    }
    // An end the server refused never reaches the local fold: show it from
    // the queue, so the judge sees why and can enter it again.
    for (final MapEntry(key: key, value: own) in latest.entries) {
      final status = eventStatus(own);
      if (status != ScreenStatus.rejected &&
          status != ScreenStatus.conflict &&
          status != ScreenStatus.quarantined) {
        continue;
      }
      final value = (own.envelope['payload'] as Map?)?['value'] as Map?;
      final arrows = (value?['arrows'] as List?)?.cast<int?>();
      ends[key.substring(4)] = JudgeEnd(
        total:
            (value?['total'] as num?)?.toInt() ??
            arrows?.fold<int>(0, (s, a) => s + (a ?? 0)),
        arrows: arrows,
        status: status,
        reason: own.serverStatus?.reason,
      );
    }
    return JudgeBoard(
      ends: ends,
      unsent: latest.values.where((e) => e.sendState != SendState.acked).length,
      offline: _offline,
      inputClosed: closed,
    );
  }

  @override
  Future<void> syncNow() async {
    if (_running) {
      engine.wake();
    } else {
      final r = await engine.runOnce();
      _offline = r.offline;
      _changes.add(null);
    }
  }

  @override
  Future<void> close() async {
    await _reports.cancel();
    if (_running) await engine.stop();
    await _changes.close();
  }
}
