import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/shared/club_calendar.dart';
import 'package:nysana/shared/journey.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';

import '../../../support/app_harness.dart';

final _now = DateTime(2026, 12, 21, 18);
JourneyActivity _at(
  int day, {
  Set<String> targets = const {},
  bool reflected = false,
}) => JourneyActivity(
  finishedAt: DateTime(2026, 12, day, 12),
  targets: targets,
  reflected: reflected,
);

class _Offline implements TrainingTransport {
  @override
  Future<Map<String, Object?>> pull(String ownerId, int after, int limit) =>
      throw const TransportUnavailable('offline');

  @override
  Future<Map<String, Object?>> push(
    String ownerId,
    Map<String, List<Map<String, Object?>>> changes,
  ) => throw const TransportUnavailable('offline');
}

TrainingDiary _diary(
  MemoryTrainingStore store,
  ManualClock clock, {
  String owner = 'u1',
}) => TrainingDiary(
  ownerId: owner,
  store: store,
  clock: clock,
  autoSync: false,
  channel: TrainingChannel(ownerId: owner, store: store, transport: _Offline()),
);

Future<String> _practice(
  TrainingDiary diary,
  String target, {
  bool finished = true,
}) async {
  final id = await diary.startSession(first: BlockSetup.forTarget(target));
  final block = (await diary.session(id))!.current!;
  await diary.addEnd(block.id, hits: 0); // a miss is still real practice
  if (finished) await diary.finish(id, moodAfter: 3);
  return id;
}

void main() {
  test('no training means initial level, not fictitious awards', () {
    final j = computeJourney([], now: _now);
    expect(j.level, 0);
    expect(j.days, 0);
    expect(j.badgesEarned, 0);
    expect(j.currentWeeks, 0);
    expect(j.nextThreshold, 1);
  });

  test(
    'duplicates on a local calendar day and future records never add levels',
    () {
      final j = computeJourney([
        _at(21, targets: {'jamby'}, reflected: true),
        _at(21, targets: {'qalqan'}, reflected: true),
        _at(21, targets: {'puta'}, reflected: true),
        _at(22, targets: {'orta_asia'}),
      ], now: _now);
      expect(j.days, 1);
      expect(j.weekDays, 1);
      expect(j.level, 1);
      expect(j.reflectionDays, 1);
      expect(j.todayReflected, isTrue);
      expect(j.coreTargets, 3);
      expect(j.targets.contains('orta_asia'), isFalse);
      expect(j.earned(JourneyBadge.threeTargets), isTrue);
    },
  );

  test(
    'weekly streak survives rest days and breaks only after a missed week',
    () {
      final activities = [_at(1), _at(8), _at(15)];
      final j = computeJourney(activities, now: _now); // Monday, Dec 21
      expect(j.currentWeeks, 3);
      expect(j.longestWeeks, 3);
      expect(j.weekDays, 0);
      expect(j.todayPracticed, isFalse);
      expect(j.earned(JourneyBadge.threeWeeks), isTrue);
      final after = computeJourney(activities, now: DateTime(2026, 12, 28, 12));
      expect(after.currentWeeks, 0);
      expect(after.longestWeeks, 3);
    },
  );

  test('thresholds increase once per distinct day and cap the progress', () {
    final j = computeJourney([
      for (var i = 0; i < 65; i++)
        JourneyActivity(finishedAt: _now.subtract(Duration(days: i))),
    ], now: _now);
    expect(j.days, 65);
    expect(j.level, journeyThresholds.length - 1);
    expect(j.nextThreshold, isNull);
    expect(j.levelFraction, 1);
  });

  test(
    'actual diary excludes empty, unfinished, hidden and deleted practice',
    () async {
      final store = MemoryTrainingStore();
      final clock = ManualClock(_now.subtract(const Duration(hours: 1)));
      final diary = _diary(store, clock);
      try {
        final active = await _practice(diary, 'jamby', finished: false);
        expect(journeyActivity((await diary.session(active))!), isNull);
        final empty = await diary.startSession();
        await diary.finish(empty);
        expect(journeyActivity((await diary.session(empty))!), isNull);
        final first = await _practice(diary, 'jamby');
        final a = journeyActivity((await diary.session(first))!);
        expect(a, isNotNull);
        expect(a!.targets, {'jamby'});
        expect(a.reflected, isTrue);
        final row = (await store.row('u1', TrainingTable.sessions, first))!;
        await store.settle(
          'u1',
          [row],
          {(TrainingTable.sessions, first): 'training_invalid'},
        );
        expect(journeyActivity((await diary.session(first))!), isNull);
        await diary.setStatsHidden(first, true);
        expect(journeyActivity((await diary.session(first))!), isNull);
        await diary.setStatsHidden(first, false);
        expect(journeyActivity((await diary.session(first))!), isNotNull);
        await diary.deleteSession(first);
        expect(await diary.session(first), isNull);
        expect(journeyTargetFamily('qalqan_tr'), 'qalqan');
        expect(journeyTargetFamily('custom'), isNull);
        final warmup = await diary.startSession(
          first: const BlockSetup(
            kind: BlockKind.count,
            disciplineKey: 'jamby',
          ),
        );
        await diary.addArrows((await diary.session(warmup))!.current!.id, 5);
        await diary.finish(warmup);
        final count = journeyActivity((await diary.session(warmup))!);
        expect(count, isNotNull);
        expect(count!.targets, isEmpty);
      } finally {
        await diary.close();
        await store.close();
      }
    },
  );

  testWidgets('guest cannot see private journey data', (tester) async {
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      location: '/training/journey',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('journey-level')), findsNothing);
    expect(find.byKey(const ValueKey('journey-goal-2')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('journey follows the diary and keeps goals separate by account', (
    tester,
  ) async {
    final store = MemoryTrainingStore();
    final clock = ManualClock(_now.subtract(const Duration(hours: 1)));
    final diary = _diary(store, clock);
    await _practice(diary, 'jamby');
    await diary.close();
    final id = FakeIdRepository(
      const SignedInSession(userId: 'u1', profile: ProfileNone()),
    );
    final app = await pumpApp(
      tester,
      id: id,
      training: store,
      location: '/training/journey',
      overrides: [clockProvider.overrideWithValue(() => _now)],
    );
    await tester.pumpAndSettle();
    expect(find.text('Первый шаг'), findsOneWidget);
    final goal = find.byKey(const ValueKey('journey-goal-3'));
    await tester.scrollUntilVisible(
      goal,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(goal);
    await tester.pumpAndSettle();
    await tester.tap(goal);
    await tester.pumpAndSettle();
    expect(app.prefs.getInt('nysana.journey.weekDays.u1'), 3);
    expect(tester.widget<ChoiceChip>(goal).selected, isTrue);

    id.session = const SignedInSession(userId: 'u2', profile: ProfileNone());
    await tester.pumpAndSettle();
    expect(find.text('Первый шаг'), findsNothing);
    // Scroll to top because the new owner's empty view may retain position.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('journey-level')),
      -200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Начало'), findsOneWidget);
    expect(app.prefs.getInt('nysana.journey.weekDays.u2'), isNull);
    final defaultGoal = find.byKey(const ValueKey('journey-goal-2'));
    await tester.scrollUntilVisible(
      defaultGoal,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(tester.widget<ChoiceChip>(defaultGoal).selected, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
