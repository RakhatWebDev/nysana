import 'package:flutter/foundation.dart';

import '../data/models.dart';
import 'program_view.dart';

/// What kind of fact a line of the match card states. The text is a
/// template per kind (in the widgets), never free text.
enum MatchFactKind {
  /// 1st in the qualification.
  bestQualification,

  /// Shot [MatchFact.a] bracket rounds in this tournament, lost none.
  noRoundLost,

  /// [MatchFact.a] bracket rounds with the best possible total.
  perfectRounds,

  /// Beat an opponent seeded [MatchFact.a] (higher than their own seed).
  beatHigherSeed,

  /// Accuracy [MatchFact.a] % against the opponent's [MatchFact.b] %.
  betterAccuracy,

  /// The pair met [MatchFact.a] times; side 1 won [MatchFact.b], side 2
  /// [MatchFact.c].
  headToHead,
}

/// One templated line of the match card.
@immutable
final class MatchFact {
  const MatchFact(this.kind, {this.a = 0, this.b = 0, this.c = 0});

  final MatchFactKind kind;
  final int a;
  final int b;
  final int c;

  @override
  bool operator ==(Object other) =>
      other is MatchFact &&
      other.kind == kind &&
      other.a == a &&
      other.b == b &&
      other.c == c;

  @override
  int get hashCode => Object.hash(kind, a, b, c);

  @override
  String toString() => 'MatchFact($kind, $a, $b, $c)';
}

/// A match an athlete won on the way to this one.
@immutable
final class PathStep {
  const PathStep({
    required this.match,
    required this.label,
    required this.mySide,
    this.opponent,
  });

  final BracketMatch match;
  final RoundLabel label;
  final int mySide;
  final EntryInfo? opponent;

  bool get isBye => match.method == MatchMethod.bye;
  int? get myTotal => mySide == 1 ? match.total1 : match.total2;
  int? get opponentTotal => mySide == 1 ? match.total2 : match.total1;
}

/// Hits and the best possible hits; [percent] rounds down.
@immutable
final class Accuracy {
  const Accuracy(this.hits, this.possible);

  final int hits;
  final int possible;

  int get percent => possible == 0 ? 0 : (hits * 100) ~/ possible;
}

/// One athlete of the match card.
@immutable
final class MatchSideView {
  const MatchSideView({
    required this.side,
    required this.entry,
    required this.qualification,
    required this.path,
    required this.accuracy,
    required this.facts,
  });

  /// 1 or 2.
  final int side;

  /// Null — not known yet (or a bye).
  final EntryInfo? entry;
  final StandingRow? qualification;

  /// Won matches before this one, first to last.
  final List<PathStep> path;

  /// Over the whole tournament so far; null when the format is unknown.
  final Accuracy? accuracy;

  /// At most three, in rule order.
  final List<MatchFact> facts;

  int? get seed => qualification?.seed;
}

/// Everything the match card shows from the tournament's own data.
@immutable
final class MatchCardView {
  const MatchCardView({
    required this.program,
    required this.match,
    required this.label,
    required this.side1,
    required this.side2,
    required this.qualificationSize,
    this.format,
  });

  final Program program;
  final BracketMatch match;
  final RoundLabel label;
  final MatchSideView side1;
  final MatchSideView side2;

  /// Participants of the qualification table.
  final int qualificationSize;
  final ProgramFormat? format;

  MatchSideView sideOf(int side) => side == 1 ? side1 : side2;
}

/// The card of bracket match [matchId]; null when [data] has no such
/// bracket match.
MatchCardView? buildMatchCardView(TournamentData data, String matchId) {
  BracketMatch? match;
  for (final m in data.matches) {
    if (m.id == matchId) match = m;
  }
  if (match == null) return null;
  StageInfo? stage;
  for (final s in data.stages) {
    if (s.id == match.stageId) stage = s;
  }
  if (stage == null || stage.kind != StageKind.elimination) return null;
  final view = buildProgramView(data, stage.competitionId);
  final format = data.formats[stage.competitionId];

  RoundLabel? label;
  for (final r in view.bracket) {
    if (r.matches.any((m) => m.id == matchId)) label = r.label;
  }

  MatchSideView side(int s) {
    final id = s == 1 ? match!.entry1 : match!.entry2;
    final entry = id == null ? null : data.entries[id];
    StandingRow? qual;
    if (id != null) {
      for (final line in view.qualification) {
        if (line.standing.entryId == id) qual = line.standing;
      }
    }
    final path = id == null ? const <PathStep>[] : _path(data, view, match, id);
    return MatchSideView(
      side: s,
      entry: entry,
      qualification: qual,
      path: path,
      accuracy: id == null ? null : _accuracy(view, format, id, qual),
      facts: const [],
    );
  }

  final s1 = side(1);
  final s2 = side(2);
  return MatchCardView(
    program: view.program,
    match: match,
    label: label ?? const FinalRound(),
    side1: _withFacts(s1, s2, view, format),
    side2: _withFacts(s2, s1, view, format),
    qualificationSize: view.qualification.length,
    format: format,
  );
}

