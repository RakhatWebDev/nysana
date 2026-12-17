import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

QualRow r(String id, int total, [int centre = 0]) =>
    QualRow(entryId: id, total: total, centre: centre);

MatchResult res(List<int> a, List<int> b, [String? so]) =>
    MatchResult(endsA: a, endsB: b, shootoffWinner: so);

void main() {
  group('suggestBracket', () {
    test('by headcount', () {
      expect(suggestBracket(5), BracketSize.semi);
      expect(suggestBracket(8), BracketSize.semi);
      expect(suggestBracket(9), BracketSize.quarter);
      expect(suggestBracket(12), BracketSize.quarter);
      expect(suggestBracket(16), BracketSize.quarter);
      expect(suggestBracket(17), BracketSize.eighth);
      expect(suggestBracket(30), BracketSize.eighth);
    });
    test('fromSlots', () {
      expect(BracketSize.fromSlots(8), BracketSize.quarter);
      expect(BracketSize.fromSlots(5), isNull);
    });
  });

  test('seedOrder', () {
    expect(seedOrder(4), [1, 4, 2, 3]);
    expect(seedOrder(8), [1, 8, 4, 5, 2, 7, 3, 6]);
    expect(seedOrder(16).toSet().length, 16);
    expect(seedOrder(16).take(2), [1, 16]);
  });

  group('standings', () {
    test('sorted by total then centre, equals share a place', () {
      final s = standings([
        r('a', 10),
        r('b', 14),
        r('c', 10, 2),
        r('d', 10, 2),
        r('e', 3),
      ], cut: 2);
      expect(s.map((x) => x.entryId), ['b', 'c', 'd', 'a', 'e']);
      expect(s.map((x) => x.place), [1, 2, 2, 4, 5]);
      expect(s.map((x) => x.tiedAtCut), [false, true, true, false, false]);
    });
    test('a group that ends on the cut is not tied at it', () {
      final s = standings([r('a', 5), r('b', 5), r('c', 1)], cut: 2);
      expect(s.any((x) => x.tiedAtCut), isFalse);
    });
  });

  group('resolveCut', () {
    final four = standings([
      r('x', 20),
      r('a', 10),
      r('b', 10),
      r('c', 10),
      r('d', 10),
      r('z', 2),
    ], cut: 4);

    test('4 equal on 3 places need a shootoff', () {
      expect(
        () => resolveCut(four, 4, const [], drawSeed: 'c1'),
        throwsA(
          isA<CompError>()
              .having((e) => e.kind, 'kind', CompErrorKind.shootoffNeeded)
              .having((e) => e.group, 'group', ['a', 'b', 'c', 'd'])
              .having((e) => e.places, 'places', 3),
        ),
      );
    });

    test('a round {a:1,b:1,c:0,d:1} drops c', () {
      final cut = resolveCut(four, 4, const [
        ShootoffRound(arrows: {'a': 1, 'b': 1, 'c': 0, 'd': 1}),
      ], drawSeed: 'c1');
      expect(cut.seeds.first, 'x');
      expect(cut.seeds.skip(1).toSet(), {'a', 'b', 'd'});
      expect(cut.out, ['c', 'z']);
    });

    test('two rounds of all misses are still open', () {
      expect(
        () => resolveCut(four, 4, const [
          ShootoffRound(arrows: {'a': 0, 'b': 0, 'c': 0, 'd': 0}),
          ShootoffRound(arrows: {'a': 0, 'b': 0, 'c': 0, 'd': 0}),
        ], drawSeed: 'c1'),
        throwsA(isA<CompError>().having((e) => e.places, 'places', 3)),
      );
    });

    test('a round missing someone does not count', () {
      expect(
        () => resolveCut(four, 4, const [
          ShootoffRound(arrows: {'a': 1, 'b': 1, 'd': 1}),
        ], drawSeed: 'c1'),
        throwsA(isA<CompError>()),
      );
    });

    final three = standings([
      r('x', 20),
      r('a', 10),
      r('b', 10),
      r('c', 10),
    ], cut: 2);

    test('a lower arrow never passes while a higher tie is open', () {
      // Найдено на тестовом вечере: 3 на 1 место, a и b попали, c
      // промахнулся — c не может пройти, a и b стреляют ещё круг.
      expect(
        () => resolveCut(three, 2, const [
          ShootoffRound(arrows: {'a': 1, 'b': 1, 'c': 0}),
        ], drawSeed: 's'),
        throwsA(
          isA<CompError>()
              .having((e) => e.group, 'group', unorderedEquals(['a', 'b']))
              .having((e) => e.places, 'places', 1),
        ),
      );
      final cut = resolveCut(three, 2, const [
        ShootoffRound(arrows: {'a': 1, 'b': 1, 'c': 0}),
        ShootoffRound(arrows: {'a': 0, 'b': 1}),
      ], drawSeed: 's');
      expect(cut.seeds, ['x', 'b']);
      expect(cut.out, ['a', 'c']);
      expect(cut.outGroup['a'] == cut.outGroup['c'], isFalse);
    });

    test(
      'zones: top arrow passes, the next tie shoots again, the lowest is out',
      () {
        final s = standings([
          r('a', 10),
          r('b', 10),
          r('c', 10),
          r('d', 10),
          r('z', 1),
        ], cut: 2);
        expect(
          () => resolveCut(s, 2, const [
            ShootoffRound(arrows: {'a': 3, 'b': 2, 'c': 2, 'd': 0}),
          ], drawSeed: 's'),
          throwsA(
            isA<CompError>()
                .having((e) => e.group, 'group', unorderedEquals(['b', 'c']))
                .having((e) => e.places, 'places', 1),
          ),
        );
        final cut = resolveCut(s, 2, const [
          ShootoffRound(arrows: {'a': 3, 'b': 2, 'c': 2, 'd': 0}),
          ShootoffRound(arrows: {'b': 1, 'c': 2}),
        ], drawSeed: 's');
        expect(cut.seeds, ['a', 'c']);
        expect(cut.out, ['b', 'd', 'z']);
      },
    );

    test('tableAfterCut puts the shootoff winner above the line', () {
      final cut = resolveCut(three, 2, const [
        ShootoffRound(arrows: {'a': 1, 'b': 1, 'c': 0}),
        ShootoffRound(arrows: {'a': 0, 'b': 1}),
      ], drawSeed: 's');
      final t = tableAfterCut(three, cut);
      expect(t.map((x) => x.entryId), ['x', 'b', 'a', 'c']);
      expect(t.map((x) => x.place), [1, 2, 3, 4]);
    });

    test('tableAfterCut: equals below the line share a place', () {
      final s = standings([r('a', 9), r('b', 5), r('c', 5), r('d', 5)], cut: 2);
      final cut = resolveCut(s, 2, const [
        ShootoffRound(arrows: {'b': 1, 'c': 0, 'd': 0}),
      ], drawSeed: 's');
      final t = tableAfterCut(s, cut);
      expect(t.map((x) => x.entryId).take(2), ['a', 'b']);
      expect(t.map((x) => x.place), [1, 2, 3, 3]);
    });

    final two = standings([r('a', 9), r('b', 9), r('c', 1)], cut: 1);

    test('zones: the higher arrow wins', () {
      final cut = resolveCut(two, 1, const [
        ShootoffRound(arrows: {'a': 2, 'b': 1}),
      ], drawSeed: 's');
      expect(cut.seeds, ['a']);
      expect(cut.out, ['b', 'c']);
    });

    test('equal arrows, the leader marks who is closer', () {
      final cut = resolveCut(two, 1, const [
        ShootoffRound(arrows: {'a': 1, 'b': 1}, closest: 'b'),
      ], drawSeed: 's');
      expect(cut.seeds, ['b']);
    });

    test('equals above the cut are seeded by a repeatable draw', () {
      final s = standings([r('a', 5), r('b', 5), r('c', 5), r('d', 1)], cut: 3);
      final one = resolveCut(s, 3, const [], drawSeed: 'comp-1').seeds;
      expect(one.toSet(), {'a', 'b', 'c'});
      expect(resolveCut(s, 3, const [], drawSeed: 'comp-1').seeds, one);
    });

    test('fewer people than places: everyone passes', () {
      final s = standings([r('a', 5), r('b', 3)], cut: 4);
      expect(resolveCut(s, 4, const [], drawSeed: 'x').seeds, ['a', 'b']);
    });
  });

  test('drawOrder is deterministic and a permutation', () {
    final d = drawOrder(['a', 'b', 'c', 'd'], 'seed');
    expect(d.toSet(), {'a', 'b', 'c', 'd'});
    expect(drawOrder(['d', 'c', 'b', 'a'], 'seed'), d);
  });

  group('bracket', () {
    test('6 people in 1/4: seeds 1 and 2 pass without a match', () {
      final b = buildBracket([
        's1',
        's2',
        's3',
        's4',
        's5',
        's6',
      ], BracketSize.quarter);
      final first = b.where((m) => m.round == 0).toList();
      expect(first.map((m) => (m.a, m.b)), [
        ('s1', null),
        ('s4', 's5'),
        ('s2', null),
        ('s3', 's6'),
      ]);
      expect(first[0].isBye, isTrue);
      expect(first[0].winner, 's1');
      expect(first[1].ready, isTrue);
      final semi = b.where((m) => m.round == 1).toList();
      expect(semi[0].a, 's1');
      expect(semi[0].bOpen, isTrue);
    });

    test('3 people in 1/2: the first waits in the final', () {
      final b = buildBracket(
        ['a', 'b', 'c'],
        BracketSize.semi,
        results: {
          (0, 1): res([5, 5, 5], [4, 4, 4]),
        },
      );
      final fin = b.firstWhere((m) => m.round == 1 && !m.bronze);
      expect(fin.a, 'a');
      expect(fin.b, 'b');
      expect(fin.ready, isTrue);
      final bronze = b.firstWhere((m) => m.bronze);
      expect(bronze.isBye, isTrue);
      expect(bronze.winner, 'c');
    });

    test('a tie without a shootoff has no winner yet', () {
      final b = buildBracket(
        ['a', 'b', 'c', 'd'],
        BracketSize.semi,
        results: {
          (0, 0): res([3, 3, 3], [4, 2, 3]),
        },
      );
      final m = b.firstWhere((m) => m.round == 0 && m.slot == 0);
      expect(m.winner, isNull);
      final b2 = buildBracket(
        ['a', 'b', 'c', 'd'],
        BracketSize.semi,
        results: {
          (0, 0): res([3, 3, 3], [4, 2, 3], 'b'),
        },
      );
      expect(b2.firstWhere((m) => m.round == 0).winner, 'd');
    });

    test('fewer than three ends is not finished', () {
      final b = buildBracket(
        ['a', 'b', 'c', 'd'],
        BracketSize.semi,
        results: {
          (0, 0): res([5, 5], [1, 1]),
        },
      );
      expect(b.first.winner, isNull);
      expect(b.first.started, isTrue);
    });
  });

  group('places', () {
    final four = ['a', 'b', 'c', 'd'];
    Map<(int, int), MatchResult> played({bool bronze = true}) => {
      (0, 0): res([5, 5, 5], [1, 1, 1]), // a beats d
      (0, 1): res([1, 1, 1], [5, 5, 5]), // c beats b
      (1, 0): res([2, 2, 2], [3, 3, 3]), // c beats a
      if (bronze) (1, 1): res([4, 4, 4], [1, 1, 1]), // d beats b
    };

    test('with a bronze match', () {
      final b = buildBracket(four, BracketSize.semi, results: played());
      final p = places(b, seeds: four, out: ['e', 'f']);
      expect(p.map((x) => (x.entryId, x.place)), [
        ('c', 1),
        ('a', 2),
        ('d', 3),
        ('b', 4),
        ('e', 5),
        ('f', 6),
      ]);
    });

    test('without bronze: two third places', () {
      final b = buildBracket(
        four,
        BracketSize.semi,
        results: played(bronze: false),
        bronze: false,
      );
      final p = places(b, seeds: four, out: const []);
      expect(p.map((x) => (x.entryId, x.place)), [
        ('c', 1),
        ('a', 2),
        ('b', 3),
        ('d', 3),
      ]);
    });

    test('quarter-final losers by table order', () {
      final seeds = ['s1', 's2', 's3', 's4', 's5', 's6'];
      final b = buildBracket(
        seeds,
        BracketSize.quarter,
        results: {
          (0, 1): res([1, 1, 1], [2, 2, 2]), // s5 beats s4
          (0, 3): res([1, 1, 1], [2, 2, 2]), // s6 beats s3
          (1, 0): res([5, 5, 5], [1, 1, 1]), // s1 beats s5
          (1, 1): res([5, 5, 5], [1, 1, 1]), // s2 beats s6
          (2, 0): res([5, 5, 5], [1, 1, 1]), // s1 champion
          (2, 1): res([5, 5, 5], [1, 1, 1]), // s5 bronze
        },
      );
      final p = places(b, seeds: seeds, out: const []);
      expect(p.map((x) => (x.entryId, x.place)), [
        ('s1', 1),
        ('s2', 2),
        ('s5', 3),
        ('s6', 4),
        ('s3', 5),
        ('s4', 6),
      ]);
    });

    test('an open match blocks places', () {
      final b = buildBracket(four, BracketSize.semi);
      expect(
        () => places(b, seeds: four, out: const []),
        throwsA(
          isA<CompError>().having(
            (e) => e.kind,
            'kind',
            CompErrorKind.matchesOpen,
          ),
        ),
      );
    });
  });

  group('ladder', () {
    MatchResult win(bool a) => MatchResult(
      endsA: a ? const [3, 3, 3] : const [1, 1, 1],
      endsB: a ? const [1, 1, 1] : const [3, 3, 3],
    );

    test('seed N meets N−1, the winner climbs to seed 1', () {
      final l = buildLadder(const ['s1', 's2', 's3', 's4', 's5']);
      expect(l.length, 4);
      expect((l[0].a, l[0].b), ('s4', 's5'));
      expect(l[1].a, 's3');
      expect(l[1].bOpen, isTrue);
      expect(l.last.a, 's1');
      expect([for (var i = 0; i < 4; i++) ladderSeedAt(5, i)], [4, 3, 2, 1]);
    });

    test('places: final, then where each seed entered', () {
      final l = buildLadder(
        const ['s1', 's2', 's3', 's4', 's5'],
        results: {
          (0, 0): win(false), // s5 бьёт s4
          (1, 0): win(false), // s5 бьёт s3
          (2, 0): win(true), // s2 бьёт s5
          (3, 0): win(false), // s2 бьёт s1
        },
      );
      expect(l[2].b, 's5');
      expect(l[3].b, 's2');
      final p = ladderPlaces(
        l,
        out: const ['x', 'y'],
        outGroup: const {'x': 0, 'y': 0},
      );
      expect(
        [for (final f in p) (f.entryId, f.place)],
        [
          ('s2', 1),
          ('s1', 2),
          ('s5', 3),
          ('s3', 4),
          ('s4', 5),
          ('x', 6),
          ('y', 6),
        ],
      );
    });

    test('open matches: no places yet', () {
      expect(
        () => ladderPlaces(buildLadder(const ['a', 'b', 'c']), out: const []),
        throwsA(isA<CompError>()),
      );
    });

    test('suggested size: 8, or everyone below 8', () {
      expect(suggestLadder(12), 8);
      expect(suggestLadder(5), 5);
      expect(suggestLadder(2), 3);
      expect(FinalFormat.fromWire('ladder'), FinalFormat.ladder);
      expect(FinalFormat.fromWire(null), FinalFormat.bracket);
    });
  });
}
