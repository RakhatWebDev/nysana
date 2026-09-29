import 'dart:convert';

import 'package:nysana_core/nysana_core.dart' as core;

/// Модель движка синхронизации (§2–§5 дополнения
/// `2026-09-27-nysana-sync-design.md`). Все классы неизменяемые, с JSON-формой
/// для хранилища и равенством по значению — хранилище и тесты сравнивают их
/// целиком.

/// Состояние записи очереди (§3 п. 2): `pending → sent → acked`. `sent` без
/// ответа после падения снова считается `pending` ([SyncStore.resetSent]).
enum SendState { pending, sent, acked }

/// Итог приёма, записанный в очередь один раз (§3 п. 3). `duplicate` сервера
/// сюда не попадает: запись получает исходный статус, который сервер вернул
/// вместе с ним, и признак [ServerStatus.duplicate].
enum IngestStatus {
  accepted,
  quarantined,
  rejected,
  duplicateMismatch;

  String get wire => this == duplicateMismatch ? 'duplicate_mismatch' : name;

  static IngestStatus fromWire(String s) => switch (s) {
    'accepted' => accepted,
    'quarantined' => quarantined,
    'rejected' => rejected,
    'duplicate_mismatch' => duplicateMismatch,
    _ => throw FormatException('unknown ingest status: $s'),
  };
}

/// Серверный статус события очереди: итог, причина и был ли это повтор уже
/// принятого события (ответ `duplicate` с исходным статусом, §7 п. 2).
final class ServerStatus {
  const ServerStatus(
    this.status, {
    this.reason,
    this.duplicate = false,
    this.quarantineOutcome,
  });

  final IngestStatus status;
  final String? reason;
  final bool duplicate;

  /// Решение главного судьи по карантину, если оно уже есть на момент ответа.
  final String? quarantineOutcome;

  Map<String, Object?> toJson() => {
    'status': status.wire,
    'reason': ?reason,
    if (duplicate) 'duplicate': true,
    'quarantine_outcome': ?quarantineOutcome,
  };