/// The pair's line from the server's past meetings; null when they never
/// met.
MatchFact? headToHeadFact(MatchPreview preview) {
  final h = preview.headToHead;
  if (h.played == 0) return null;
  return MatchFact(MatchFactKind.headToHead, a: h.played, b: h.won1, c: h.won2);
}

/// Matches [entryId] won before [current] (byes included), in round order.
/// For the bronze match: every main match they won.
List<PathStep> _path(
  TournamentData data,
  ProgramView view,
  BracketMatch current,
  String entryId,
) {
  final out = <PathStep>[];
  for (final r in view.bracket) {
    if (r.kind != BracketKind.main) continue;
    if (current.kind == BracketKind.main && r.round >= current.round) continue;
    for (final m in r.matches) {
      final side = m.sideOf(entryId);
      if (side == null) continue;
      if (m.status != MatchStatus.decided || m.winnerEntry != entryId) continue;
      final opp = side == 1 ? m.entry2 : m.entry1;
      out.add(
        PathStep(
          match: m,
          label: r.label,
          mySide: side,
          opponent: opp == null ? null : data.entries[opp],
        ),
      );
    }
  }
  return out;
}

/// Qualification plus every bracket round shot so far, against the best
/// possible; null when neither part's maximum is known.
Accuracy? _accuracy(
  ProgramView view,
  ProgramFormat? format,
  String entryId,
  StandingRow? qual,
) {
  if (format == null) return null;
  var hits = 0, possible = 0;
  final qualMax = format.qualMax;
  if (qualMax != null && qual?.total != null) {
    hits += qual!.total!;
    possible += qualMax;
  }
  final roundMax = format.roundMax;
  if (roundMax != null) {
    for (final r in view.bracket) {
      for (final m in r.matches) {
        final side = m.sideOf(entryId);
        if (side == null || m.method == MatchMethod.bye) continue;
        for (final v in side == 1 ? m.rounds1 : m.rounds2) {
          if (v == null) continue;
          hits += v;
          possible += roundMax;
        }
      }
    }
  }
  return possible == 0 ? null : Accuracy(hits, possible);
}

MatchSideView _withFacts(
  MatchSideView me,
  MatchSideView other,
  ProgramView view,
  ProgramFormat? format,
) {
  final id = me.entry?.id;
  if (id == null) return me;
  final facts = <MatchFact>[];

  if (me.qualification?.rank == 1) {
    facts.add(const MatchFact(MatchFactKind.bestQualification));
  }

  // Bracket rounds before this match (finished matches only).
  var shot = 0, lost = 0, perfect = 0;
  final roundMax = format?.roundMax;
  for (final step in me.path) {
    final m = step.match;
    if (step.isBye) continue;
    final mine = step.mySide == 1 ? m.rounds1 : m.rounds2;
    final theirs = step.mySide == 1 ? m.rounds2 : m.rounds1;
    for (var i = 0; i < mine.length; i++) {
      final v = mine[i];
      if (v == null) continue;
      shot++;
      final o = i < theirs.length ? theirs[i] : null;
      if (o != null && v < o) lost++;
      if (roundMax != null && v == roundMax) perfect++;
    }
  }
  if (shot > 0 && lost == 0) {
    facts.add(MatchFact(MatchFactKind.noRoundLost, a: shot));
  }
  if (perfect > 0) {
    facts.add(MatchFact(MatchFactKind.perfectRounds, a: perfect));
  }

  final mySeed = me.seed;
  if (mySeed != null) {
    int? best;
    for (final step in me.path) {
      final oppId = step.opponent?.id;
      if (oppId == null || step.isBye) continue;
      int? oppSeed;
      for (final line in view.qualification) {
        if (line.standing.entryId == oppId) oppSeed = line.standing.seed;
      }
      if (oppSeed != null &&
          oppSeed < mySeed &&
          (best == null || oppSeed < best)) {
        best = oppSeed;
      }
    }
    if (best != null) {
      facts.add(MatchFact(MatchFactKind.beatHigherSeed, a: best));
    }
  }

  final a = me.accuracy, b = other.accuracy;
  if (a != null && b != null && a.percent - b.percent >= 5) {
    facts.add(
      MatchFact(MatchFactKind.betterAccuracy, a: a.percent, b: b.percent),
    );
  }

  return MatchSideView(
    side: me.side,
    entry: me.entry,
    qualification: me.qualification,
    path: me.path,
    accuracy: me.accuracy,
    facts: List.unmodifiable(facts.take(3)),
  );
}
