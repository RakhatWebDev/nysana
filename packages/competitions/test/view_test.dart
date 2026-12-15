import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';

void main() {
  group('roundLabel', () {
    test('names rounds from the end', () {
      RoundLabel l(int round) =>
          roundLabel(kind: BracketKind.main, round: round, rounds: 5);
      expect(l(5), const FinalRound());
      expect(l(4), const SemifinalRound());
      expect(l(3), const FractionRound(4));
      expect(l(2), const FractionRound(8));
      expect(l(1), const FractionRound(16));
      expect(
        roundLabel(kind: BracketKind.third, round: 5, rounds: 5),
        const BronzeMatch(),
      );
    });
  });

  group('buildProgramView', () {
    test('qualification by place, bracket by round, bronze last', () {
      final v = buildProgramView(sampleTournament(), 'c-puta');
      expect([for (final l in v.qualification) l.standing.entryId].take(3), [
        'p-2',
        'p-1',
        'p-3',
      ]);
      expect(v.rounds, 3);
      expect(
        [for (final r in v.bracket) r.label],
        [
          const FractionRound(4),
          const SemifinalRound(),
          const FinalRound(),
          const BronzeMatch(),
        ],
      );
      expect(v.bracket.first.matches.map((m) => m.position), [1, 2, 3, 4]);
      expect(v.entryCount, 8);
      expect(v.places, isEmpty);
    });

    test('unplaced rows go last; a programme without a bracket', () {
      final v = buildProgramView(sampleTournament(), 'c-qalqan');
      expect(v.qualification.last.standing.entryId, 'q-4');
      expect(v.bracket, isEmpty);
      expect(v.eliminationStage, isNull);
    });

    test('final places by place', () {
      final v = buildProgramView(sampleTournament(finished: true), 'c-puta');
      expect([for (final p in v.places) p.place], [1, 2, 3, 4]);
      expect(v.places[1].entry?.id, 'p-1');
    });
  });

  group('buildMyTournament', () {
    final own = {for (final e in sampleOwnEntries) e.entryId};

    test('live: in the final now, matches in order, numbers', () {
      final my = buildMyTournament(sampleTournament(), own);
      expect(my.map((p) => p.program.competitionId), ['c-puta', 'c-qalqan']);
      final puta = my.first;
      expect(puta.qualification?.rank, 2);
      expect(puta.fieldSize, 8);
      expect(
        [for (final m in puta.matches) m.label],
        [const FractionRound(4), const SemifinalRound(), const FinalRound()],
      );
      expect(
        [for (final m in puta.matches) m.outcome],
        [MatchOutcome.won, MatchOutcome.won, MatchOutcome.live],
      );
      final qf = puta.matches.first;
      expect(qf.mySide, 2);
      expect(qf.myTotal, 13);
      expect(qf.opponentTotal, 10);
      expect(qf.opponent?.id, 'p-7');
      expect(puta.matches[1].match.method, MatchMethod.shootoff);

      final standing = puta.standing;
      expect(standing, isA<InBracketStanding>());
      expect((standing as InBracketStanding).next.label, const FinalRound());

      // 5 4 4 | 5 3 4 | 4 — seven rounds, 29 points; rounds won: qf 2,
      // sf 1 (5:4), final 1 (4:3).
      expect(puta.stats.matchesWon, 2);
      expect(puta.stats.matchesLost, 0);
      expect(puta.stats.roundsShot, 7);
      expect(puta.stats.roundPoints, 29);
      expect(puta.stats.bestRound, 5);
      expect(puta.stats.roundsWonCount, 4);
      expect(puta.stats.qualificationTotal, 293);
    });

    test('finished: the place wins over everything', () {
      final puta = buildMyTournament(
        sampleTournament(finished: true),
        own,
      ).first;
      expect(puta.place, 2);
      expect(puta.standing, isA<PlacedStanding>());
      expect(puta.matches.last.outcome, MatchOutcome.lost);
      expect(puta.stats.matchesLost, 1);
    });

    test('qualification only: rank and a shared place', () {
      final qalqan = buildMyTournament(sampleTournament(), own).last;
      expect(qalqan.matches, isEmpty);
      final s = qalqan.standing as QualificationStanding;
      expect(s.rank, 2);
      expect(qalqan.qualification?.tieGroup, 'g1');
    });

    test('eliminated without a final place yet', () {
      final my = buildMyTournament(sampleTournament(), {'p-7'}).single;
      final s = my.standing as EliminatedStanding;
      expect(s.match.label, const FractionRound(4));
      expect(s.match.outcome, MatchOutcome.lost);
    });

    test('not entered: nothing; not shot yet: not started', () {
      expect(buildMyTournament(sampleTournament(), {'nobody'}), isEmpty);
      final data = sampleTournament();
      final bare = TournamentData(
        tournament: data.tournament,
        programs: data.programs,
        stages: data.stages,
        entries: data.entries.values.toList(),
        standings: const [],
        matches: const [],
        finalPlaces: const [],
        loadedAt: data.loadedAt,
      );
      final my = buildMyTournament(bare, {'p-1'}).single;
      expect(my.standing, isA<NotStartedStanding>());
      expect(my.stats.averageRound, isNull);
    });
  });

  group('league', () {
    test('a round robin stage gives a table by place and tours by '
        'target', () {
      final base = sampleTournament();
      final data = TournamentData(
        tournament: base.tournament,
        programs: [
          const Program(
            competitionId: 'c-l',
            disciplineKey: 'jamby',
            disciplineName: LocalizedText({'ru': 'Жамбы'}),
            categoryKey: 'men_top',
            categoryName: LocalizedText({'ru': 'Мужчины — Высшая лига'}),
          ),
        ],
        stages: [
          StageInfo(
            id: 's-l',
            competitionId: 'c-l',
            kind: StageKind.parse('round_robin'),
            seq: 1,
            lifecycle: 'open',
          ),
        ],
        entries: const [],
        standings: [
          StandingRow.fromJson({
            'stage_id': 's-l',
            'entry_id': 'b',
            'rank': 2,
            'total': 1,
            'tiebreak': {'sets': 2, 'hits': 20, 'draws': 1},
          }),
          StandingRow.fromJson({
            'stage_id': 's-l',
            'entry_id': 'a',
            'rank': 1,
            'total': 3,
          }),
        ],
        matches: [
          for (final (id, tour, pos, target) in [
            ('m3', 2, 1, 2),
            ('m2', 1, 2, 1),
            ('m1', 1, 1, 2),
          ])
            BracketMatch.fromJson({
              'match_id': id,
              'stage_id': 's-l',
              'kind': 'main',
              'round': tour,
              'position': pos,
              'state': {
                'target': target,
                'ends1': [3, 2],
                'ends2': [1, 2],
                'sets1': 1,
                'sets2': 0,
              },
            }),
        ],
        finalPlaces: const [],
        loadedAt: base.loadedAt,
      );
      final v = buildProgramView(data, 'c-l');
      expect(v.isLeague, isTrue);
      expect(v.qualification, isEmpty);
      expect([for (final l in v.league) l.standing.entryId], ['a', 'b']);
      expect(v.league.last.standing.tiebreak['hits'], 20);
      expect([for (final t in v.tours) t.tour], [1, 2]);
      // By target, not by pair: m2 shoots on target 1.
      expect(v.tours.first.matches.map((m) => m.id), ['m2', 'm1']);
      final m = v.tours.first.matches.last;
      expect((m.target, m.sets1), (2, 1));
      expect(m.rounds1, [3, 2]);
    });
  });
}
