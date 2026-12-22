import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';

import '../../support/app_harness.dart';

FakeIdRepository _signedIn() => FakeIdRepository(
  const SignedInSession(userId: 'u1', profile: ProfileNone()),
);

Future<void> _tapKey(WidgetTester tester, String key) async {
  // Slower than a double tap: the pads ignore those.
  await tester.pump(const Duration(milliseconds: 400));
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f.last);
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

const _template =
    'Стойка · Стрела на тетиву · Вдох, плечи вниз · Натяжение до упора · '
    'Прицел, взгляд в центр · Выпуск · Удержание до попадания';

final _timerRoutine = find.byKey(const ValueKey('training-timer-routine'));

/// Opens the end timer of the current block and lets it draw.
Future<void> _openTimer(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('training-timer')).last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _snackGone(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Future<void> _closeTimer(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('training-timer-screen')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('my routine: the template, the timer strip, the switch and '
      'the anchor in a match', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = MemoryTrainingStore();
    final app = await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training',
    );
    await tester.pumpAndSettle();

    // The first visit offers the 7 steps of the template.
    await _tapKey(tester, 'training-routine');
    expect(app.location, '/training/routine');
    for (var i = 0; i < 7; i++) {
      expect(find.byKey(ValueKey('routine-title-$i')), findsOneWidget);
    }
    expect(find.text('Стойка'), findsOneWidget);
    expect(find.text('Удержание до попадания'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('routine-anchor')),
      'Одна стрела — один выстрел',
    );
    await _tapKey(tester, 'routine-save');
    expect(find.text('Ритуал сохранён'), findsOneWidget);
    await _snackGone(tester);
    final rows = await store.rows('u1', TrainingTable.routines);
    expect(rows, hasLength(1));
    expect(rows.single.data['steps'], hasLength(7));

    // The training list shows the steps.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text(_template), findsOneWidget);

    // The end timer shows them in one line.
    await _tapKey(tester, 'training-start');
    await tester.tap(find.text('Начать блок').last);
    await tester.pumpAndSettle();
    await _openTimer(tester);
    expect(tester.widget<Text>(_timerRoutine).data, _template);
    await _closeTimer(tester);

    // The match reset shows my own anchor phrase.
    await _tapKey(tester, 'training-new-block');
    await _tapKey(tester, 'training-kind-match');
    await tester.enterText(
      find.byKey(const ValueKey('match-opponent-name')),
      'Ерлан',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'match-start');
    await _tapKey(tester, 'training-hits-4');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('training-hits-5')).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Одна стрела — один выстрел'), findsOneWidget);
    expect(find.text('Свой ритуал. Одна стрела.'), findsNothing);
  });

  testWidgets('«Показывать на таймере подхода» off hides the steps', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final app = await pumpApp(
      tester,
      id: _signedIn(),
      training: MemoryTrainingStore(),
      location: '/training/routine',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'routine-save');
    await _snackGone(tester);
    await _tapKey(tester, 'routine-show-on-timer');
    expect(app.prefs.getBool('nysana.training.showRoutine'), isFalse);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-start');
    await tester.tap(find.text('Начать блок').last);
    await tester.pumpAndSettle();
    await _openTimer(tester);
    expect(_timerRoutine, findsNothing);
    await _closeTimer(tester);
  });
}
