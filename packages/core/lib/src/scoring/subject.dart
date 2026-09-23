/// Субъект значения: подход квалификации, раунд дуэли одной стороны,
/// фаза перестрелки одной стороны. `key` — ключ в книге.
sealed class SubjectKey {
  const SubjectKey();
  String get key;
}

final class EndSubject extends SubjectKey {
  final String entryId;
  final int end;
  const EndSubject(this.entryId, this.end);
  @override
  String get key => 'end:$entryId:$end';
}

final class RoundSubject extends SubjectKey {
  final String matchId;
  final int round;
  final int side;
  final String entryId;
  const RoundSubject(this.matchId, this.round, this.side, this.entryId);

  /// entryId не входит в ключ: слот стороны один, а кто в нём стрелял —
  /// отдельная проверка (bracket_conflict, Task 11).
  @override
  String get key => 'round:$matchId:$round:$side';
}

final class ShootoffSubject extends SubjectKey {
  final String matchId;
  final int side;
  final String entryId;
  final int phase;
  const ShootoffSubject(this.matchId, this.side, this.entryId, this.phase);
  @override
  String get key => 'so:$matchId:$side:$phase';
}

SubjectKey parseSubject(Map<String, Object?> j) => switch (j['subject']) {
  'end' => EndSubject(j['entry_id'] as String, j['end'] as int),
  'round' => RoundSubject(
    j['match_id'] as String,
    j['round'] as int,
    j['side'] as int,
    j['entry_id'] as String,
  ),
  _ => ShootoffSubject(
    j['match_id'] as String,
    j['side'] as int,
    j['entry_id'] as String,
    j['phase'] as int,
  ),
};

String? subjectEntryId(SubjectKey s) => switch (s) {
  EndSubject(:final entryId) => entryId,
  RoundSubject(:final entryId) => entryId,
  ShootoffSubject(:final entryId) => entryId,
};
