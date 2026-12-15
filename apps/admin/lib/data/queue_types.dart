// What waits for the head judge (`console_queue`, migration
// 20261222001000_console_queue.sql): events in quarantine and units where
// judges entered different values.

import 'package:flutter/foundation.dart';

/// A score value as the journal holds it: a total or arrows.
@immutable
class QueueValue {
  const QueueValue(this.json);

  final Map<String, dynamic>? json;

  int? get total => switch (json) {
    {'kind': 'total', 'total': final num t} => t.toInt(),
    {'kind': 'arrows', 'arrows': final List<dynamic> a} => a.fold<int>(
      0,
      (s, v) => s + ((v as num?)?.toInt() ?? 0),
    ),
    _ => null,
  };

  @override
  String toString() => total?.toString() ?? '—';
}

/// Which end, round or shoot-off phase a subject is.
@immutable
class QueueSubject {
  const QueueSubject({required this.kind, required this.number});

  /// `end`, `round` or `shootoff`, from the event's subject or its unit.
  factory QueueSubject.of(
    Map<String, dynamic>? subject,
    String? unitKind,
    int? seq,
  ) {
    final s = subject?['subject'] as String?;
    final n = switch (s) {
      'end' => subject?['end'],
      'round' => subject?['round'],
      'shootoff' => subject?['phase'],
      _ => seq,
    };
    return QueueSubject(
      kind: s ?? unitKind ?? 'end',
      number: (n as num?)?.toInt(),
    );
  }

  final String kind;
  final int? number;
}

@immutable
class QueueQuarantined {
  const QueueQuarantined({
    required this.eventId,
    required this.type,
    required this.stageKind,
    required this.reason,
    required this.author,
    required this.entryName,
    required this.subject,
    required this.value,
  });

  factory QueueQuarantined.fromJson(Map<String, dynamic> j) => QueueQuarantined(
    eventId: j['event_id'] as String,
    type: j['type'] as String,
    stageKind: j['stage_kind'] as String? ?? 'qualification',
    reason: j['reason'] as String?,
    author: j['author'] as String? ?? '',
    entryName: j['entry_name'] as String?,
    subject: QueueSubject.of(
      j['subject'] as Map<String, dynamic>?,
      j['unit_kind'] as String?,
      (j['seq'] as num?)?.toInt(),
    ),
    value: QueueValue(j['value'] as Map<String, dynamic>?),
  );

  final String eventId;
  final String type;
  final String stageKind;
  final String? reason;
  final String author;
  final String? entryName;
  final QueueSubject subject;
  final QueueValue value;
}

@immutable
class QueueCandidate {
  const QueueCandidate({
    required this.eventId,
    required this.author,
    required this.value,
  });

  factory QueueCandidate.fromJson(Map<String, dynamic> j) => QueueCandidate(
    eventId: j['event_id'] as String,
    author: j['author'] as String? ?? '',
    value: QueueValue(j['value'] as Map<String, dynamic>?),
  );

  final String eventId;
  final String author;
  final QueueValue value;
}

@immutable
class QueueConflict {
  const QueueConflict({
    required this.unitId,
    required this.stageId,
    required this.stageKind,
    required this.side,
    required this.entryName,
    required this.subject,
    required this.flags,
    required this.candidates,
  });

  factory QueueConflict.fromJson(Map<String, dynamic> j) {
    final candidates = [
      for (final c in (j['candidates'] as List<dynamic>?) ?? const [])
        QueueCandidate.fromJson(c as Map<String, dynamic>),
    ];
    final first = (j['candidates'] as List<dynamic>?)?.firstOrNull;
    return QueueConflict(
      unitId: j['unit_id'] as String,
      stageId: j['stage_id'] as String,
      stageKind: j['stage_kind'] as String? ?? 'qualification',
      side: (j['side'] as num?)?.toInt() ?? 1,
      entryName: j['entry_name'] as String?,
      subject: QueueSubject.of(
        (first as Map<String, dynamic>?)?['subject'] as Map<String, dynamic>?,
        j['unit_kind'] as String?,
        (j['seq'] as num?)?.toInt(),
      ),
      flags: [
        for (final f in (j['flags'] as List<dynamic>?) ?? const [])
          (f as Map<String, dynamic>)['code'] as String,
      ],
      candidates: candidates,
    );
  }

  final String unitId;
  final String stageId;
  final String stageKind;
  final int side;
  final String? entryName;
  final QueueSubject subject;
  final List<String> flags;
  final List<QueueCandidate> candidates;

  bool get invalid => flags.contains('invalid_value');
}

@immutable
class ConsoleQueue {
  const ConsoleQueue({required this.quarantined, required this.conflicts});

  factory ConsoleQueue.fromJson(Map<String, dynamic> j) => ConsoleQueue(
    quarantined: [
      for (final q in (j['quarantined'] as List<dynamic>?) ?? const [])
        QueueQuarantined.fromJson(q as Map<String, dynamic>),
    ],
    conflicts: [
      for (final c in (j['conflicts'] as List<dynamic>?) ?? const [])
        QueueConflict.fromJson(c as Map<String, dynamic>),
    ],
  );

  static const empty = ConsoleQueue(quarantined: [], conflicts: []);

  final List<QueueQuarantined> quarantined;
  final List<QueueConflict> conflicts;

  bool get isEmpty => quarantined.isEmpty && conflicts.isEmpty;
}
