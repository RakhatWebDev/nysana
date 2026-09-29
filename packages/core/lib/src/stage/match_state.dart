import '../formats/match_params.dart';
import '../formats/shootoff.dart';
import '../scoring/ledger.dart';
import '../scoring/score_value.dart';
import '../scoring/subject.dart';
import 'flags.dart';

ValueValidator matchValueValidator(
  MatchCumulativeParams p,
  Set<String> knownMatchIds,
) =>
    (s, v) => switch (s) {
      RoundSubject(:final matchId, :final round) =>
        !knownMatchIds.contains(matchId) || round > p.rounds
            ? 'unknown_subject'
            : checkValue(
                v,
                arrows: p.arrowsPerRound,
                allowed: p.arrowValues,
                input: p.input,
              ),
      ShootoffSubject(:final matchId, :final phase) =>
        !knownMatchIds.contains(matchId) || phase > p.shootoff.length
            ? 'unknown_subject'
            : switch (p.shootoff[phase - 1]) {
                ArrowsPhase(:final arrows, :final arrowValues) => checkValue(
                  v,
                  arrows: arrows,
                  allowed: arrowValues,
                ),
                ClosestToCenterPhase() => 'not_a_scoring_phase',
              },
      EndSubject() => 'unknown_subject',
    };

final class MatchInputs {
  final String matchId;
  final String? entry1;
  final String? entry2;

  /// Участник есть в слоте и его статус active.
  final bool available1;
  final bool available2;

  /// Хотя бы одна сторона ждёт матч-источник: её пустота временная,
  /// bye/walkover не применяются.
  final bool sidePending;

  /// Сторона → последний замер в мм (shootoff.measured).
  final Map<int, int> measuredMm;
  final int? judgedWinnerSide;
  final String? legacyWinnerEntry;

  /// Действующее match.completed — последнее по порядку свёртки, не
  /// аннулированное (§2.5); null — действующего нет.
  final String? completedEventId;

  /// effective_at действующего match.completed: от него отсчитывается
  /// окно протеста.
  final int? completedAtMs;

  const MatchInputs({
    required this.matchId,
    required this.entry1,
    required this.entry2,
    required this.available1,
    required this.available2,
    this.sidePending = false,
    this.measuredMm = const {},
    this.judgedWinnerSide,
    this.legacyWinnerEntry,
    this.completedEventId,
    this.completedAtMs,
  });
}

final class MatchResult {
  final String status;
  final int? winnerSide;
  final String method;
  final List<int?> rounds1;
  final List<int?> rounds2;
  final int total1;
  final int total2;
  final List<StageFlag> flags;
  final List<StageFlag> notes;

  /// Действующее match.completed и его effective_at; null — его нет
  /// (в том числе у walkover/void без такого события).
  final String? completedEventId;
  final int? completedAtMs;
  const MatchResult({
    required this.status,
    required this.winnerSide,
    required this.method,
    required this.rounds1,
    required this.rounds2,
    required this.total1,
    required this.total2,
    required this.flags,
    required this.notes,
    this.completedEventId,
    this.completedAtMs,
  });

  Map<String, Object?> toJson() => {
    'status': status,
    'winner_side': winnerSide,
    'method': method,
    'rounds1': rounds1,
    'rounds2': rounds2,
    'total1': total1,
    'total2': total2,
    'flags': [for (final f in flags) f.toJson()],
    'notes': [for (final n in notes) n.toJson()],
    'completed_event_id': completedEventId,
    'completed_at_ms': completedAtMs,
  };
}

const _needsCompletion = {'score', 'shootoff', 'measured', 'judged'};

