/// Событие журнала, как его видит ядро. Поля — подмножество колонок
/// `event_log` (§3.6), ключи JSON совпадают с именами колонок.
final class Event {
  final String eventId;
  final String type;
  final String stageId;
  final String? unitId;
  final String authorPersonId;
  final String? onBehalfOfPersonId;

  /// device | paper | manual_import | legacy_import
  final String source;
  final String? supersedesEventId;
  final String? authorityRef;
  final int? unitEventNo;
  final int? stageEventNo;
  final int? stageEventNoSeen;

  /// Порядок сервера (колонка `event_log.seq`): последний ключ сортировки
  /// перед event_id для событий без unit_event_no.
  final int? seq;

  /// Эффективное время (§2.8), миллисекунды UTC. Единственное время в ядре.
  final int effectiveAtMs;
  final Map<String, Object?> payload;

  const Event({
    required this.eventId,
    required this.type,
    required this.stageId,
    this.unitId,
    required this.authorPersonId,
    this.onBehalfOfPersonId,
    required this.source,
    this.supersedesEventId,
    this.authorityRef,
    this.unitEventNo,
    this.stageEventNo,
    this.stageEventNoSeen,
    this.seq,
    required this.effectiveAtMs,
    required this.payload,
  });

  /// Чей это ввод по смыслу: при вводе с бумажной карточки — названный
  /// судья, а не главный судья, набравший значения (§2.7).
  String get effectiveAuthor => onBehalfOfPersonId ?? authorPersonId;

  /// Событие уровня этапа (lifecycle), упорядочивается по stage_event_no.
  bool get isStageEvent => stageEventNo != null;

  factory Event.fromJson(Map<String, Object?> j) => Event(
    eventId: j['event_id'] as String,
    type: j['type'] as String,
    stageId: j['stage_id'] as String,
    unitId: j['unit_id'] as String?,
    authorPersonId: j['author_person_id'] as String,
    onBehalfOfPersonId: j['on_behalf_of_person_id'] as String?,
    source: j['source'] as String,
    supersedesEventId: j['supersedes_event_id'] as String?,
    authorityRef: j['authority_ref'] as String?,
    unitEventNo: j['unit_event_no'] as int?,
    stageEventNo: j['stage_event_no'] as int?,
    stageEventNoSeen: j['stage_event_no_seen'] as int?,
    seq: j['seq'] as int?,
    effectiveAtMs: j['effective_at_ms'] as int,
    payload: Map<String, Object?>.from(j['payload'] as Map),
  );

  Map<String, Object?> toJson() => {
    'event_id': eventId,
    'type': type,
    'stage_id': stageId,
    'unit_id': unitId,
    'author_person_id': authorPersonId,
    'on_behalf_of_person_id': onBehalfOfPersonId,
    'source': source,
    'supersedes_event_id': supersedesEventId,
    'authority_ref': authorityRef,
    'unit_event_no': unitEventNo,
    'stage_event_no': stageEventNo,
    'stage_event_no_seen': stageEventNoSeen,
    'seq': seq,
    'effective_at_ms': effectiveAtMs,
    'payload': payload,
  };
}
