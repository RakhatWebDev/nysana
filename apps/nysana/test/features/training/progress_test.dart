import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../support/app_harness.dart';

FakeIdRepository _signedIn() => FakeIdRepository(
  const SignedInSession(userId: 'u1', profile: ProfileNone()),
);

final class _Offline implements TrainingTransport {
  @override
  Future<Map<String, Object?>> pull(String ownerId, int after, int limit) =>
      throw const TransportUnavailable('offline');

  @override
  Future<Map<String, Object?>> push(
    String ownerId,
    Map<String, List<Map<String, Object?>>> changes,
  ) => throw const TransportUnavailable('offline');
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f.last);
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

/// Today's trainings: Жамбы 30 м (12 ends, 48 of 60), «Орта Азия» (4 ends)
/// and a warm-up of 10 arrows; one more Жамбы end before a competition.
Future<MemoryTrainingStore> _seed() async {
  final store = MemoryTrainingStore();
  final diary = TrainingDiary(
    ownerId: 'u1',
    store: store,
    channel: TrainingChannel(
      ownerId: 'u1',
      store: store,
      transport: _Offline(),
    ),
    autoSync: false,
  );
  final id = await diary.startSession(
    first: const BlockSetup(kind: BlockKind.count, disciplineKey: 'jamby'),
  );
  await diary.addArrows((await diary.session(id))!.current!.id, 10);
  final jamby = await diary.addBlock(id, BlockSetup.forTarget('jamby'));
  for (var i = 0; i < 12; i++) {
    await diary.addEnd(jamby, hits: 4);
  }
  final orta = await diary.addBlock(id, BlockSetup.forTarget('orta_asia'));
  for (var i = 0; i < 4; i++) {
    await diary.addEnd(orta, scores: [5, 4, 3, 0, 0, 1, 2]);
  }
  await diary.finish(id);
  final before = await diary.startSession(
    first: BlockSetup.forTarget('qalqan'),
  );
  await diary.addEnd((await diary.session(before))!.current!.id, hits: 9);
  await diary.finish(before, beforeCompetition: true);
  await diary.close();
  return store;
}

