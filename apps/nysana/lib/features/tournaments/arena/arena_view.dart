import 'package:nysana_competitions/nysana_competitions.dart';

/// The spectator view uses the exact public match/standing projections.
/// No local result calculation, no invented timestamps or rankings.
List<BracketMatch> arenaMatches(TournamentData data, String competitionId) {
  final stages = data.stagesOf(competitionId).map((s) => s.id).toSet();
  int priority(MatchStatus status) => switch (status) {
    MatchStatus.inProgress => 0,
    MatchStatus.pending => 1,
    MatchStatus.decided => 2,
    MatchStatus.voided => 3,
  };
  return [
    for (final m in data.matches)
      if (stages.contains(m.stageId) &&
          m.entry1 != null &&
          m.entry2 != null &&
          m.status != MatchStatus.voided)
        m,
  ]..sort((a, b) {
    final status = priority(a.status).compareTo(priority(b.status));
    if (status != 0) return status;
    final round = a.round.compareTo(b.round);
    return round == 0 ? a.position.compareTo(b.position) : round;
  });
}
