import 'dart:async';

import 'package:nysana_core/nysana_core.dart' as core;
import 'package:nysana_sync/nysana_sync.dart';

/// Строка журнала подменного сервера.
final class FakeRow {
  FakeRow(this.envelope, this.author, this.status, this.reason);
  final Map<String, Object?> envelope;
  final String author;
  final String status;
  final String? reason;
}

/// Подменный сервер: приём `submit_events` по контракту подпроекта 2 и §7
/// (повтор своего — `duplicate` с исходным статусом, чужого —
/// `duplicate_mismatch`) и управляемые сбои.
final class FakeServer implements SyncTransport, DeviceKeys {
  FakeServer(this.clock);

  final Clock clock;

  /// Журнал в порядке записи.
  final List<FakeRow> log = [];
  final Map<String, FakeRow> _byId = {};
  final Map<String, String> _bySeq = {};

  /// Статус и причина для нового события; по умолчанию `accepted`.
  (String, String?) Function(Map<String, Object?> envelope) decide = (_) =>
      ('accepted', null);

  /// Сеть недоступна: вызов падает до сервера.
  bool offline = false;

  /// Ответ теряется: сервер записал пачку, клиент получил ошибку.
  bool loseResponse = false;

  /// Сколько элементов ответа отдать (частичный ответ), `null` — все.
  int? truncateResults;

  /// Событие получает `retry` столько раз, сколько указано.
  final Map<String, int> retries = {};
  int retryAfterMs = 700;

  /// Авторы с истёкшей сессией и те, чью сессию можно обновить.
  final Set<String> expired = {};
  final Set<String> refreshable = {};

  /// Сдвиг часов сервера относительно [clock].
  Duration skew = Duration.zero;

  /// Все вызовы `submit`: автор и `event_id` пачки.
  final List<(String, List<String>)> calls = [];

  static String _identity(Map<String, Object?> e) => core.canonicalJson(
    {...e}
      ..remove('source')
      ..remove('lease_id'),
  );

  @override
  Future<List<SubmitResult>> submit(
    String authorUserId,
    List<Map<String, Object?>> envelopes,
  ) async {
    if (offline) throw const TransportUnavailable('offline');
    if (expired.contains(authorUserId)) throw SessionExpired(authorUserId);
    if (envelopes.length > 100) throw StateError('batch over 100');
    calls.add((
      authorUserId,
      [for (final e in envelopes) e['event_id']! as String],
    ));
    final now = clock.now().add(skew).toIso8601String();
    final out = <SubmitResult>[];
    for (final e in envelopes) {
      out.add(SubmitResult({..._one(authorUserId, e), 'server_now': now}));
    }
    if (loseResponse) throw const TransportUnavailable('response lost');
    final n = truncateResults;
    return n == null ? out : out.take(n).toList();
  }

  Map<String, Object?> _one(String caller, Map<String, Object?> e) {
    final id = e['event_id']! as String;
    final left = retries[id] ?? 0;
    if (left > 0) {
      retries[id] = left - 1;
      return {
        'event_id': id,
        'status': 'retry',
        'reason': 'lock_timeout',
        'retry_after_ms': retryAfterMs,
      };
    }
    final author = e['author_user_id'] as String? ?? caller;
    final existing = _byId[id];
    if (existing != null) {
      if (existing.author == caller &&
          _identity(existing.envelope) == _identity(e)) {
        return {
          'event_id': id,
          'status': 'duplicate',
          'original_status': existing.status,
          'original_reason': ?existing.reason,
        };
      }
      return {'event_id': id, 'status': 'duplicate_mismatch'};
    }
    final seqKey = '${e['device_id']}/${e['client_seq']}';
    if (_bySeq.containsKey(seqKey)) {
      return {'event_id': id, 'status': 'duplicate_mismatch'};
    }
    if (author != caller && e['source'] != 'manual_import') {
      return {'event_id': id, 'status': 'rejected', 'reason': 'not_authorized'};
    }
    final (status, reason) = revokedDevices.containsKey(e['device_id'])
        ? ('quarantined', 'device_revoked')
        : decide(e);
    final row = FakeRow(Map.of(e), author, status, reason);
    log.add(row);
    _byId[id] = row;
    _bySeq[seqKey] = id;
    if (autoPublish && status == 'accepted') _publishAccepted(e, author);
    return {'event_id': id, 'status': status, 'reason': ?reason};
  }

  /// Журнал для `events_since`: строки по возрастанию курсора; `null` —
  /// строка, невидимая никому (чужая область для всех, `publishHidden`).
  /// [visibleTo], если не `null`, ограничивает видимость события этими
  /// пользователями (§10: разная область видимости у разных судей, C2) —
  /// курсор двигается для всех до этой строки одинаково, а сама строка
  /// приходит только тем, кому видна, как и делает настоящий `events_since`.
  final List<(SyncCursor, ServerEvent?, Set<String>?)> feed = [];
  int _tx = 100;