void main() {
  testWidgets('«Мой прогресс»: month, week, lines, goal, filter, weeks', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = (await tester.runAsync(_seed))!;
    final app = await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training',
    );
    await tester.pumpAndSettle();
    // 10 + 60 + 28 + 9 = 107 arrows this month.
    expect(find.text('107 стрел'), findsOneWidget);
    expect(find.text('за месяц'), findsOneWidget);
    await _tapKey(tester, 'training-progress');
    expect(app.location, '/training/progress');
    expect(find.text('Мой прогресс'), findsOneWidget);
    expect(find.text('Эта неделя: 107 стрел · 2 тренировки'), findsOneWidget);
    // Line cards are taller now (meters); the list builds lazily.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('training-progress-warmup')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(
      find.text('Разминка и пристрелка за месяц: 10 стрел, входят в объём'),
      findsOneWidget,
    );

    // Lines: 60 arrows of Жамбы are «мало данных» (fewer than 100).
    expect(find.text('Жамбы · 30 м'), findsOneWidget);
    expect(find.text('80 %'), findsOneWidget);
    final jamby = find.byKey(
      const ValueKey('training-progress-line-Жамбы · 30 м'),
    );
    final photo = tester.widget<TargetFace>(
      find.descendant(of: jamby, matching: find.byType(TargetFace)),
    );
    expect(photo.kind, TargetFaceKind.jamby);
    expect(photo.marks, isEmpty); // illustration, no invented arrow locations.
    final bar = tester.widget<LinearProgressIndicator>(
      find.descendant(
        of: jamby,
        matching: find.byType(LinearProgressIndicator),
      ),
    );
    expect(bar.value, closeTo(.8, .0001));
    expect(find.text('«Орта Азия» · 40 м'), findsOneWidget);
    expect(find.text('28 стрел · очки: 60'), findsOneWidget);
    expect(find.text('Қалқан қазақ · 50 м'), findsOneWidget);
    expect(find.text('мало данных'), findsNWidgets(3));

    // Only trainings before a competition: Қалқан alone.
    await tester.tap(find.text('Перед стартом'));
    await tester.pumpAndSettle();
    expect(find.text('Жамбы · 30 м'), findsNothing);
    expect(find.text('Қалқан қазақ · 50 м'), findsOneWidget);
    await tester.tap(find.text('Все тренировки'));
    await tester.pumpAndSettle();

    // The goal: 3000 arrows a month.
    await _tapKey(tester, 'training-progress-goal-edit');
    await tester.enterText(
      find.byKey(const ValueKey('training-progress-goal-field')),
      '0',
    );
    await tester.pumpAndSettle();
    expect(find.text('От 1 до 100 000'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('training-progress-goal-field')),
      '3000',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-progress-goal-save');
    expect(find.text('107 из 3000 стрел'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('training-progress-goal-bar')),
      findsOneWidget,
    );
    final goals = await store.rows('u1', TrainingTable.goals);
    expect(goals.single.data['arrows'], 3000);

    // «Орта Азия» opens its weeks and stances.
    await tester.ensureVisible(find.text('«Орта Азия» · 40 м'));
    await tester.tap(find.text('«Орта Азия» · 40 м'));
    await tester.pumpAndSettle();
    expect(find.text('По неделям'), findsOneWidget);
    expect(find.text('По положениям'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('training-progress-stance-standing')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('training-progress-stance-turning')),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Remove the goal (back at the top of the lazy list).
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('training-progress-goal-edit')),
      -200,
      scrollable: find.byType(Scrollable).last,
    );
    await _tapKey(tester, 'training-progress-goal-edit');
    await _tapKey(tester, 'training-progress-goal-remove');
    expect(find.text('За месяц: 107 стрел'), findsOneWidget);
  });

  testWidgets('«Кучность» from the marked ends of a line', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = (await tester.runAsync(() async {
      final store = MemoryTrainingStore();
      final diary = TrainingDiary(
        ownerId: 'u1',
        store: store,
        channel: TrainingChannel(
          ownerId: 'u1',
          store: store,
          transport: _Offline(),
        ),
        autoSync: false,
      );
      final id = await diary.startSession(first: BlockSetup.forTarget('jamby'));
      final block = (await diary.session(id))!.current!.id;
      for (var i = 0; i < 3; i++) {
        await diary.addEnd(
          block,
          hits: 4,
          marks: const [
            ArrowMark(-300, -300),
            ArrowMark(-400, -200),
            ArrowMark(-200, -400),
            ArrowMark(-300, -300),
            null,
          ],
        );
      }
      await diary.finish(id);
      await diary.close();
      return store;
    }))!;
    await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training/progress',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Жамбы · 30 м'));
    await tester.pumpAndSettle();
    expect(find.text('Кучность'), findsOneWidget);
    expect(find.text('Чаще уходит вниз и влево'), findsOneWidget);
    expect(find.text('Отметок: 12 · мимо без места: 3'), findsOneWidget);
  });

  testWidgets('«Личные рекорды»: the best standard round per target', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = (await tester.runAsync(() async {
      final store = MemoryTrainingStore();
      final diary = TrainingDiary(
        ownerId: 'u1',
        store: store,
        channel: TrainingChannel(
          ownerId: 'u1',
          store: store,
          transport: _Offline(),
        ),
        autoSync: false,
      );
      final id = await diary.startSession(first: BlockSetup.forTarget('jamby'));
      final block = (await diary.session(id))!.current!.id;
      for (final h in [5, 5, 4, 4, 3]) {
        await diary.addEnd(block, hits: h);
      }
      await diary.finish(id);
      await diary.close();
      return store;
    }))!;
    await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training/progress',
    );
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('training-progress-records'));
    await tester.ensureVisible(card);
    expect(find.text('Личные рекорды'), findsOneWidget);
    expect(find.byKey(const ValueKey('personal-record-jamby')), findsOneWidget);
    expect(find.text('21 из 25 · записал сам'), findsOneWidget);
  });
}
