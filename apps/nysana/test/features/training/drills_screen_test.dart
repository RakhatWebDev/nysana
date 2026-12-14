import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';

import 'package:nysana/features/training/drills.dart';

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

int _cards(String prefix) => find
    .byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith(prefix),
    )
    .evaluate()
    .length;

Future<AppHarness> _open(WidgetTester tester, MemoryTrainingStore store) async {
  // Tall enough for a whole tab of cards (the list builds lazily).
  tester.view.physicalSize = const Size(1080, 6000);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  // The asset loads on real I/O; once cached, the provider reads it at once.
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
    location: '/training',
  );
  await tester.pumpAndSettle();
  await _tapKey(tester, 'training-drills');
  return app;
}

void main() {
  testWidgets('the library: 7 head cards, 5 technique cards, a note that '
      'no coach checked them', (tester) async {
    final app = await _open(tester, MemoryTrainingStore());
    expect(app.location, '/training/drills');
    expect(find.byKey(const ValueKey('drills-unverified')), findsOneWidget);
    expect(_cards('drill-'), 7);
    expect(find.text('Сброс 30 с'), findsOneWidget);

    await _tapKey(tester, 'drills-tab-technique');
    expect(_cards('drill-'), 5);
    expect(find.text('Пирамида 3-5-7-9'), findsOneWidget);
  });

  testWidgets('the filter «Отстаю» keeps only the cards for it', (
    tester,
  ) async {
    await _open(tester, MemoryTrainingStore());
    await _tapKey(tester, 'drills-filter-trailing');
    // reset_30, match_script, process_not_score, anchor_phrase.
    expect(_cards('drill-'), 4);
    expect(find.text('Идеальный выстрел'), findsNothing);

    await _tapKey(tester, 'drills-tab-technique');
    expect(_cards('drill-'), 1);
    expect(find.text('Матч против колоды карт'), findsOneWidget);
  });

  testWidgets('«Сделал» writes the drill log; breathing counts down', (
    tester,
  ) async {
    final store = MemoryTrainingStore();
    final app = await _open(tester, store);
    await _tapKey(tester, 'drill-reset_30');
    expect(app.location, '/training/drills/reset_30');

    await tester.tap(find.byKey(const ValueKey('drill-start')));
    await tester.pump();
    expect(find.byKey(const ValueKey('drill-breath')), findsOneWidget);
    expect(find.textContaining('Вдох'), findsWidgets);
    await tester.pump(const Duration(seconds: 5));
    expect(find.textContaining('Пауза'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('drill-stop')));
    await tester.pump();
    expect(find.byKey(const ValueKey('drill-start')), findsOneWidget);

    await _tapKey(tester, 'drill-done');
    expect(find.text('Отмечено'), findsOneWidget);
    final log = await store.rows('u1', TrainingTable.drillLog);
    expect(log, hasLength(1));
    expect(log.single.data['drill_id'], 'reset_30');
    await _snackGone(tester);
    expect(find.byKey(const ValueKey('drill-done-times')), findsOneWidget);
    // A head drill has no «В тренировку».
    expect(find.byKey(const ValueKey('drill-to-training')), findsNothing);
  });

  testWidgets('«В тренировку» starts a training with a technique block', (
    tester,
  ) async {
    final store = MemoryTrainingStore();
    final app = await _open(tester, store);
    await _tapKey(tester, 'drills-tab-technique');
    await _tapKey(tester, 'drill-pyramid');
    await _tapKey(tester, 'drill-to-training');
    expect(app.location, startsWith('/training/s/'));
    final blocks = await store.rows('u1', TrainingTable.blocks);
    expect(blocks, hasLength(1));
    expect(blocks.single.data['kind'], 'count');
    expect(blocks.single.data['purpose'], 'technique');
  });
}
