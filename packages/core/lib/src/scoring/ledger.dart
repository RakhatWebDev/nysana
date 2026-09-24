import '../events/event.dart';
import 'score_value.dart';
import 'subject.dart';

typedef ValueValidator = String? Function(SubjectKey subject, ScoreValue value);

final class Candidate {
  final String eventId;
  final String author;
  final ScoreValue value;
  final String? entryId;
  final String? invalidReason;
  const Candidate({
    required this.eventId,
    required this.author,
    required this.value,
    required this.entryId,
    required this.invalidReason,
  });
}

final class SubjectEntry {
  SubjectEntry(this.subject);

  final SubjectKey subject;
  final List<Candidate> candidates = [];

  /// eventId события score.submitted → автор.
  final Map<String, String> _submits = {};

  bool get submitted => _submits.isNotEmpty;
  bool get invalid => candidates.any((c) => c.invalidReason != null);

  List<Candidate> get _valid => [
    for (final c in candidates)
      if (c.invalidReason == null) c,
  ];

  bool get conflict {
    final v = _valid;
    for (var i = 1; i < v.length; i++) {
      if (!sameValue(v[0].value, v[i].value)) return true;
    }
    return false;
  }

  /// Действующее значение: null, если значений нет, есть конфликт или
  /// все значения негодные.
  ScoreValue? get value {
    final v = _valid;
    if (v.isEmpty || conflict) return null;
    return v.first.value;
  }

  Set<String> get entryIds => {
    for (final c in candidates)
      if (c.entryId != null) c.entryId!,
  };
}

/// Книга значений по субъектам (§2.6). Чистая, пополняется событиями
/// строго в порядке orderEvents.
final class SubjectLedger {
  SubjectLedger(this._validator);

  final ValueValidator _validator;
  final Map<String, SubjectEntry> _subjects = {};

  /// eventId → ключ субъекта (для supersedes).
  final Map<String, String> _eventSubject = {};

  /// score.corrected / score.voided с неизвестной целью, в порядке свёртки.
  final List<String> orphanEventIds = [];

  /// void, снявшие сироту, и void от них.
  final Set<String> _orphanVoids = {};

  /// Сироты (и void-цели), уже снятые void: повторный void — no-op.
  final Set<String> _clearedOrphans = {};

  SubjectEntry? operator [](String key) => _subjects[key];
  List<SubjectEntry> get subjects => List.unmodifiable(_subjects.values);

  SubjectEntry _entry(SubjectKey s) =>
      _subjects.putIfAbsent(s.key, () => SubjectEntry(s));

  Candidate _candidate(Event e, SubjectKey s, ScoreValue v, String? entryId) =>
      Candidate(
        eventId: e.eventId,
        author: e.effectiveAuthor,
        value: v,
        entryId: entryId,
        invalidReason: _validator(s, v),
      );

  void apply(Event e) {
    switch (e.type) {
      case 'score.entered':
        final s = parseSubject(e.payload['subject']! as Map<String, Object?>);
        final v = parseValue(e.payload['value']! as Map<String, Object?>);
        final entry = _entry(s);
        entry.candidates.removeWhere((c) => c.author == e.effectiveAuthor);
        entry.candidates.add(_candidate(e, s, v, subjectEntryId(s)));
        _eventSubject[e.eventId] = s.key;
      case 'score.submitted':
        final s = parseSubject(e.payload['subject']! as Map<String, Object?>);
        _entry(s)._submits[e.eventId] = e.effectiveAuthor;
        _eventSubject[e.eventId] = s.key;
      case 'score.corrected':
        final entry = _target(e);
        if (entry == null) return;
        final v = parseValue(e.payload['value']! as Map<String, Object?>);
        final target = entry.candidates.where(
          (c) => c.eventId == e.supersedesEventId,
        );
        final entryId = target.isNotEmpty
            ? target.first.entryId
            : subjectEntryId(entry.subject);
        entry.candidates
          ..clear()
          ..add(_candidate(e, entry.subject, v, entryId));
        _eventSubject[e.eventId] = entry.subject.key;
      case 'score.voided':
        final entry = _target(e);
        if (entry == null) return;
        // Void записывается за субъектом, чтобы на него можно было сослаться.
        // Void of a void — no-op: цель не кандидат и не submit, удалять
        // нечего. score.corrected(supersedes void) заменяет кандидатов
        // субъекта (entryId — из subjectEntryId).
        _eventSubject[e.eventId] = entry.subject.key;
        entry.candidates.removeWhere((c) => c.eventId == e.supersedesEventId);
        entry._submits.remove(e.supersedesEventId);
    }
  }

  SubjectEntry? _target(Event e) {
    final key = _eventSubject[e.supersedesEventId];
    if (key == null) {
      final target = e.supersedesEventId;
      if (e.type == 'score.voided' &&
          target != null &&
          (orphanEventIds.remove(target) ||
              _clearedOrphans.contains(target) ||
              _orphanVoids.contains(target))) {
        // Void сироты снимает её флаг и сам сиротой не становится;
        // повторный void той же сироты и void от такого void — no-op.
        _clearedOrphans.add(target);
        _orphanVoids.add(e.eventId);
      } else {
        orphanEventIds.add(e.eventId);
      }
      return null;
    }
    return _subjects[key];
  }
}
