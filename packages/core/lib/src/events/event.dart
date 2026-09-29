import '../util/safe_int.dart';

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

  /// Событие из JSON. Некорректный вход — [FormatException] с именем поля,
  /// а не голый `TypeError`. `payload` копируется целиком
  /// ([normalizeJson]): событие не делит вложенные списки и map с
  /// вызывающим, а `1.0` становится `1` одинаково на VM и JS.
  factory Event.fromJson(Map<String, Object?> j) {
    T field<T>(String key) {
      final v = normalizeJson(j[key]);
      if (v is T) return v;
      throw FormatException('Event.$key: expected $T, got ${v.runtimeType}', j);
    }

    final payload = field<Map<String, Object?>>('payload');
    return Event(
      eventId: field<String>('event_id'),
      type: field<String>('type'),
      stageId: field<String>('stage_id'),
      unitId: field<String?>('unit_id'),
      authorPersonId: field<String>('author_person_id'),
      onBehalfOfPersonId: field<String?>('on_behalf_of_person_id'),
      source: field<String>('source'),
      supersedesEventId: field<String?>('supersedes_event_id'),
      authorityRef: field<String?>('authority_ref'),
      unitEventNo: field<int?>('unit_event_no'),
      stageEventNo: field<int?>('stage_event_no'),
      stageEventNoSeen: field<int?>('stage_event_no_seen'),
      seq: field<int?>('seq'),
      effectiveAtMs: field<int>('effective_at_ms'),
      payload: payload,
    );
  }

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
