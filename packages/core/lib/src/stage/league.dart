import '../events/event.dart';
import '../formats/league_params.dart';
import '../league/schedule.dart';
import '../league/standing.dart';
import '../scoring/event_order.dart';
import '../scoring/ledger.dart';
import '../scoring/score_value.dart';
import '../scoring/subject.dart';
import 'annulment.dart';
import 'entry_status.dart';
import 'flags.dart';

/// Круговой этап лиги (league.round_robin@1, T23). Состав и порядок — из
/// действующего `stage.started` (порядок задаёт расписание Бергера), матчи
/// этапа — строки `match` (круг = тур, позиция = индекс пары + 1).
final class LeagueSnapshot {
  final String stageId;
  final RoundRobinParams params;

  /// Участники в порядке `stage.started`.
  final List<String> entries;

  /// match_id → (тур, позиция).
  final Map<String, (int, int)> matches;

  const LeagueSnapshot({
    required this.stageId,
    required this.params,
    required this.entries,
    required this.matches,
  });
}

/// Матч лиги: место в расписании и счёт.
final class LeagueMatchState {
  final String matchId;
  final LeagueFixture fixture;

  /// pending | in_progress | decided | void.
  final String status;

  /// 1, 2 или null (ничья или не решён).
  final int? winnerSide;

  /// Счёт подходов по сторонам (null — подход не введён).
  final List<int?> ends1;
  final List<int?> ends2;
  final int sets1;
  final int sets2;
  final int hits1;
  final int hits2;

  /// Действующее match.completed: матч идёт в таблицу только после него.
  final String? completedEventId;
  final int? completedAtMs;

  const LeagueMatchState({
    required this.matchId,
    required this.fixture,
    required this.status,
    required this.winnerSide,
    required this.ends1,
    required this.ends2,
    required this.sets1,
    required this.sets2,
    required this.hits1,
    required this.hits2,
    required this.completedEventId,
    required this.completedAtMs,
  });

  /// Сыгран и подтверждён: считается в таблице.
  bool get counts => status == 'decided' && completedEventId != null;

  Map<String, Object?> toJson() => {
    'tour': fixture.tour,
    'target': fixture.target,
    'status': status,
    'winner_side': winnerSide,
    'ends1': ends1,
    'ends2': ends2,
    'sets1': sets1,
    'sets2': sets2,
    'total1': hits1,
    'total2': hits2,
    'completed_event_id': completedEventId,
    'completed_at_ms': completedAtMs,
  };
}

final class LeagueState {
  final List<LeagueMatchState> matches;

  /// Таблица: только активные участники; выбывшие — без места.
  final List<LeagueRow> standing;
  final List<StageFlag> flags;
  final Map<String, EntryStatus> statuses;
  final SubjectLedger ledger;

  const LeagueState({
    required this.matches,
    required this.standing,
    required this.flags,
    required this.statuses,
    required this.ledger,
  });

  /// Все матчи между активными участниками сыграны и подтверждены.
  bool get finished => matches.every((m) => m.status == 'void' || m.counts);
}

/// Проверка значения подхода матча лиги.
ValueValidator leagueValueValidator(
  MatchSetsParams p,
  Set<String> knownMatchIds,
) =>
    (s, v) => switch (s) {
      RoundSubject(:final matchId, :final round) =>
        !knownMatchIds.contains(matchId) || round > p.ends
            ? 'unknown_subject'
            : checkValue(
                v,
                arrows: p.arrowsPerEnd,
                allowed: p.arrowValues,
                input: p.input,
              ),
      _ => 'unknown_subject',
    };

