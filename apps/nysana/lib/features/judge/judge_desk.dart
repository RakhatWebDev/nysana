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

/// One match for the judge: the values of rounds and shoot-off phases by
/// side, and the result the phone's own fold gives.
final class JudgeMatchBoard {
  const JudgeMatchBoard({
    this.scores = const {},
    this.status = 'pending',
    this.winnerSide,
    this.method = 'none',
    this.total1 = 0,
    this.total2 = 0,
    this.flags = const [],
    this.completed = false,
    this.unsent = 0,
    this.offline = false,
    this.inputClosed,
  });

  /// `round:<round>:<side>` and `so:<phase>:<side>` → the value entered.
  final Map<String, JudgeEnd> scores;
  final String status;
  final int? winnerSide;
  final String method;
  final int total1;
  final int total2;
  final List<String> flags;

  /// `match.completed` is in.
  final bool completed;
  final int unsent;
  final bool offline;
  final String? inputClosed;

  JudgeEnd? round(int round, int side) => scores['round:$round:$side'];
  JudgeEnd? shootoff(int phase, int side) => scores['so:$phase:$side'];

  bool get decided => status == 'decided';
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

  /// Writes one round or shoot-off phase of a match: [subject] is the core
  /// subject (`round` or `shootoff`). Exactly one of [total] and [arrows].
  Future<void> enterScore({
    required String stageId,
    required Map<String, Object?> subject,
    int? total,
    List<int>? arrows,
  });

  /// A match-level event of the judge: `match.completed` or
  /// `shootoff.measured`.
  Future<void> recordMatch({
    required String stageId,
    required String type,
    required Map<String, Object?> payload,
  });

  Future<JudgeMatchBoard> matchBoard(String stageId, String matchId);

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
  }) => enterScore(
    stageId: stageId,
    subject: {'subject': 'end', 'entry_id': entryId, 'end': end},
    total: total,
    arrows: arrows,
  );

  @override
  Future<void> enterScore({
    required String stageId,
    required Map<String, Object?> subject,
    int? total,
    List<int>? arrows,
  }) async {
    assert((total == null) != (arrows == null), 'total or arrows');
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
  Future<void> recordMatch({
    required String stageId,
    required String type,
    required Map<String, Object?> payload,
  }) async {
    try {
      await engine.record(stageId: stageId, type: type, payload: payload);
    } on InputClosed catch (e) {
      throw JudgeDeskError(e.reason);
    }
    _changes.add(null);
  }

  /// Why input is closed for this judge now, or null.
  Future<String?> _closed() async {
    final lease = await engine.leases.lease(userId, _tournamentId);
    final device = await engine.leases.device(userId);
    if (device?.revokedAt != null) return 'device_revoked';
    if (lease == null) return 'no_lease';
    if (lease.revoked) return 'lease_revoked';
    return null;
  }

  @override
  Future<JudgeMatchBoard> matchBoard(String stageId, String matchId) async {
    var local = await engine.stage(stageId);
    if (local == null && !_offline) {
      await engine.runOnce();
      local = await engine.stage(stageId);
    }
    final closed = await _closed();
    if (local == null) {
      return JudgeMatchBoard(offline: _offline, inputClosed: closed);
    }
    // Unit key (`round:<m>:<r>`, `so:<m>:<phase>`) + side → screen key.
    String? screenKey(String unitKey, int side) {
      final parts = unitKey.split(':');
      if (parts.length != 3 || parts[1] != matchId) return null;
      return '${parts[0]}:${parts[2]}:$side';
    }

    final units = [
      for (final u in local.unitScores)
        if (screenKey(u.unitKey, u.side) != null) u,
    ];
    final server = <String, ServerUnitScore>{};
    final ids = {for (final u in units) ?local.unitIdByKey[u.unitKey]};
    if (ids.isNotEmpty && !_offline) {
      try {
        for (final s in await transport.unitScores(
          userId,
          _tournamentId,
          ids.toList(),
        )) {
          server['${s.unitId}:${s.side}'] = s;
        }
      } on Object {
        // Unofficial until the server answers.
      }
    }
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
      if (subject['match_id'] != matchId) continue;
      final kind = subject['subject'] == 'round' ? 'round' : 'so';
      final n = kind == 'round' ? subject['round'] : subject['phase'];
      latest['$kind:$n:${subject['side']}'] = e;
    }
    final scores = <String, JudgeEnd>{};
    for (final u in units) {
      final key = screenKey(u.unitKey, u.side)!;
      final unit = unitStatus(
        local,
        u.unitKey,
        side: u.side,
        server: switch (local.unitIdByKey[u.unitKey]) {
          final id? => server['$id:${u.side}'],
          null => null,
        },
      );
      final own = latest[key];
      scores[key] = JudgeEnd(
        total: u.total,
        arrows: u.arrows,
        status: own == null ? unit : eventStatus(own, unit: unit),
        reason: own?.serverStatus?.reason,
      );
    }
    for (final MapEntry(key: key, value: own) in latest.entries) {
      final status = eventStatus(own);
      if (status != ScreenStatus.rejected &&
          status != ScreenStatus.conflict &&
          status != ScreenStatus.quarantined) {
        continue;
      }
      final value = (own.envelope['payload'] as Map?)?['value'] as Map?;
      final arrows = (value?['arrows'] as List?)?.cast<int?>();
      scores[key] = JudgeEnd(
        total:
            (value?['total'] as num?)?.toInt() ??
            arrows?.fold<int>(0, (s, a) => s + (a ?? 0)),
        arrows: arrows,
        status: status,
        reason: own.serverStatus?.reason,
      );
    }
    final league = local.league?.matches
        .where((m) => m.matchId == matchId)
        .firstOrNull;
    if (league != null) {
      return JudgeMatchBoard(
        scores: scores,
        status: league.status,
        winnerSide: league.winnerSide,
        method: league.status == 'decided' ? 'score' : 'none',
        total1: league.hits1,
        total2: league.hits2,
        flags: [
          for (final f in local.league!.flags)
            if (f.ref == matchId) f.code,
        ],
        completed: league.completedEventId != null,
        unsent: latest.values
            .where((e) => e.sendState != SendState.acked)
            .length,
        offline: _offline,
        inputClosed: closed,
      );
    }
    final match = local.elimination?.matches
        .where((m) => m.matchId == matchId)
        .firstOrNull;
    final r = match?.result;
    return JudgeMatchBoard(
      scores: scores,
      status: r?.status ?? 'pending',
      winnerSide: r?.winnerSide,
      method: r?.method ?? 'none',
      total1: r?.total1 ?? 0,
      total2: r?.total2 ?? 0,
      flags: [
        if (r != null)
          for (final f in r.flags) f.code,
      ],
      completed: r?.completedEventId != null,
      unsent: latest.values.where((e) => e.sendState != SendState.acked).length,
      offline: _offline,
      inputClosed: closed,
    );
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
