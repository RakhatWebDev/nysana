import 'dart:math';

import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/training_fake_server.dart';

const owner = 'u-a';

void main() {
  group('VirtualOpponent', () {
    double mean(MatchScenario scenario, double level) {
      final o = VirtualOpponent(
        scenario: scenario,
        level: level,
        zones: const [0, 1],
        arrows: 9,
        random: Random(1),
      );
      var sum = 0;
      for (var i = 0; i < 1000; i++) {
        sum += o.nextEnd().hits!;
      }
      return sum / 1000;
    }

    test('an even opponent shoots at the archer\'s level', () {
      expect(mean(MatchScenario.even, 0.6), closeTo(5.4, 0.3));
    });

    test('a pressing opponent shoots clearly above it', () {
      expect(
        mean(MatchScenario.pressure, 0.6),
        greaterThanOrEqualTo(mean(MatchScenario.even, 0.6) + 1.2),
      );
    });

    test('extreme levels stay within the arrows of an end', () {
      for (final level in [0.0, 1.0]) {
        for (final scenario in MatchScenario.values) {
          final o = VirtualOpponent(
            scenario: scenario,
            level: level,
            zones: const [0, 1],
            arrows: 5,
            random: Random(1),
          );
          for (var i = 0; i < 200; i++) {
            expect(o.nextEnd().hits, inInclusiveRange(0, 5));
          }
        }
      }
    });

    test('on «Орта Азия» it scores only by the target\'s rings', () {
      final zones = targetOf('orta_asia')!.zones;
      for (final scenario in MatchScenario.values) {
        final o = VirtualOpponent(
          scenario: scenario,
          level: 0.7,
          zones: zones,
          arrows: 7,
          random: Random(1),
        );
        for (var i = 0; i < 200; i++) {
          final end = o.nextEnd();
          expect(end.hits, isNull);
          expect(end.scores, hasLength(7));
          expect(end.scores!.every(zones.contains), isTrue);
        }
      }
    });

    /// Points per hit over many ends.
    double perHit(VirtualOpponent o) {
      var sum = 0;
      var hits = 0;
      for (var i = 0; i < 400; i++) {
        for (final x in o.nextEnd().scores!) {
          if (x > 0) {
            sum += x;
            hits++;
          }
        }
      }
      return sum / hits;
    }

    VirtualOpponent zoned(
      MatchScenario scenario,
      List<int> zones,
      Map<int, int> counts,
    ) => VirtualOpponent(
      scenario: scenario,
      level: 0.8,
      zones: zones,
      arrows: 9,
      zoneCounts: counts,
      random: Random(1),
    );

    test('on Turkish Қалқан it hits the rings the archer hits', () {
      final centre = [
        for (var i = 0; i < 30; i++)
          ...zoned(
            MatchScenario.even,
            const [0, 1, 2],
            const {2: 40},
          ).nextEnd().scores!,
      ];
      expect(centre.toSet(), {0, 2});
      final ring = zoned(
        MatchScenario.pressure,
        const [0, 1, 2],
        const {1: 40},
      );
      final ringSet = {for (var i = 0; i < 30; i++) ...ring.nextEnd().scores!};
      expect(ringSet, {0, 1});
    });

    test('on «Орта Азия» an even opponent scores like the archer per hit', () {
      final zones = targetOf('orta_asia')!.zones;
      const counts = {3: 50, 4: 50};
      expect(
        perHit(zoned(MatchScenario.even, zones, counts)),
        closeTo(3.5, 0.15),
      );
      expect(
        perHit(zoned(MatchScenario.pressure, zones, counts)),
        greaterThan(perHit(zoned(MatchScenario.even, zones, counts)) + 0.15),
      );
    });

    test('with no history every ring can come; pressure aims higher', () {
      final even = zoned(MatchScenario.even, const [0, 1, 2], const {});
      final evenSet = {for (var i = 0; i < 30; i++) ...even.nextEnd().scores!};
      expect(evenSet, {0, 1, 2});
      expect(
        perHit(zoned(MatchScenario.pressure, const [0, 1, 2], const {})),
        greaterThan(
          perHit(zoned(MatchScenario.even, const [0, 1, 2], const {})) + 0.2,
        ),
      );
    });

    test('one end of one match is drawn the same every time', () {
      ({int? hits, List<int>? scores}) draw(String block, int end) =>
          VirtualOpponent(
            scenario: MatchScenario.even,
            level: 0.6,
            zones: targetOf('orta_asia')!.zones,
            arrows: 7,
            random: Random(virtualSeed(block, end)),
          ).nextEnd();
      expect(draw('b-1', 2).scores, draw('b-1', 2).scores);
      expect(virtualSeed('b-1', 2), isNot(virtualSeed('b-1', 3)));
      expect(virtualSeed('b-1', 2), isNot(virtualSeed('b-2', 2)));
    });

    test('the starting difference comes from the scenario', () {
      int start(MatchScenario s) => VirtualOpponent(
        scenario: s,
        level: 0.5,
        zones: const [0, 1],
        arrows: 5,
      ).startDiff;
      expect(start(MatchScenario.catchUp), -3);
      expect(start(MatchScenario.hold), 2);
      expect(start(MatchScenario.pressure), 0);
      expect(start(MatchScenario.even), 0);
    });
  });

  group('archerLevel', () {
    late ManualClock clock;
    late TrainingDiary diary;
    late MemoryTrainingStore store;
    var n = 0;

    setUp(() {
      n = 0;
      clock = ManualClock(DateTime.utc(2026, 12, 15, 5));
      store = MemoryTrainingStore();
      final server = FakeTrainingServer(clock);
      diary = TrainingDiary(
        ownerId: owner,
        store: store,
        channel: TrainingChannel(
          ownerId: owner,
          store: store,
          transport: server,
          clock: clock,
        ),
        autoSync: false,
        clock: clock,
        newId: () => 'id-${(++n).toString().padLeft(3, '0')}',
      );
    });
    tearDown(() => diary.close());

    /// Тренировка Жамбы 30 м: подходы по 5 стрел с [hits] попаданиями.
    Future<void> jamby(List<int> hits) async {
      final s = await diary.startSession(first: BlockSetup.forTarget('jamby'));
      final b = (await diary.session(s))!.current!.id;
      for (final h in hits) {
        await diary.addEnd(b, hits: h);
      }
      await diary.finish(s);
    }

    Future<double?> level({
      String? key = 'jamby',
      double? distance = 30,
    }) async => archerLevel(
      [for (final s in await diary.sessions()) s.view],
      targetKey: key,
      distanceM: distance,
      now: clock.now(),
    );

    test('no history — no level', () async {
      expect(await level(), isNull);
    });

    test('fewer than 30 arrows — no level', () async {
      await jamby([3, 3, 3, 3, 3]);
      expect(await level(), isNull);
    });

    test('50 arrows with 30 hits — 0.6', () async {
      await jamby([3, 3, 3, 3, 3, 3, 3, 3, 3, 3]);
      expect(await level(), 0.6);
      expect(await level(distance: 50), isNull);
      expect(await level(key: 'qalqan'), isNull);
    });

    test('match arrows count, the opponent\'s do not', () async {
      await jamby([3, 3, 3, 3, 3, 3]);
      final s = await diary.startSession();
      final m = await diary.addMatch(
        s,
        MatchSetup(
          block: BlockSetup.forTarget('jamby'),
          opponent: OpponentKind.person,
          opponentName: 'Ерлан',
        ),
      );
      for (var i = 0; i < 4; i++) {
        await diary.addMatchEnd(m, hits: 3, opponentHits: 5);
      }
      expect(await level(), 0.6);
    });

    test('archerZones counts the rings of the archer\'s arrows', () async {
      final s = await diary.startSession(
        first: BlockSetup.forTarget('qalqan_tr'),
      );
      final b = (await diary.session(s))!.current!.id;
      await diary.addEnd(b, scores: [2, 2, 1, 0, 2, 1, 0, 2, 2]);
      final counts = archerZones(
        [for (final x in await diary.sessions()) x.view],
        targetKey: 'qalqan_tr',
        distanceM: BlockSetup.forTarget('qalqan_tr').distanceM,
        now: clock.now(),
      );
      expect(counts, {2: 5, 1: 2});
    });

    test('arrows older than 28 days do not count', () async {
      await jamby([5, 5, 5, 5, 5, 5, 5, 5, 5, 5]);
      clock.advance(const Duration(days: 29));
      expect(await level(), isNull);
      await jamby([2, 2, 2, 2, 2, 2, 2, 2, 2, 2]);
      expect(await level(), 0.4);
    });
  });
}