/// Свёртка кругового этапа: расписание из состава, счёт матчей из книги,
/// таблица — [leagueStanding] (очки → ЖПС → ТОС → личная встреча).
///
/// Матч решён, когда обе стороны сдали все подходы. В таблицу он идёт после
/// match.completed (судья подтвердил итог), как «матч завершён» в старом
/// приложении. Матч, где хотя бы одна сторона выбыла (dns, withdrawn, dsq)
/// и который ещё не подтверждён, — void и в таблицу не идёт; уже
/// подтверждённые матчи с выбывшим остаются в очках соперника.
LeagueState foldLeague(LeagueSnapshot snap, Iterable<Event> events) {
  final fixtures = roundRobinSchedule(snap.entries);
  final byPlace = {for (final e in snap.matches.entries) e.value: e.key};
  final fixtureOf = <String, LeagueFixture>{};
  for (final f in fixtures) {
    final id = byPlace[(f.tour, f.pairIndex + 1)];
    if (id == null) {
      throw ArgumentError(
        'snapshot has no match for tour ${f.tour} pair ${f.pairIndex + 1}',
      );
    }
    fixtureOf[id] = f;
  }
  if (fixtureOf.length != snap.matches.length) {
    throw ArgumentError(
      'snapshot has ${snap.matches.length} matches, schedule has '
      '${fixtureOf.length}',
    );
  }
  bool knownMatch(String m) => fixtureOf.containsKey(m);

  final status = {for (final e in snap.entries) e: EntryStatus.active};
  final p = snap.params.match;
  final ledger = SubjectLedger(leagueValueValidator(p, fixtureOf.keys.toSet()));
  final flags = <StageFlag>[];
  final eventFlags = EventKeyedFlags();
  final completed = <String, Map<String, int>>{};
  final matchEventOf = <String, String>{};

  final ordered = orderEvents(events.where((e) => e.stageId == snap.stageId));
  final annulments = StageAnnulments.of(ordered);
  for (final e in ordered) {
    if (annulments.skips(e)) continue;
    final payload = e.payload;
    switch (e.type) {
      case 'score.entered' || 'score.submitted' || 'score.corrected':
        ledger.apply(e);
      case 'score.voided':
        final target = e.supersedesEventId;
        final m = matchEventOf[target];
        if (eventFlags.absorbVoid(e)) {
          // Снят флаг события с неизвестной ссылкой.
        } else if (m == null) {
          ledger.apply(e);
        } else {
          completed[m]?.remove(target);
          matchEventOf[e.eventId] = m;
        }
      case 'match.completed':
        final m = payload['match_id']! as String;
        if (!knownMatch(m)) {
          eventFlags.flag(FlagCode.invalidValue, e);
        } else {
          (completed[m] ??= {})[e.eventId] = e.effectiveAtMs;
          matchEventOf[e.eventId] = m;
        }
      case 'entry.status_changed':
        final id = payload['entry_id']! as String;
        if (status.containsKey(id)) {
          status[id] = EntryStatus.parse(payload['status']! as String);
        } else {
          eventFlags.flag(FlagCode.invalidValue, e);
        }
      case 'shootoff.measured' ||
          'shootoff.judged' ||
          'match.legacy_result' ||
          'bracket.override' ||
          'seed.swapped':
        // В лиге нет перестрелок и сетки.
        eventFlags.flag(FlagCode.invalidValue, e);
    }
  }

  for (final s in ledger.subjects) {
    if (s.conflict) flags.add(StageFlag(FlagCode.scoreConflict, s.subject.key));
    if (s.invalid) flags.add(StageFlag(FlagCode.invalidValue, s.subject.key));
    // Счёт стороны введён на другого участника, чем в расписании.
    if (s.subject case RoundSubject(:final matchId, :final side)) {
      final f = fixtureOf[matchId];
      if (f != null) {
        final lawful = side == 1 ? f.entry1 : f.entry2;
        if (s.entryIds.any((id) => id != lawful)) {
          flags.add(StageFlag(FlagCode.bracketConflict, '$matchId:$side'));
        }
      }
    }
  }
  for (final id in ledger.orphanEventIds) {
    flags.add(StageFlag(FlagCode.invalidValue, id));
  }
  flags.addAll(eventFlags.flags);

  final matches = <LeagueMatchState>[];
  for (final f in fixtures) {
    final id = byPlace[(f.tour, f.pairIndex + 1)]!;
    ScoreValue? live(String key) => ledger[key]?.value;
    bool done(String key) {
      final s = ledger[key];
      final v = s?.value;
      return s != null &&
          s.submitted &&
          v != null &&
          isComplete(v, p.arrowsPerEnd);
    }

    final ends1 = [
      for (var r = 1; r <= p.ends; r++) live('round:$id:$r:1')?.total,
    ];
    final ends2 = [
      for (var r = 1; r <= p.ends; r++) live('round:$id:$r:2')?.total,
    ];
    final pairs = [
      for (var r = 0; r < p.ends; r++) (ends1[r] ?? 0, ends2[r] ?? 0),
    ];
    final (sets1, sets2) = setsWon(pairs);
    int sum(List<int?> xs) => xs.fold(0, (a, x) => a + (x ?? 0));
    final touched = ends1.any((x) => x != null) || ends2.any((x) => x != null);
    final allDone = [
      for (var r = 1; r <= p.ends; r++)
        for (var side = 1; side <= 2; side++) done('round:$id:$r:$side'),
    ].every((x) => x);
    final inForceMap = completed[id];
    final inForce = inForceMap == null || inForceMap.isEmpty
        ? null
        : inForceMap.entries.last;
    final active =
        status[f.entry1] == EntryStatus.active &&
        status[f.entry2] == EntryStatus.active;

    var st = touched ? 'in_progress' : 'pending';
    int? winner;
    if (allDone) {
      st = 'decided';
      final outcome = setsOutcome(pairs);
      winner = outcome > 0
          ? 1
          : outcome < 0
          ? 2
          : null;
    }
    if (!active && !(st == 'decided' && inForce != null)) {
      st = 'void';
      winner = null;
    }
    if (st == 'decided' && inForce == null) {
      flags.add(StageFlag(FlagCode.matchCompletionMissing, id));
    }
    if (inForce != null && st != 'decided') {
      flags.add(StageFlag(FlagCode.matchCompletionInvalid, id));
    }
    matches.add(
      LeagueMatchState(
        matchId: id,
        fixture: f,
        status: st,
        winnerSide: winner,
        ends1: ends1,
        ends2: ends2,
        sets1: sets1,
        sets2: sets2,
        hits1: sum(ends1),
        hits2: sum(ends2),
        completedEventId: st == 'decided' ? inForce?.key : null,
        completedAtMs: st == 'decided' ? inForce?.value : null,
      ),
    );
  }

  final activeEntries = [
    for (final e in snap.entries)
      if (status[e] == EntryStatus.active) e,
  ];
  final standing = leagueStanding(
    entries: activeEntries,
    matches: [
      // Подтверждённые матчи с выбывшим остаются: они сыграны.
      for (final m in matches)
        if (m.counts)
          LeagueMatchInput(
            matchId: m.matchId,
            entry1: m.fixture.entry1,
            entry2: m.fixture.entry2,
            ends: [
              for (var r = 0; r < p.ends; r++)
                (m.ends1[r] ?? 0, m.ends2[r] ?? 0),
            ],
            completed: m.counts,
          ),
    ],
    points: snap.params.points,
  );

  return LeagueState(
    matches: matches,
    standing: standing,
    flags: sortedFlags(flags),
    statuses: status,
    ledger: ledger,
  );
}
