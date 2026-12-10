import 'package:flutter/foundation.dart';

import '../data/models.dart';
import 'program_view.dart';

/// How one of the athlete's matches went, from their side.
enum MatchOutcome {
  /// Won (by score, shoot-off, a bye or the opponent not showing up).
  won,
  lost,

  /// Being shot now.
  live,

  /// Not started; the opponent may still be unknown.
  upcoming,

  /// Neither side won (both did not show up).
  voided,
}

/// One of the athlete's bracket matches.
@immutable
final class MyMatch {
  const MyMatch({
    required this.match,
    required this.label,
    required this.mySide,
    required this.outcome,
    this.opponent,
  });

  final BracketMatch match;
  final RoundLabel label;

  /// 1 or 2.
  final int mySide;
  final MatchOutcome outcome;

  /// Null — not known yet, or a bye.
  final EntryInfo? opponent;

  bool get isBye => match.method == MatchMethod.bye;

  int? get myTotal => mySide == 1 ? match.total1 : match.total2;
  int? get opponentTotal => mySide == 1 ? match.total2 : match.total1;
  List<int?> get myRounds => mySide == 1 ? match.rounds1 : match.rounds2;
  List<int?> get opponentRounds => mySide == 1 ? match.rounds2 : match.rounds1;
}

/// Numbers from the athlete's own shooting in one programme.
@immutable
final class MyStats {
  const MyStats({
    required this.qualificationTotal,
    required this.matchesWon,
    required this.matchesLost,
    required this.roundsShot,
    required this.roundPoints,
    required this.bestRound,
    required this.roundsWonCount,
  });

  final int? qualificationTotal;
  final int matchesWon;
  final int matchesLost;

  /// Bracket rounds the athlete shot (their side has a total).
  final int roundsShot;

  /// Sum of the athlete's bracket round totals.
  final int roundPoints;
  final int? bestRound;

  /// Rounds where the athlete scored more than the opponent.
  final int roundsWonCount;

  /// Mean round total in the bracket; null before the first round.
  double? get averageRound => roundsShot == 0 ? null : roundPoints / roundsShot;
}

/// Where the athlete stands in a programme right now.
sealed class MyStanding {
  const MyStanding();
}

/// The programme has a final place for them.
final class PlacedStanding extends MyStanding {
  const PlacedStanding(this.place);
  final int place;
}

/// Still in the bracket: [next] is their next (or current) match.
final class InBracketStanding extends MyStanding {
  const InBracketStanding(this.next);
  final MyMatch next;
}

/// Out of the bracket, lost in [match]; no final place published yet.
final class EliminatedStanding extends MyStanding {
  const EliminatedStanding(this.match);
  final MyMatch match;
}

/// Shot (or is shooting) the qualification and has no bracket match.
final class QualificationStanding extends MyStanding {
  const QualificationStanding({this.rank, this.qualified = false});
  final int? rank;
  final bool qualified;
}

/// Entered, nothing shot yet.
final class NotStartedStanding extends MyStanding {
  const NotStartedStanding();
}

/// The athlete in one programme.
@immutable
final class MyProgram {
  const MyProgram({
    required this.program,
    required this.entry,
    required this.qualification,
    required this.fieldSize,
    required this.matches,
    required this.place,
    required this.standing,
    required this.stats,
  });

  final Program program;
  final EntryInfo entry;

  /// Their qualification row; null — not shot yet.
  final StandingRow? qualification;

  /// Participants with a qualification row.
  final int fieldSize;

  /// Bracket matches in the order they are shot.
  final List<MyMatch> matches;
  final int? place;
  final MyStanding standing;
  final MyStats stats;
}

/// The athlete's programmes in [data], for their [ownEntryIds], in the
/// tournament's programme order. Empty when they are not entered.
List<MyProgram> buildMyTournament(
  TournamentData data,
  Set<String> ownEntryIds,
) {
  final out = <MyProgram>[];
  for (final program in data.programs) {
    for (final entryId in ownEntryIds) {
      final entry = data.entries[entryId];
      if (entry == null || entry.competitionId != program.competitionId) {
        continue;
      }
      out.add(_myProgram(data, program, entry));
    }
  }
  return out;
}

MyProgram _myProgram(TournamentData data, Program program, EntryInfo entry) {
  final view = buildProgramView(data, program.competitionId);
  StandingRow? qual;
  for (final line in view.qualification) {
    if (line.standing.entryId == entry.id) qual = line.standing;
  }

  final matches = <MyMatch>[];
  for (final round in view.bracket) {
    for (final m in round.matches) {
      final side = m.sideOf(entry.id);
      if (side == null) continue;
      final opponentId = side == 1 ? m.entry2 : m.entry1;
      matches.add(
        MyMatch(
          match: m,
          label: round.label,
          mySide: side,
          outcome: _outcome(m, entry.id),
          opponent: opponentId == null ? null : data.entries[opponentId],
        ),
      );
    }
  }

  int? place;
  for (final p in view.places) {
    if (p.entry?.id == entry.id) place = p.place;
  }

  return MyProgram(
    program: program,
    entry: entry,
    qualification: qual,
    fieldSize: view.qualification.length,
    matches: matches,
    place: place,
    standing: _standing(place, matches, qual),
    stats: _stats(qual, matches),
  );
}

MatchOutcome _outcome(BracketMatch m, String entryId) => switch (m.status) {
  MatchStatus.decided =>
    m.winnerEntry == entryId ? MatchOutcome.won : MatchOutcome.lost,
  MatchStatus.inProgress => MatchOutcome.live,
  MatchStatus.voided => MatchOutcome.voided,
  MatchStatus.pending => MatchOutcome.upcoming,
};

MyStanding _standing(int? place, List<MyMatch> matches, StandingRow? qual) {
  if (place != null) return PlacedStanding(place);
  for (final m in matches) {
    if (m.outcome == MatchOutcome.live || m.outcome == MatchOutcome.upcoming) {
      return InBracketStanding(m);
    }
  }
  if (matches.isNotEmpty) {
    final last = matches.last;
    if (last.outcome == MatchOutcome.lost ||
        last.outcome == MatchOutcome.voided) {
      return EliminatedStanding(last);
    }
  }
  if (qual != null) {
    return QualificationStanding(rank: qual.rank, qualified: qual.qualified);
  }
  return const NotStartedStanding();
}

MyStats _stats(StandingRow? qual, List<MyMatch> matches) {
  var won = 0, lost = 0, shot = 0, points = 0, roundsWon = 0;
  int? best;
  for (final m in matches) {
    if (m.isBye) continue;
    if (m.outcome == MatchOutcome.won) won++;
    if (m.outcome == MatchOutcome.lost) lost++;
    final mine = m.myRounds;
    final theirs = m.opponentRounds;
    for (var i = 0; i < mine.length; i++) {
      final v = mine[i];
      if (v == null) continue;
      shot++;
      points += v;
      if (best == null || v > best) best = v;
      final o = i < theirs.length ? theirs[i] : null;
      if (o != null && v > o) roundsWon++;
    }
  }
  return MyStats(
    qualificationTotal: qual?.total,
    matchesWon: won,
    matchesLost: lost,
    roundsShot: shot,
    roundPoints: points,
    bestRound: best,
    roundsWonCount: roundsWon,
  );
}