MatchResult decideMatch(
  MatchInputs m,
  MatchCumulativeParams p,
  SubjectLedger ledger,
) {
  final id = m.matchId;
  final flags = <StageFlag>[];
  final notes = <StageFlag>[];

  ScoreValue? live(String key) => ledger[key]?.value;
  ScoreValue? done(String key, int arrows) {
    final s = ledger[key];
    final v = s?.value;
    if (s == null || !s.submitted || v == null || !isComplete(v, arrows)) {
      return null;
    }
    return v;
  }

  final rounds1 = [
    for (var r = 1; r <= p.rounds; r++) live('round:$id:$r:1')?.total,
  ];
  final rounds2 = [
    for (var r = 1; r <= p.rounds; r++) live('round:$id:$r:2')?.total,
  ];
  int sum(List<int?> xs) => xs.fold(0, (a, x) => a + (x ?? 0));
  final total1 = sum(rounds1);
  final total2 = sum(rounds2);
  final touched = ledger.subjects.any(
    (s) => switch (s.subject) {
      RoundSubject(:final matchId) ||
      ShootoffSubject(:final matchId) => matchId == id,
      EndSubject() => false,
    },
  );

  var status = touched ? 'in_progress' : 'pending';
  int? winner;
  var method = 'none';

  void decided(int side, String how) {
    status = 'decided';
    winner = side;
    method = how;
  }

  if (m.legacyWinnerEntry != null) {
    notes.add(StageFlag(FlagCode.legacyNoScore, id));
    final w = m.legacyWinnerEntry;
    if (w == m.entry1) {
      decided(1, 'legacy');
    } else if (w == m.entry2) {
      decided(2, 'legacy');
    } else {
      flags.add(StageFlag(FlagCode.invalidValue, id));
    }
  } else {
    // 1) по очкам
    final allSubmitted = [
      for (var r = 1; r <= p.rounds; r++)
        for (var side = 1; side <= 2; side++)
          done('round:$id:$r:$side', p.arrowsPerRound),
    ].every((v) => v != null);
    if (allSubmitted && m.entry1 != null && m.entry2 != null) {
      if (total1 != total2) {
        decided(total1 > total2 ? 1 : 2, 'score');
      } else {
        var exhausted = true;
        phases:
        for (var i = 0; i < p.shootoff.length && status != 'decided'; i++) {
          final phase = p.shootoff[i];
          switch (phase) {
            case ArrowsPhase(:final arrows):
              final s1 = done('so:$id:1:${i + 1}', arrows);
              final s2 = done('so:$id:2:${i + 1}', arrows);
              if (s1 == null || s2 == null) {
                exhausted = false;
                break phases; // ждём ввода этой фазы
              } else if (s1.total != s2.total) {
                decided(s1.total > s2.total ? 1 : 2, 'shootoff');
              }
            case ClosestToCenterPhase(:final measure):
              exhausted = false;
              if (m.judgedWinnerSide != null) {
                decided(m.judgedWinnerSide!, 'judged');
              } else if (measure == 'mm') {
                final d1 = m.measuredMm[1];
                final d2 = m.measuredMm[2];
                if (d1 != null && d2 != null) {
                  if (d1 != d2) {
                    decided(d1 < d2 ? 1 : 2, 'measured');
                  } else {
                    // Равные замеры: дальше решает только судья
                    // (shootoff.judged); сигнал персоналу, блок валидации.
                    flags.add(StageFlag(FlagCode.shootoffExhausted, id));
                  }
                }
              }
          }
        }
        if (status != 'decided' && exhausted) {
          if (m.judgedWinnerSide != null) {
            decided(m.judgedWinnerSide!, 'judged');
          } else {
            flags.add(StageFlag(FlagCode.shootoffExhausted, id));
          }
        }
      }
    }
    // 2) по доступности сторон — только если очки не решили и обе стороны
    //    уже определены (не ждут матч-источник)
    if (status != 'decided' && !m.sidePending) {
      if (m.available1 && !m.available2) {
        decided(1, m.entry2 == null ? 'bye' : 'walkover');
      } else if (!m.available1 && m.available2) {
        decided(2, m.entry1 == null ? 'bye' : 'walkover');
      } else if (!m.available1 && !m.available2) {
        status = 'void';
        method = 'double_walkover';
      }
    }
  }

  final completed = m.completedEventId != null;
  if (status == 'decided' && _needsCompletion.contains(method) && !completed) {
    flags.add(StageFlag(FlagCode.matchCompletionMissing, id));
  }
  if (completed && status != 'decided' && status != 'void') {
    flags.add(StageFlag(FlagCode.matchCompletionInvalid, id));
  }
  // Флаг shootoff_exhausted снимается, когда матч решён судьёй — уже учтено.

  return MatchResult(
    status: status,
    winnerSide: winner,
    method: method,
    rounds1: rounds1,
    rounds2: rounds2,
    total1: total1,
    total2: total2,
    flags: sortedFlags(flags),
    notes: sortedFlags(notes),
    completedEventId: m.completedEventId,
    completedAtMs: m.completedEventId == null ? null : m.completedAtMs,
  );
}