  /// Добавляет событие в журнал новой транзакцией и возвращает его.
  ServerEvent publish(
    ServerEvent Function(SyncCursor cursor) build, {
    Set<String>? visibleTo,
  }) {
    final c = SyncCursor('${++_tx}', 1, 1);
    final e = build(c);
    feed.add((c, e, visibleTo));
    return e;
  }

  /// Принятые события сразу попадают в журнал `events_since` с номерами,
  /// как их ставит приём (ingest_counters).
  bool autoPublish = false;
  final Map<String, int> _unitNo = {};
  final Map<String, String> _unitOf = {};
  int _stageNo = 0;

  void _publishAccepted(Map<String, Object?> e, String author) {
    final type = e['type']! as String;
    final payload = (e['payload'] as Map?)?.cast<String, Object?>() ?? {};
    final id = e['event_id']! as String;
    final target = e['supersedes_event_id'] as String?;
    final level = core.eventTypeRules[type]?.level;
    String? unit;
    int? unitEventNo;
    int? stageEventNo;
    int? seen;
    if (level == core.EventLevel.stage) {
      stageEventNo = ++_stageNo;
    } else {
      final subject = payload['subject'];
      unit = level == core.EventLevel.byTarget && target != null
          ? _unitOf[target]
          : subject is Map<String, Object?>
          ? 'U:${core.unitKeyOf(core.parseSubject(subject))}'
          : 'U:$id';
      unit ??= 'U:$id';
      unitEventNo = _unitNo[unit] = (_unitNo[unit] ?? 0) + 1;
      seen = _stageNo;
      _unitOf[id] = unit;
    }
    publish(
      (c) => ServerEvent(
        eventId: id,
        cursor: c,
        type: type,
        stageId: e['stage_id']! as String,
        unitId: unit,
        side: 1,
        level: level == core.EventLevel.stage ? 'stage' : 'unit',
        source: e['source'] as String? ?? 'device',
        authorPersonId: 'p-$author',
        payload: payload,
        supersedesEventId: target,
        effectiveAt: clock.now(),
        unitEventNo: unitEventNo,
        stageEventNo: stageEventNo,
        stageEventNoSeen: seen,
      ),
    );
  }

  /// Строка журнала, невидимая никому.
  void publishHidden() {
    final c = SyncCursor('${++_tx}', 1, 1);
    feed.add((c, null, null));
  }

  /// Все вызовы `events_since`: курсор запроса.
  final List<SyncCursor> pulls = [];

  /// Область видимости, вычисляемая в момент запроса (как `covers_area`
  /// по текущим назначениям): `null` — все видят всё. Складывается с
  /// `visibleTo` строки по «и».
  bool Function(String userId, ServerEvent event)? canSee;

  /// Запрос, который вернул бы пустую страницу (клиент догнал журнал),
  /// падает, как оборвавшаяся сеть.
  bool failEmptyPage = false;

  /// `event_id`, отданные `events_since` каждому пользователю.
  final Map<String, Set<String>> delivered = {};

  /// Видно ли событие строки журнала пользователю сейчас.
  bool visible(String userId, (SyncCursor, ServerEvent?, Set<String>?) row) {
    final e = row.$2;
    if (e == null) return false;
    if (row.$3 != null && !row.$3!.contains(userId)) return false;
    return canSee?.call(userId, e) ?? true;
  }

  @override
  Future<EventsPage> eventsSince(
    String userId,
    String tournamentId,
    SyncCursor after, {
    int limit = 1000,
  }) async {
    if (offline) throw const TransportUnavailable('offline');
    if (expired.contains(userId)) throw SessionExpired(userId);
    pulls.add(after);
    // Как events_visible: кандидаты до limit, видимые из них и маркер, если
    // последний кандидат невидим.
    final candidates = [
      for (final r in feed)
        if (r.$1 > after) r,
    ].take(limit).toList();
    if (candidates.isEmpty) {
      if (failEmptyPage) throw const TransportUnavailable('lost');
      return EventsPage.empty;
    }
    final events = [
      for (final r in candidates)
        if (visible(userId, r)) r.$2!,
    ];
    (delivered[userId] ??= {}).addAll(events.map((e) => e.eventId));
    return EventsPage(events, candidates.last.$1);
  }

  /// Устройства: id → пользователь.
  final Map<String, String> devices = {};

  /// Аренды в порядке выдачи.
  final List<Lease> leases = [];

  /// Отказ `start_work` (код), `null` — аренда выдаётся.
  String? refuseStartWork;
  Duration leaseLength = const Duration(hours: 8);

  /// Снимок области, который отдаёт `loadScope`.
  Map<String, Object?> scopeSnapshot = const {'stages': []};

  @override
  Future<String> registerDevice(
    String userId,
    String label,
    String platform, {
    required String signingKey,
  }) async {
    if (offline) throw const TransportUnavailable('offline');
    final id = 'dev-${devices.length + 1}';
    devices[id] = userId;
    deviceKeys[id] = signingKey;
    return id;
  }

  /// Открытые ключи подписи устройств (как `device.signing_public_key`).
  final Map<String, String> deviceKeys = {};

