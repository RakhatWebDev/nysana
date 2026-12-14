import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/training/drills.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';

import '../../support/app_harness.dart';

FakeIdRepository _signedIn() => FakeIdRepository(
  const SignedInSession(userId: 'u1', profile: ProfileNone()),
);

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f.last);
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

Future<void> _snackGone(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

const _at = '2026-12-18T05:00:00Z';

Future<void> _put(
  MemoryTrainingStore store,
  TrainingTable t,
  Map<String, Object?> data,
) => store.writeLocal(
  'u1',
  TrainingRow(table: t, data: {...data, 'client_updated_at': _at}),
);

/// A finished training with one finished Жамбы match, [ends] = (me, them).
Future<void> _seedMatch(
  MemoryTrainingStore store,
  String id,
  String started,
  List<(int, int)> ends, {
  String opponent = 'Ерлан',
}) async {
  await _put(store, TrainingTable.sessions, {
    'id': id,
    'started_at': started,
    'ended_at': started,
    'mood_before': 3,
    'mood_after': 4,
  });
  await _put(store, TrainingTable.blocks, {
    'id': '$id-m',
    'session_id': id,
    'position': 1,
    'kind': 'match',
    'scoring': 'hits',
    'discipline_key': 'jamby',
    'distance_m': 30,
    'arrows_per_end': 5,
    'planned_ends': 3,
    'opponent_kind': 'person',
    'opponent_name': opponent,
    'start_diff': 0,
  });
  for (final (i, (me, them)) in ends.indexed) {
    await _put(store, TrainingTable.ends, {
      'id': '$id-e$i',
      'block_id': '$id-m',
      'position': i + 1,
      'arrows': 5,
      'hits': me,
      'opponent_hits': them,
    });
  }
}

Future<AppHarness> _open(
  WidgetTester tester,
  MemoryTrainingStore store, {
  String location = '/training',
}) async {
  tester.view.physicalSize = const Size(1080, 4000);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.runAsync(
    () => rootBundle.loadStructuredData(
      drillsAsset,
      (raw) async => parseDrills(raw),
    ),
  );
  final app = await pumpApp(
    tester,
    id: _signedIn(),
    training: store,
    location: location,
  );
  await tester.pumpAndSettle();
  return app;
}

void main() {
  testWidgets('«Как ты сейчас?» at the start: 3 is kept, then 5 after', (
    tester,
  ) async {
    final store = MemoryTrainingStore();
    await _open(tester, store);
    await _tapKey(tester, 'training-start');
    await tester.tap(find.text('Начать блок'));
    await tester.pumpAndSettle();
    expect(find.text('Как ты сейчас?'), findsOneWidget);
    await _tapKey(tester, 'training-mood-before-3');
    expect(find.byKey(const ValueKey('training-mood-before')), findsNothing);
    final s = (await store.rows('u1', TrainingTable.sessions)).single;
    expect(s.data['mood_before'], 3);

    await _tapKey(tester, 'training-hits-4');
    await _tapKey(tester, 'training-finish');
    expect(find.text('Как ты после?'), findsOneWidget);
    await _tapKey(tester, 'training-mood-5');
    await tester.tap(find.text('Закончить').last);
    await tester.pumpAndSettle();
    expect(find.text('Самочувствие 3 → 5'), findsOneWidget);
    final done = (await store.rows('u1', TrainingTable.sessions)).single;
    expect(done.data['mood_after'], 5);
    expect(done.data.containsKey('mood'), isFalse);
  });

  testWidgets('«Пропустить» hides the question', (tester) async {
    final store = MemoryTrainingStore();
    await _open(tester, store);
    await _tapKey(tester, 'training-start');
    await tester.tap(find.text('Начать блок'));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-mood-before-skip');
    expect(find.byKey(const ValueKey('training-mood-before')), findsNothing);
    final s = (await store.rows('u1', TrainingTable.sessions)).single;
    expect(s.data['mood_before'], isNull);
  });

  testWidgets('«Разобрать матч» keeps the tags, the routine and a note', (
    tester,
  ) async {
    final store = MemoryTrainingStore();
    await _seedMatch(store, 's1', _at, [(4, 5), (5, 3), (5, 4)]);
    await _open(tester, store, location: '/training/s/s1');
    expect(find.text('Победа'), findsOneWidget);
    await _tapKey(tester, 'match-reflect');
    await _tapKey(tester, 'match-tag-trailing');
    await _tapKey(tester, 'match-tag-target_panic');
    await _tapKey(tester, 'match-routine-yes');
    await tester.enterText(
      find.byKey(const ValueKey('match-reflection-note')),
      'дрожали руки',
    );
    await _tapKey(tester, 'match-reflection-save');
    expect(find.text('Разбор сохранён'), findsOneWidget);
    await _snackGone(tester);
    expect(
      find.text('Отставал · Таргет-паника · дрожали руки'),
      findsOneWidget,
    );
    final b = (await store.rows('u1', TrainingTable.blocks)).single;
    expect(b.data['reflection_tags'], ['trailing', 'target_panic']);
    expect(b.data['routine_helped'], 'yes');
  });

  testWidgets('a tie in a finished training can still be decided', (
    tester,
  ) async {
    final store = MemoryTrainingStore();
    await _seedMatch(store, 's1', _at, [(4, 5), (5, 3), (3, 4)]);
    await _open(tester, store, location: '/training/s/s1');
    expect(find.text('Ничья. Кто ближе к центру?'), findsOneWidget);
    await _tapKey(tester, 'match-shootoff-me');
    expect(find.text('Победа'), findsOneWidget);
  });

  testWidgets('the journal: training, its match and a drill by date', (
    tester,
  ) async {
    final store = MemoryTrainingStore();
    await _seedMatch(store, 's1', '2026-12-16T05:00:00Z', [
      (4, 5),
      (5, 3),
      (5, 4),
    ]);
    await _put(store, TrainingTable.drillLog, {
      'id': 'd1',
      'drill_id': 'box_breathing',
      'done_on': '2026-12-17',
    });
    final app = await _open(tester, store);
    await _tapKey(tester, 'training-journal');
    expect(app.location, '/training/journal');

    final order = [
      'journal-drill-d1',
      'journal-session-s1',
      'journal-match-s1-m',
    ].map((k) => tester.getTopLeft(find.byKey(ValueKey(k))).dy).toList();
    expect(order, orderedEquals([...order]..sort()));
    expect(find.text('Упражнение: Квадратное дыхание 4-4-4-4'), findsOneWidget);
    expect(find.text('Самочувствие 3 → 4'), findsOneWidget);
    expect(find.text('против Ерлан'), findsOneWidget);
  });

  testWidgets('«Мой прогресс» shows «Матчи»: came back 2 of 3', (tester) async {
    final store = MemoryTrainingStore();
    // Behind after end 1 and won (twice), behind and lost, ahead and won.
    await _seedMatch(store, 's1', '2026-12-15T05:00:00Z', [
      (4, 5),
      (5, 3),
      (5, 4),
    ]);
    await _seedMatch(store, 's2', '2026-12-16T05:00:00Z', [
      (3, 4),
      (5, 3),
      (5, 4),
    ]);
    await _seedMatch(store, 's3', '2026-12-17T05:00:00Z', [
      (2, 5),
      (4, 4),
      (5, 3),
    ]);
    await _seedMatch(store, 's4', '2026-12-18T05:00:00Z', [
      (5, 2),
      (4, 4),
      (4, 4),
    ]);
    final app = await _open(tester, store, location: '/training/progress');
    expect(app.location, '/training/progress');
    await tester.ensureVisible(
      find.byKey(const ValueKey('training-progress-matches')),
    );
    expect(find.text('Побед 3 · поражений 1'), findsOneWidget);
    expect(find.text('Отыгрался 2 из 3'), findsOneWidget);
    expect(find.text('Удержал ведение 1 из 1'), findsOneWidget);
  });

  testWidgets('no finished match: no «Матчи» card', (tester) async {
    await _open(tester, MemoryTrainingStore(), location: '/training/progress');
    expect(
      find.byKey(const ValueKey('training-progress-matches')),
      findsNothing,
    );
  });
}
