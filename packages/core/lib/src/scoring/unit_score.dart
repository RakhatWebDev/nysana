import '../stage/flags.dart';
import 'ledger.dart';
import 'score_value.dart';
import 'subject.dart';

/// Ключ единицы результата (`result_unit`, §13 доп. подпроекта 2) без
/// стороны: одна единица обслуживает обе стороны дуэльного раунда или
/// перестрелки. Для квалификации совпадает с [SubjectKey.key].
String unitKeyOf(SubjectKey s) => switch (s) {
  EndSubject(:final entryId, :final end) => 'end:$entryId:$end',
  RoundSubject(:final matchId, :final round) => 'round:$matchId:$round',
  ShootoffSubject(:final matchId, :final phase) => 'so:$matchId:$phase',
};

/// Сторона субъекта в единице (квалификация — всегда 1).
int unitSideOf(SubjectKey s) => switch (s) {
  EndSubject() => 1,
  RoundSubject(:final side) => side,
  ShootoffSubject(:final side) => side,
};

/// Счёт одной стороны единицы — то, что воркер пишет в `proj_unit_score`, а
/// клиент сравнивает с локальной свёрткой (подпроект 4, §9).
final class UnitScore {
  const UnitScore({
    required this.unitKey,
    required this.side,
    required this.arrows,
    required this.total,
    required this.flags,
  });

  final String unitKey;
  final int side;
  final List<int?>? arrows;
  final int? total;

  /// Флаги субъекта (`StageFlag.toJson`).
  final List<Map<String, Object?>> flags;
}

/// Счёт всех субъектов книги [ledger] с их флагами из [flags].
List<UnitScore> unitScores(SubjectLedger ledger, List<StageFlag> flags) => [
  for (final s in ledger.subjects)
    UnitScore(
      unitKey: unitKeyOf(s.subject),
      side: unitSideOf(s.subject),
      arrows: switch (s.value) {
        final ArrowsValue v => v.arrows,
        _ => null,
      },
      total: s.value?.total,
      flags: [
        for (final f in flags)
          if (f.ref == s.subject.key) f.toJson(),
      ],
    ),
];
