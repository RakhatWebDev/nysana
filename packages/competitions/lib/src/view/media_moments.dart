import 'package:flutter/foundation.dart';

import '../data/media_feed.dart';
import '../data/models.dart';
import 'program_view.dart';

/// What happened (media helper, step 1). Rules only, no AI.
enum MomentKind {
  /// The final; [MediaMoment.at] — first entry, [MediaMoment.until] — last.
  finalMatch,

  /// The bronze match, like [finalMatch].
  bronzeMatch,

  /// A bracket match decided by a shoot-off; [MediaMoment.a]:[MediaMoment.b]
  /// is the tied score before it.
  shootoff,

  /// The winner was behind (or level) before the last round:
  /// [MediaMoment.a]:[MediaMoment.b] — winner : loser before it.
  comeback,

  /// Won by at most one arrow: [MediaMoment.a]:[MediaMoment.b] — the
  /// final totals, winner first.
  oneArrow,

  /// The winner was seeded [MediaMoment.a], the loser [MediaMoment.b]:
  /// 8 places lower or more, or the top seed went out.
  upset,

  /// A country record in qualification: [MediaMoment.a] — the total;
  /// [MediaMoment.equalled] when equalled.
  record,

  /// Every arrow of a bracket round at its best: round [MediaMoment.a],
  /// shot by [MediaMoment.entryId]. Listed last; there can be many.
  perfectRound,
}

/// The seed gap that makes a win an upset.
const upsetSeedGap = 8;

/// One line of the moments list.
@immutable
final class MediaMoment {
  const MediaMoment({
    required this.kind,
    required this.program,
    this.at,
    this.until,
    this.match,
    this.label,
    this.entryId,
    this.a,
    this.b,
    this.equalled = false,
  });

  final MomentKind kind;
  final Program program;

  /// When (tournament's local time); null — the journal has no time.
  final DateTime? at;

  /// End of a final or bronze match.
  final DateTime? until;

  /// The bracket match (null for a record).
  final BracketMatch? match;
  final RoundLabel? label;

  /// The archer of a record or a perfect round.
  final String? entryId;
  final int? a;
  final int? b;
  final bool equalled;

  @override
  bool operator ==(Object other) =>
      other is MediaMoment &&
      other.kind == kind &&
      other.program.competitionId == program.competitionId &&
      other.at == at &&
      other.until == until &&
      other.match?.id == match?.id &&
      other.label == label &&
      other.entryId == entryId &&
      other.a == a &&
      other.b == b &&
      other.equalled == equalled;

  @override
  int get hashCode => Object.hash(
    kind,
    program.competitionId,
    at,
    until,
    match?.id,
    entryId,
    a,
    b,
  );

  @override
  String toString() =>
      'MediaMoment($kind, ${match?.id ?? entryId}, $a, $b, $at)';
}