  static ServerStatus fromJson(Map<String, Object?> j) => ServerStatus(
    IngestStatus.fromWire(j['status']! as String),
    reason: j['reason'] as String?,
    duplicate: j['duplicate'] == true,
    quarantineOutcome: j['quarantine_outcome'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is ServerStatus &&
      other.status == status &&
      other.reason == reason &&
      other.duplicate == duplicate &&
      other.quarantineOutcome == quarantineOutcome;

  @override
  int get hashCode => Object.hash(status, reason, duplicate, quarantineOutcome);

  @override
  String toString() => 'ServerStatus(${toJson()})';
}

/// Запись очереди отправки. [envelope] — конверт ровно в том виде, в каком он
/// уходит в `submit_events` (и в файл ручной выгрузки, §8); остальные поля —
/// его ключи, вынесенные для выборок хранилища.
final class OutboxEntry {
  const OutboxEntry({
    required this.eventId,
    required this.clientSeq,
    required this.tournamentId,
    required this.authorUserId,
    required this.envelope,
    this.leaseId,
    this.authorPersonId,
    this.sendState = SendState.pending,
    this.serverStatus,
  });

  final String eventId;
  final int clientSeq;
  final String tournamentId;
  final String authorUserId;
  final String? leaseId;

  /// Персона автора (из аренды) — только для локальной свёртки: ядро
  /// различает авторов по персоне. На сервер не уходит.
  final String? authorPersonId;
  final Map<String, Object?> envelope;
  final SendState sendState;
  final ServerStatus? serverStatus;

  /// Запись для конверта с выданным `client_seq` (`SyncWriter.appendOutbox`):
  /// из конверта берутся `event_id`, `tournament_id`, `author_user_id`,
  /// `lease_id`; номер записывается в конверт.
  factory OutboxEntry.forEnvelope(
    Map<String, Object?> envelope,
    int clientSeq, {
    String? authorPersonId,
  }) {
    String need(String key) => switch (envelope[key]) {
      final String v => v,
      _ => throw ArgumentError.value(envelope, 'envelope', 'no $key'),
    };
    return OutboxEntry(
      eventId: need('event_id'),
      clientSeq: clientSeq,
      tournamentId: need('tournament_id'),
      authorUserId: need('author_user_id'),
      leaseId: envelope['lease_id'] as String?,
      authorPersonId: authorPersonId,
      envelope:
          frozenJson({...envelope, 'client_seq': clientSeq})!
              as Map<String, Object?>,
    );
  }

  String? get stageId => envelope['stage_id'] as String?;

  OutboxEntry copyWith({SendState? sendState, ServerStatus? serverStatus}) =>
      OutboxEntry(
        eventId: eventId,
        clientSeq: clientSeq,
        tournamentId: tournamentId,
        authorUserId: authorUserId,
        leaseId: leaseId,
        authorPersonId: authorPersonId,
        envelope: envelope,
        sendState: sendState ?? this.sendState,
        serverStatus: serverStatus ?? this.serverStatus,
      );

  Map<String, Object?> toJson() => {
    'event_id': eventId,
    'client_seq': clientSeq,
    'tournament_id': tournamentId,
    'author_user_id': authorUserId,
    'lease_id': leaseId,
    'author_person_id': authorPersonId,
    'envelope': envelope,
    'send_state': sendState.name,
    'server_status': serverStatus?.toJson(),
  };

  static OutboxEntry fromJson(Map<String, Object?> j) => OutboxEntry(
    eventId: j['event_id']! as String,
    clientSeq: (j['client_seq']! as num).toInt(),
    tournamentId: j['tournament_id']! as String,
    authorUserId: j['author_user_id']! as String,
    leaseId: j['lease_id'] as String?,
    authorPersonId: j['author_person_id'] as String?,
    envelope: frozenJson(j['envelope'])! as Map<String, Object?>,
    sendState: SendState.values.byName(j['send_state']! as String),
    serverStatus: j['server_status'] == null
        ? null
        : ServerStatus.fromJson(
            (j['server_status']! as Map).cast<String, Object?>(),
          ),
  );

  @override
  bool operator ==(Object other) =>
      other is OutboxEntry &&
      core.canonicalJson(other.toJson()) == core.canonicalJson(toJson());

  @override
  int get hashCode => core.canonicalJson(toJson()).hashCode;

  @override
  String toString() => 'OutboxEntry(${toJson()})';
}

/// Курсор `events_since` (§4): `(eff_tx, eff_seq, own_seq)`. `eff_tx` —
/// `xid8` десятичной строкой; сравнение — как у сервера, по числу.
final class SyncCursor implements Comparable<SyncCursor> {
  const SyncCursor(this.effTx, this.effSeq, this.ownSeq);

  static const SyncCursor start = SyncCursor('0', 0, 0);

  final String effTx;
  final int effSeq;
  final int ownSeq;

  @override
  int compareTo(SyncCursor other) {
    final tx = _compareXid8(effTx, other.effTx);
    if (tx != 0) return tx;
    final s = effSeq.compareTo(other.effSeq);
    return s != 0 ? s : ownSeq.compareTo(other.ownSeq);
  }

  bool operator >(SyncCursor other) => compareTo(other) > 0;

  Map<String, Object?> toJson() => {
    'eff_tx': effTx,
    'eff_seq': effSeq,
    'own_seq': ownSeq,
  };

  static SyncCursor fromJson(Map<String, Object?> j) => SyncCursor(
    j['eff_tx']! as String,
    (j['eff_seq']! as num).toInt(),
    (j['own_seq']! as num).toInt(),
  );

  @override
  bool operator ==(Object other) =>
      other is SyncCursor &&
      other.effTx == effTx &&
      other.effSeq == effSeq &&
      other.ownSeq == ownSeq;

  @override
  int get hashCode => Object.hash(effTx, effSeq, ownSeq);

  @override
  String toString() => 'SyncCursor($effTx, $effSeq, $ownSeq)';
}

int _compareXid8(String a, String b) {
  // Десятичные строки без ведущих нулей: длиннее — больше, иначе
  // лексикографически (xid8 выходит за пределы int в JS).
  if (a.length != b.length) return a.length.compareTo(b.length);
  return a.compareTo(b);
}

/// Событие журнала, полученное из `events_since` (§4) и хранимое в
/// `local_events`. Поля — строка ответа сервера; [cursor] — позиция строки.
final class ServerEvent {
  const ServerEvent({
    required this.eventId,
    required this.cursor,
    required this.type,
    required this.stageId,
    required this.level,
    required this.source,
    required this.payload,
    required this.effectiveAt,
    required this.authorPersonId,
    this.unitId,
    this.side,
    this.onBehalfOfPersonId,
    this.supersedesEventId,
    this.unitEventNo,
    this.stageEventNo,
    this.stageEventNoSeen,
  });

  final String eventId;
  final SyncCursor cursor;
  final String type;
  final String stageId;
  final String? unitId;
  final int? side;
  final String level;
  final String authorPersonId;
  final String? onBehalfOfPersonId;
  final String source;
  final Map<String, Object?> payload;
  final String? supersedesEventId;
  final DateTime effectiveAt;
  final int? unitEventNo;
  final int? stageEventNo;
  final int? stageEventNoSeen;

  /// Событие для свёртки ядром. `seq` — собственный номер строки журнала
  /// (как у воркера): порядок внутри равных позиций тот же, что на сервере.
  core.Event toCoreEvent() => core.Event(
    eventId: eventId,
    type: type,
    stageId: stageId,
    unitId: unitId,
    authorPersonId: authorPersonId,
    onBehalfOfPersonId: onBehalfOfPersonId,
    source: source,
    supersedesEventId: supersedesEventId,
    unitEventNo: unitEventNo,
    stageEventNo: stageEventNo,
    stageEventNoSeen: stageEventNoSeen,
    seq: cursor.ownSeq,
    effectiveAtMs: effectiveAt.toUtc().millisecondsSinceEpoch,
    payload: payload,
  );

  Map<String, Object?> toJson() => {
    'event_id': eventId,
    'cursor': cursor.toJson(),
    'type': type,
    'stage_id': stageId,
    'unit_id': unitId,
    'side': side,
    'level': level,
    'author_person_id': authorPersonId,
    'on_behalf_of_person_id': onBehalfOfPersonId,
    'source': source,
    'payload': payload,
    'supersedes_event_id': supersedesEventId,
    'effective_at': effectiveAt.toUtc().toIso8601String(),
    'unit_event_no': unitEventNo,
    'stage_event_no': stageEventNo,
    'stage_event_no_seen': stageEventNoSeen,
  };

  static ServerEvent fromJson(Map<String, Object?> j) => ServerEvent(
    eventId: j['event_id']! as String,
    cursor: SyncCursor.fromJson((j['cursor']! as Map).cast<String, Object?>()),
    type: j['type']! as String,
    stageId: j['stage_id']! as String,
    unitId: j['unit_id'] as String?,
    side: (j['side'] as num?)?.toInt(),
    level: j['level']! as String,
    authorPersonId: j['author_person_id']! as String,
    onBehalfOfPersonId: j['on_behalf_of_person_id'] as String?,
    source: j['source']! as String,
    payload: frozenJson(j['payload'])! as Map<String, Object?>,
    supersedesEventId: j['supersedes_event_id'] as String?,
    effectiveAt: DateTime.parse(j['effective_at']! as String).toUtc(),
    unitEventNo: (j['unit_event_no'] as num?)?.toInt(),
    stageEventNo: (j['stage_event_no'] as num?)?.toInt(),
    stageEventNoSeen: (j['stage_event_no_seen'] as num?)?.toInt(),
  );

  @override
  bool operator ==(Object other) =>
      other is ServerEvent &&
      core.canonicalJson(other.toJson()) == core.canonicalJson(toJson());

  @override
  int get hashCode => core.canonicalJson(toJson()).hashCode;

  @override
  String toString() => 'ServerEvent($eventId, $type, $cursor)';
}

/// Аренда ввода (§5), как её вернул `start_work` или перечитал клиент.
final class Lease {
  const Lease({
    required this.id,
    required this.tournamentId,
    required this.deviceId,
    required this.personId,
    required this.scope,
    required this.expiresAt,
    this.revoked = false,
  });

  final String id;
  final String tournamentId;
  final String deviceId;
  final String personId;
  final Map<String, Object?> scope;
  final DateTime expiresAt;
  final bool revoked;

  bool isActiveAt(DateTime now) => !revoked && now.isBefore(expiresAt);

  Lease copyWith({DateTime? expiresAt, bool? revoked}) => Lease(
    id: id,
    tournamentId: tournamentId,
    deviceId: deviceId,
    personId: personId,
    scope: scope,
    expiresAt: expiresAt ?? this.expiresAt,
    revoked: revoked ?? this.revoked,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'tournament_id': tournamentId,
    'device_id': deviceId,
    'person_id': personId,
    'scope': scope,
    'expires_at': expiresAt.toUtc().toIso8601String(),
    'revoked': revoked,
  };

  static Lease fromJson(Map<String, Object?> j) => Lease(
    id: j['id']! as String,
    tournamentId: j['tournament_id']! as String,
    deviceId: j['device_id']! as String,
    personId: j['person_id']! as String,
    scope: frozenJson(j['scope'])! as Map<String, Object?>,
    expiresAt: DateTime.parse(j['expires_at']! as String).toUtc(),
    revoked: j['revoked'] == true,
  );

  @override
  bool operator ==(Object other) =>
      other is Lease &&
      core.canonicalJson(other.toJson()) == core.canonicalJson(toJson());

  @override
  int get hashCode => core.canonicalJson(toJson()).hashCode;

  @override
  String toString() => 'Lease(${toJson()})';
}

/// Сохранённая сессия общего планшета (§5): кто и когда. Секреты сессии —
/// в `SessionVault`, не в хранилище.
final class SavedSession {
  const SavedSession({required this.userId, required this.savedAt});

  final String userId;
  final DateTime savedAt;

  Map<String, Object?> toJson() => {
    'user_id': userId,
    'saved_at': savedAt.toUtc().toIso8601String(),
  };

  static SavedSession fromJson(Map<String, Object?> j) => SavedSession(
    userId: j['user_id']! as String,
    savedAt: DateTime.parse(j['saved_at']! as String).toUtc(),
  );

  @override
  bool operator ==(Object other) =>
      other is SavedSession &&
      other.userId == userId &&
      other.savedAt == savedAt;

  @override
  int get hashCode => Object.hash(userId, savedAt);

  @override
  String toString() => 'SavedSession(${toJson()})';
}

/// Устройство (§5, первый вход): `register_device` → `device_id`.
final class DeviceMeta {
  const DeviceMeta({
    required this.deviceId,
    required this.label,
    required this.platform,
    this.revokedAt,
    this.revokedSession,
  });

  final String deviceId;
  final String label;
  final String platform;

  /// Когда клиент узнал об отзыве устройства: отсчёт `device_revoke_grace`.
  final DateTime? revokedAt;

  /// Сессия Auth автора в момент, когда клиент узнал об отзыве (I4): с ней
  /// новое устройство не регистрируется — нужен новый вход.
  final String? revokedSession;

  DeviceMeta withRevokedAt(DateTime at, {String? session}) => DeviceMeta(
    deviceId: deviceId,
    label: label,
    platform: platform,
    revokedAt: at,
    revokedSession: session,
  );

  Map<String, Object?> toJson() => {
    'device_id': deviceId,
    'label': label,
    'platform': platform,
    'revoked_at': revokedAt?.toUtc().toIso8601String(),
    'revoked_session': ?revokedSession,
  };

  static DeviceMeta fromJson(Map<String, Object?> j) => DeviceMeta(
    deviceId: j['device_id']! as String,
    label: j['label']! as String,
    platform: j['platform']! as String,
    revokedAt: j['revoked_at'] == null
        ? null
        : DateTime.parse(j['revoked_at']! as String).toUtc(),
    revokedSession: j['revoked_session'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is DeviceMeta &&
      other.deviceId == deviceId &&
      other.label == label &&
      other.platform == platform &&
      other.revokedAt == revokedAt &&
      other.revokedSession == revokedSession;

  @override
  int get hashCode =>
      Object.hash(deviceId, label, platform, revokedAt, revokedSession);

  @override
  String toString() => 'DeviceMeta(${toJson()})';
}

/// Глубокая неизменяемая копия JSON-значения: хранилища не держат ссылок на
/// изменяемые объекты вызывающего и отвергают не-JSON ([JsonUnsupportedObjectError]).
Object? frozenJson(Object? value) => _freeze(jsonDecode(jsonEncode(value)));

Object? _freeze(Object? v) => switch (v) {
  final Map<String, Object?> m => Map<String, Object?>.unmodifiable({
    for (final e in m.entries) e.key: _freeze(e.value),
  }),
  final List<Object?> l => List<Object?>.unmodifiable(l.map(_freeze)),
  _ => v,
};
