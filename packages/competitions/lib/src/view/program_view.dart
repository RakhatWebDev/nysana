import 'package:flutter/foundation.dart';

import '../data/models.dart';

/// The name of a bracket round, for the strings.
sealed class RoundLabel {
  const RoundLabel();
}

final class FinalRound extends RoundLabel {
  const FinalRound();
}

final class SemifinalRound extends RoundLabel {
  const SemifinalRound();
}

final class BronzeMatch extends RoundLabel {
  const BronzeMatch();
}

/// 1/[denominator] final: 1/4, 1/8, 1/16 …
final class FractionRound extends RoundLabel {
  const FractionRound(this.denominator);
  final int denominator;

  @override
  bool operator ==(Object other) =>
      other is FractionRound && other.denominator == denominator;

  @override
  int get hashCode => denominator.hashCode;
}

/// The label of [round] of a bracket of [rounds] main rounds.
RoundLabel roundLabel({
  required BracketKind kind,
  required int round,
  required int rounds,
}) {
  if (kind == BracketKind.third) return const BronzeMatch();
  final fromEnd = rounds - round;
  if (fromEnd <= 0) return const FinalRound();
  if (fromEnd == 1) return const SemifinalRound();
  return FractionRound(1 << fromEnd);
}

/// A qualification row with its participant.
@immutable
final class QualificationLine {
  const QualificationLine(this.standing, this.entry);
  final StandingRow standing;
  final EntryInfo? entry;
}

/// One column of the bracket.
@immutable
final class BracketRound {
  const BracketRound(this.label, this.kind, this.round, this.matches);
  final RoundLabel label;
  final BracketKind kind;
  final int round;
  final List<BracketMatch> matches;
}

/// A final place with its participant.
@immutable
final class PlaceLine {
  const PlaceLine(this.place, this.entry);
  final int place;
  final EntryInfo? entry;
}

/// One tour of a league: its matches by target.
@immutable
final class LeagueTour {
  const LeagueTour(this.tour, this.matches);
  final int tour;
  final List<BracketMatch> matches;
}

/// What the page shows for one programme.
@immutable
final class ProgramView {
  const ProgramView({
    required this.program,
    required this.qualificationStage,
    required this.eliminationStage,
    required this.qualification,
    required this.bracket,
    required this.places,
    required this.entryCount,
    this.leagueStage,
    this.league = const [],
    this.tours = const [],
  });

  final Program program;
  final StageInfo? qualificationStage;
  final StageInfo? eliminationStage;

  /// By place, unplaced last.
  final List<QualificationLine> qualification;

  /// Main rounds first to last, then the bronze match.
  final List<BracketRound> bracket;

  /// By place.
  final List<PlaceLine> places;
  final int entryCount;

  /// The round robin of a league programme (no qualification or bracket).
  final StageInfo? leagueStage;

  /// The league table by place.
  final List<QualificationLine> league;

  /// Tours first to last.
  final List<LeagueTour> tours;

  bool get isLeague => leagueStage != null;

  /// Main rounds of the bracket (0 — no bracket).
  int get rounds => bracket.where((r) => r.kind == BracketKind.main).length;
}

/// Builds the [ProgramView] of [competitionId].
ProgramView buildProgramView(TournamentData data, String competitionId) {
  final program = data.programs.firstWhere(
    (p) => p.competitionId == competitionId,
  );
  final qualStage = data.stageOf(competitionId, StageKind.qualification);
  final elimStage = data.stageOf(competitionId, StageKind.elimination);
  final leagueStage = data.stageOf(competitionId, StageKind.league);
  final league = [
    if (leagueStage != null)
      for (final s in data.standings)
        if (s.stageId == leagueStage.id)
          QualificationLine(s, data.entries[s.entryId]),
  ]..sort(_byRankThenBib);
  final leagueMatches = [
    if (leagueStage != null)
      for (final m in data.matches)
        if (m.stageId == leagueStage.id) m,
  ];
  final tourCount = leagueMatches.fold<int>(
    0,
    (max, m) => m.round > max ? m.round : max,
  );
  final tours = [
    for (var t = 1; t <= tourCount; t++)
      LeagueTour(
        t,
        leagueMatches.where((m) => m.round == t).toList()..sort(
          (a, b) => (a.target ?? a.position).compareTo(b.target ?? b.position),
        ),
      ),
  ];

  final qualification = [
    if (qualStage != null)
      for (final s in data.standings)
        if (s.stageId == qualStage.id)
          QualificationLine(s, data.entries[s.entryId]),
  ]..sort(_byRankThenBib);

  final matches = [
    if (elimStage != null)
      for (final m in data.matches)
        if (m.stageId == elimStage.id) m,
  ];
  final mainRounds = matches
      .where((m) => m.kind == BracketKind.main)
      .fold<int>(0, (max, m) => m.round > max ? m.round : max);
  final bracket = <BracketRound>[
    for (var r = 1; r <= mainRounds; r++)
      BracketRound(
        roundLabel(kind: BracketKind.main, round: r, rounds: mainRounds),
        BracketKind.main,
        r,
        _byPosition(
          matches.where((m) => m.kind == BracketKind.main && m.round == r),
        ),
      ),
    if (matches.any((m) => m.kind == BracketKind.third))
      BracketRound(
        const BronzeMatch(),
        BracketKind.third,
        mainRounds,
        _byPosition(matches.where((m) => m.kind == BracketKind.third)),
      ),
  ];

  final places = [
    for (final f in data.finalPlaces)
      if (f.competitionId == competitionId)
        PlaceLine(f.place, data.entries[f.entryId]),
  ]..sort((a, b) => a.place.compareTo(b.place));

  return ProgramView(
    program: program,
    qualificationStage: qualStage,
    eliminationStage: elimStage,
    qualification: qualification,
    bracket: bracket,
    places: places,
    entryCount: data.entries.values
        .where((e) => e.competitionId == competitionId)
        .length,
    leagueStage: leagueStage,
    league: league,
    tours: tours,
  );
}

List<BracketMatch> _byPosition(Iterable<BracketMatch> ms) =>
    ms.toList()..sort((a, b) => a.position.compareTo(b.position));

int _byRankThenBib(QualificationLine a, QualificationLine b) {
  final ra = a.standing.rank;
  final rb = b.standing.rank;
  if (ra != rb) {
    if (ra == null) return 1;
    if (rb == null) return -1;
    return ra.compareTo(rb);
  }
  return _bibKey(a.entry?.bib).compareTo(_bibKey(b.entry?.bib));
}

/// Numeric bibs in number order, others after them.
String _bibKey(String? bib) {
  final n = int.tryParse(bib ?? '');
  return n == null ? '~${bib ?? ''}' : n.toString().padLeft(8, '0');
}