  /// Как RPC `device_signing_key` (права главного судьи не моделируются).
  @override
  Future<DeviceSigningKey?> signingKey(
    String tournamentId,
    String deviceId,
  ) async {
    final user = devices[deviceId];
    if (user == null) return null;
    return DeviceSigningKey(
      userId: user,
      publicKey: deviceKeys[deviceId],
      revoked: revokedDevices.containsKey(deviceId),
    );
  }

  @override
  Future<Lease> startWork(
    String userId,
    String tournamentId,
    String deviceId,
    Map<String, Object?> scope,
    String coreVersion,
  ) async {
    if (offline) throw const TransportUnavailable('offline');
    if (expired.contains(userId)) throw SessionExpired(userId);
    final refusal = refuseStartWork;
    if (refusal != null) throw StartWorkRefused(refusal);
    if (devices[deviceId] != userId) {
      throw const StartWorkRefused('not_authorized');
    }
    final lease = Lease(
      id: 'lease-${leases.length + 1}',
      tournamentId: tournamentId,
      deviceId: deviceId,
      personId: 'p-$userId',
      scope: scope,
      expiresAt: clock.now().add(skew).add(leaseLength),
    );
    leases.add(lease);
    return lease;
  }

  @override
  Future<Map<String, Object?>> loadScope(
    String userId,
    String tournamentId,
  ) async {
    if (offline) throw const TransportUnavailable('offline');
    loadScopeCalls++;
    final error = loadScopeError;
    if (error != null) throw error;
    return scopeSnapshot;
  }

  int loadScopeCalls = 0;

  /// Ошибка, которую бросает `loadScope` (не сеть: неожиданный ответ).
  Object? loadScopeError;

  /// Отозванные устройства и кто отозвал.
  final Map<String, String> revokedDevices = {};

  /// Назначения пользователей: userId → `[{role, scope}]`.
  final Map<String, List<Map<String, Object?>>> assignments = {};

  /// Отзыв аренды (как revoke_lease) с сигналом канала.
  void revokeLease(String leaseId, {String by = 'hj'}) {
    final i = leases.indexWhere((l) => l.id == leaseId);
    leases[i] = leases[i].copyWith(revoked: true);
    revokedBy = by;
    signal('lease', {'lease_id': leaseId, 'device_id': leases[i].deviceId});
  }

  /// Отзыв устройства (как revoke_device): аренды отозваны, сессия удалена.
  void revokeDevice(String deviceId, {String by = 'hj'}) {
    revokedDevices[deviceId] = by;
    revokedBy = by;
    for (var i = 0; i < leases.length; i++) {
      if (leases[i].deviceId == deviceId && !leases[i].revoked) {
        leases[i] = leases[i].copyWith(revoked: true);
        signal('lease', {'lease_id': leases[i].id, 'device_id': deviceId});
      }
    }
    final user = devices[deviceId];
    if (user != null) {
      expired.add(user);
      refreshable.remove(user);
    }
  }

  String? revokedBy;

  @override
  Future<AccessSnapshot> readAccess(
    String userId,
    String tournamentId,
    String deviceId,
  ) async {
    if (offline) throw const TransportUnavailable('offline');
    if (expired.contains(userId)) throw SessionExpired(userId);
    return AccessSnapshot(
      deviceRevoked: revokedDevices.containsKey(deviceId),
      assignments: assignments[userId] ?? const [],
      lease: leases
          .where(
            (l) => l.deviceId == deviceId && l.tournamentId == tournamentId,
          )
          .lastOrNull,
      revokedBy: revokedBy,
    );
  }

  /// Проекция `proj_unit_score`, которую отдаёт `unitScores`.
  final List<ServerUnitScore> projections = [];

  @override
  Future<List<ServerUnitScore>> unitScores(
    String userId,
    String tournamentId,
    List<String> unitIds,
  ) async {
    if (offline) throw const TransportUnavailable('offline');
    return [
      for (final p in projections)
        if (unitIds.contains(p.unitId)) p,
    ];
  }

  final _signals = StreamController<StaffSignal>.broadcast(sync: true);

  void signal(String kind, [Map<String, Object?> payload = const {}]) =>
      _signals.add(StaffSignal(kind, {'kind': kind, ...payload}));

  @override
  Stream<StaffSignal> staffSignals(String tournamentId) => _signals.stream;

  @override
  Future<bool> refreshSession(String userId) async {
    if (offline) throw const TransportUnavailable('offline');
    if (!refreshable.contains(userId)) return false;
    expired.remove(userId);
    return true;
  }

  /// Номер текущей сессии Auth пользователя: новый вход с учётными данными
  /// ([freshSignIn]) даёт новую, обновление сохраняет прежнюю.
  final Map<String, int> _session = {};

  String sessionOf(String userId) => 's-$userId-${_session[userId] ?? 1}';

  /// Новый вход с учётными данными: новая сессия, живой токен.
  void freshSignIn(String userId) {
    _session[userId] = (_session[userId] ?? 1) + 1;
    expired.remove(userId);
  }

  @override
  Future<String?> sessionId(String userId) async => sessionOf(userId);
}
