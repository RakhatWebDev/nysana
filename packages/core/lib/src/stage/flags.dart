import '../util/stable_sort.dart';

abstract final class FlagCode {
  static const scoreConflict = 'score_conflict';
  static const invalidValue = 'invalid_value';
  static const tieUnresolved = 'tie_unresolved';
  static const tieResolutionStale = 'tie_resolution_stale';
  static const bracketConflict = 'bracket_conflict';
  static const matchCompletionMissing = 'match_completion_missing';
  static const matchCompletionInvalid = 'match_completion_invalid';
  static const shootoffExhausted = 'shootoff_exhausted';

  /// Подход квалификации отправлен (score.submitted), но значение неполное.
  static const incompleteValue = 'incomplete_value';

  /// Порядок в tie.resolved(method: shootoff) противоречит записанному
  /// в нём же счёту перестрелки (у стоящего ниже счёт больше).
  static const tieOrderContradictsScore = 'tie_order_contradicts_score';

  /// Неблокирующая пометка (идёт в notes, не во flags).
  static const legacyNoScore = 'legacy_no_score';
}

/// Флаг этапа (§2.8). Блокирующие флаги запрещают stage.validated.
final class StageFlag {
  final String code;

  /// Ключ субъекта, группы, матча или id события.
  final String ref;
  const StageFlag(this.code, this.ref);

  Map<String, Object?> toJson() => {'code': code, 'ref': ref};

  @override
  String toString() => '$code($ref)';
}

List<StageFlag> sortedFlags(Iterable<StageFlag> flags) {
  final seen = <String>{};
  final unique = [
    for (final f in flags)
      if (seen.add('${f.code}\u0000${f.ref}')) f,
  ];
  return stableSorted(unique, (a, b) {
    final c = a.code.compareTo(b.code);
    return c != 0 ? c : a.ref.compareTo(b.ref);
  });
}