/// Every moment of the tournament, by time; perfect rounds last (they can
/// be hidden). Matches are read from the public snapshot [data]; the times
/// and records from [feed].
List<MediaMoment> buildMediaMoments(TournamentData data, MediaFeed feed) {
  final programs = {for (final p in data.programs) p.competitionId: p};
  final stageComp = {for (final s in data.stages) s.id: s.competitionId};
  final seeds = <String, int>{};
  for (final s in data.standings) {
    final seed = s.seed;
    if (seed != null) seeds[s.entryId] = seed;
  }
  final roundsOf = <String, int>{};
  for (final m in data.matches) {
    if (m.kind == BracketKind.main && m.round > (roundsOf[m.stageId] ?? 0)) {
      roundsOf[m.stageId] = m.round;
    }
  }

  final main = <MediaMoment>[];
  final perfect = <MediaMoment>[];

  for (final m in data.matches) {
    final program = programs[stageComp[m.stageId]];
    if (program == null || m.entry1 == null || m.entry2 == null) continue;
    final label = roundLabel(
      kind: m.kind,
      round: m.round,
      rounds: roundsOf[m.stageId] ?? m.round,
    );
    final times = feed.matches[m.id];
    final format = data.formats[program.competitionId];

    MediaMoment moment(
      MomentKind kind, {
      DateTime? at,
      DateTime? until,
      String? entryId,
      int? a,
      int? b,
    }) => MediaMoment(
      kind: kind,
      program: program,
      at: at,
      until: until,
      match: m,
      label: label,
      entryId: entryId,
      a: a,
      b: b,
    );

    if (m.status != MatchStatus.pending && m.status != MatchStatus.voided) {
      if (label is FinalRound || label is BronzeMatch) {
        main.add(
          moment(
            label is FinalRound
                ? MomentKind.finalMatch
                : MomentKind.bronzeMatch,
            at: times?.start,
            until: m.status == MatchStatus.decided ? times?.end : null,
          ),
        );
      }
    }

    // Perfect rounds, as soon as they are shot.
    final best = format?.roundMax;
    if (best != null && best > 0) {
      for (final (side, list) in [(1, m.rounds1), (2, m.rounds2)]) {
        for (var i = 0; i < list.length; i++) {
          if (list[i] == best) {
            perfect.add(
              moment(
                MomentKind.perfectRound,
                at: times?.rounds[i + 1],
                entryId: side == 1 ? m.entry1 : m.entry2,
                a: i + 1,
              ),
            );
          }
        }
      }
    }

    final winner = m.winnerEntry;
    final decided =
        m.status == MatchStatus.decided &&
        winner != null &&
        (m.method == MatchMethod.score || m.method == MatchMethod.shootoff);
    if (!decided) continue;
    final winSide = m.sideOf(winner);
    if (winSide == null) continue;
    final loser = winSide == 1 ? m.entry2! : m.entry1!;
    final wr = winSide == 1 ? m.rounds1 : m.rounds2;
    final lr = winSide == 1 ? m.rounds2 : m.rounds1;
    final shot = _shotRounds(wr, lr);
    final wTotal = _sum(wr, shot);
    final lTotal = _sum(lr, shot);
    final lastRoundAt = shot == 0 ? null : times?.rounds[shot];

    // The close finish: shoot-off, else comeback, else one arrow.
    if (m.method == MatchMethod.shootoff) {
      main.add(
        moment(
          MomentKind.shootoff,
          at: times?.shootoff ?? times?.end,
          a: wTotal,
          b: lTotal,
        ),
      );
    } else if (shot >= 2 && _sum(wr, shot - 1) <= _sum(lr, shot - 1)) {
      main.add(
        moment(
          MomentKind.comeback,
          at: lastRoundAt ?? times?.end,
          a: _sum(wr, shot - 1),
          b: _sum(lr, shot - 1),
        ),
      );
    } else if (shot >= 1 && wTotal - lTotal <= (format?.arrowMax ?? 1)) {
      main.add(
        moment(
          MomentKind.oneArrow,
          at: lastRoundAt ?? times?.end,
          a: wTotal,
          b: lTotal,
        ),
      );
    }

    final ws = seeds[winner];
    final ls = seeds[loser];
    if (ws != null && ls != null && ws > ls) {
      if (ws - ls >= upsetSeedGap || ls == 1) {
        main.add(moment(MomentKind.upset, at: times?.end, a: ws, b: ls));
      }
    }
  }

  for (final r in feed.records) {
    final entry = data.entries[r.entryId];
    final program = entry == null ? null : programs[entry.competitionId];
    if (program == null) continue;
    main.add(
      MediaMoment(
        kind: MomentKind.record,
        program: program,
        at: feed.qualificationDone[r.entryId],
        entryId: r.entryId,
        a: r.total,
        equalled: r.equalled,
      ),
    );
  }

  main.sort(_byTime);
  perfect.sort(_byTime);
  return [...main, ...perfect];
}

/// Rounds both sides have shot, from the first: a gap stops the count.
int _shotRounds(List<int?> a, List<int?> b) {
  var n = 0;
  while (n < a.length && n < b.length && a[n] != null && b[n] != null) {
    n++;
  }
  return n;
}

int _sum(List<int?> list, int n) {
  var s = 0;
  for (var i = 0; i < n && i < list.length; i++) {
    s += list[i] ?? 0;
  }
  return s;
}

/// By time, unknown times last; then by kind for a stable order.
int _byTime(MediaMoment x, MediaMoment y) {
  final a = x.at;
  final b = y.at;
  if (a != null && b != null) {
    final c = a.compareTo(b);
    if (c != 0) return c;
  } else if (a != null) {
    return -1;
  } else if (b != null) {
    return 1;
  }
  final k = x.kind.index.compareTo(y.kind.index);
  if (k != 0) return k;
  return (x.match?.id ?? x.entryId ?? '').compareTo(
    y.match?.id ?? y.entryId ?? '',
  );
}
