import 'package:nysana_core/nysana_core.dart' as core;

/// Строка журнала событий (§3.6), как её видит воркер: подмножество колонок
/// `event_log` плюс `admitted` (`nysana_private.admitted`, §13 дополнения
/// подпроекта 2 — принято при получении или принято из карантина).
final class StoredEvent {
  const StoredEvent({
    required this.seq,
    required this.txId,
    required this.eventId,
    required this.tournamentId,
    this.stageId,
    this.unitId,
    required this.type,
    required this.level,
    required this.payload,
    this.supersedesEventId,
    this.authorityRef,
    required this.authorPersonId,
    this.onBehalfOfPersonId,
    required this.source,
    this.unitEventNo,
    this.stageEventNo,
    this.stageEventNoSeen,
    required this.effectiveAt,
    required this.ingestStatus,
    required this.admitted,
  });

  /// `event_log.seq`.
  final int seq;

  /// `event_log.tx_id` (Postgres `xid8`) как десятичная строка: значение
  /// шире знакового 64-битного `int`, а здесь важны только сравнение и то,
  /// чтобы отдать его назад в SQL — не арифметика.
  final String txId;
  final String eventId;
  final String tournamentId;
  final String? stageId;
  final String? unitId;
  final String type;

  /// unit | match | stage | tournament.
  final String level;
  final Map<String, Object?> payload;
  final String? supersedesEventId;
  final String? authorityRef;
  final String authorPersonId;
  final String? onBehalfOfPersonId;

  /// device | paper | manual_import | legacy_import.
  final String source;
  final int? unitEventNo;
  final int? stageEventNo;
  final int? stageEventNoSeen;

  /// `event_log.effective_at`, UTC.
  final DateTime effectiveAt;

  /// accepted | quarantined | rejected.
  final String ingestStatus;

  /// `nysana_private.admitted(l)` — действующее событие: принято при
  /// получении, либо принято из карантина.
  final bool admitted;

  /// Позиция в журнале (§5.2), для горизонта и курсора.
  Cursor get cursor => Cursor(txId, seq);

  /// Событие ядра (§2.8). `effectiveAtMs` — миллисекунды от эпохи, из
  /// [effectiveAt] в UTC (единственное время в ядре).
  core.Event toCoreEvent() => core.Event(
    eventId: eventId,
    type: type,
    stageId: stageId ?? '',
    unitId: unitId,
    authorPersonId: authorPersonId,
    onBehalfOfPersonId: onBehalfOfPersonId,
    source: source,
    supersedesEventId: supersedesEventId,
    authorityRef: authorityRef,
    unitEventNo: unitEventNo,
    stageEventNo: stageEventNo,
    stageEventNoSeen: stageEventNoSeen,
    seq: seq,
    effectiveAtMs: effectiveAt.toUtc().millisecondsSinceEpoch,
    payload: payload,
  );
}

/// Позиция в журнале событий: `(tx_id, seq)` (§5.2). Порядок — сначала по
/// транзакции, затем по `seq` внутри неё (порядок сервера, §3.6).
final class Cursor implements Comparable<Cursor> {
  const Cursor(this.txId, this.seq);

  /// `xid8` как десятичная строка (см. [StoredEvent.txId]).
  final String txId;
  final int seq;

  @override
  int compareTo(Cursor other) {
    final byTx = _compareXid8(txId, other.txId);
    if (byTx != 0) return byTx;
    return seq.compareTo(other.seq);
  }

  bool operator <(Cursor other) => compareTo(other) < 0;
  bool operator <=(Cursor other) => compareTo(other) <= 0;
  bool operator >(Cursor other) => compareTo(other) > 0;
  bool operator >=(Cursor other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is Cursor && other.txId == txId && other.seq == seq;

  @override
  int get hashCode => Object.hash(txId, seq);

  @override
  String toString() => 'Cursor($txId, $seq)';

  /// `xid8` из Postgres приходит без ведущих нулей и неотрицателен: короче
  /// строка — меньше число, при равной длине — обычное сравнение строк.
  static int _compareXid8(String a, String b) {
    if (a.length != b.length) return a.length.compareTo(b.length);
    return a.compareTo(b);
  }
}
