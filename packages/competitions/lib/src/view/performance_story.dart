import 'package:flutter/foundation.dart';

import '../data/models.dart';
import 'match_card.dart' show Accuracy;
import 'my_tournament.dart';
import 'program_view.dart';

/// How the athlete's bracket ended, for the story's last sentence.
sealed class StoryEnding {
  const StoryEnding();
}

/// Won the final.
final class ChampionEnding extends StoryEnding {
  const ChampionEnding();
}

/// Lost in [round]; [toChampion] — the winner of that match took 1st place.
final class LostEnding extends StoryEnding {
  const LostEnding(this.round, {this.toChampion = false});
  final RoundLabel round;
  final bool toChampion;
}

/// Won the bronze match.
final class BronzeEnding extends StoryEnding {
  const BronzeEnding();
}

/// No bracket for them (only the qualification).
final class NoBracketEnding extends StoryEnding {
  const NoBracketEnding();
}

/// «Моё выступление»: the athlete's finished programme as numbers and a
/// templated story, and what the share picture shows.
@immutable
final class PerformanceStory {
  const PerformanceStory({
    required this.program,
    required this.place,
    required this.qualTotal,
    required this.qualMax,
    required this.qualRank,
    required this.fieldSize,
    required this.matches,
    required this.wonRounds,
    required this.ending,
    required this.bestRound,
    required this.roundMax,
    required this.accuracy,
  });

  final MyProgram program;

  /// The final place; null — not published.
  final int? place;
  final int? qualTotal;
  final int? qualMax;
  final int? qualRank;
  final int fieldSize;

  /// Bracket matches shot (no byes), first to last.
  final List<MyMatch> matches;

  /// Main rounds won by shooting, first to last (byes left out).
  final List<RoundLabel> wonRounds;
  final StoryEnding ending;
  final int? bestRound;
  final int? roundMax;

  /// Qualification plus bracket rounds; null when the format is unknown.
  final Accuracy? accuracy;
}

/// Whether [p] is over for the athlete: a final place, or out of the
/// bracket, or the programme's bracket is done without them.
bool isPerformanceOver(MyProgram p) =>
    p.standing is PlacedStanding || p.standing is EliminatedStanding;

/// The story of [p] in [data]; null while the athlete is still shooting.
PerformanceStory? buildPerformanceStory(TournamentData data, MyProgram p) {
  if (!isPerformanceOver(p)) return null;
  final format = data.formats[p.program.competitionId];
  final shot = [
    for (final m in p.matches)
      if (!m.isBye) m,
  ];

  final champion = {
    for (final f in data.finalPlaces)
      if (f.competitionId == p.program.competitionId && f.place == 1) f.entryId,
  };

  final won = <RoundLabel>[];
  StoryEnding ending = const NoBracketEnding();
  for (final m in p.matches) {
    if (m.outcome == MatchOutcome.won) {
      if (m.label is BronzeMatch) {
        ending = const BronzeEnding();
      } else if (m.label is FinalRound) {
        ending = const ChampionEnding();
      } else if (!m.isBye) {
        won.add(m.label);
      }
    } else if (m.outcome == MatchOutcome.lost) {
      ending = LostEnding(
        m.label,
        toChampion:
            m.opponent != null &&
            m.label is! FinalRound &&
            champion.contains(m.opponent!.id),
      );
    }
  }

  int? best;
  var hits = p.stats.roundPoints, possible = 0;
  final roundMax = format?.roundMax;
  for (final m in shot) {
    for (final v in m.myRounds) {
      if (v == null) continue;
      if (best == null || v > best) best = v;
      if (roundMax != null) possible += roundMax;
    }
  }
  if (roundMax == null) hits = 0;
  final qualMax = format?.qualMax;
  final qualTotal = p.qualification?.total;
  if (qualMax != null && qualTotal != null) {
    hits += qualTotal;
    possible += qualMax;
  }

  return PerformanceStory(
    program: p,
    place: p.place,
    qualTotal: qualTotal,
    qualMax: qualMax,
    qualRank: p.qualification?.rank,
    fieldSize: p.fieldSize,
    matches: shot,
    wonRounds: won,
    ending: ending,
    bestRound: best,
    roundMax: roundMax,
    accuracy: possible == 0 ? null : Accuracy(hits, possible),
  );
}
