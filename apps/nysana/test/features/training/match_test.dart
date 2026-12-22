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

/// Taps without settling: the reset strip breathes for 30 s.
Future<void> _tapNow(WidgetTester tester, String key) async {
  // Slower than a double tap: the pads ignore those.
  await tester.pump(const Duration(milliseconds: 400));
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f.last);
  await tester.tap(f.last);
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

String _chip(WidgetTester tester, String key) =>
    ((tester.widget(find.byKey(ValueKey(key))) as dynamic).label as String);

final _reset = find.byKey(const ValueKey('training-reset'));

/// Starts a training with a Jamby block and opens «Матч» from «Сменить
/// дистанцию».
Future<AppHarness> _openMatch(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  final app = await pumpApp(
    tester,
    id: _signedIn(),
    training: MemoryTrainingStore(),
    location: '/training',
  );
  await tester.pumpAndSettle();
  await _tapKey(tester, 'training-start');
  await tester.tap(find.text('Начать блок'));
  await tester.pumpAndSettle();
  await _tapKey(tester, 'training-new-block');
  await _tapKey(tester, 'training-kind-match');
  expect(find.text('Новый матч'), findsOneWidget);
  return app;
}

void main() {
  testWidgets('a match with Erlan: three ends, a tie, closer to the centre', (
    tester,
  ) async {
    await _openMatch(tester);
    await tester.enterText(
      find.byKey(const ValueKey('match-opponent-name')),
      'Ерлан',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'match-start');
    expect(find.text('против Ерлан'), findsOneWidget);
    expect(_chip(tester, 'match-diff'), 'Равно');
    expect(_text(tester, 'training-next-end'), 'Подход 1 из 3');

    // End 1: mine 4, then the opponent's 5; the reset strip follows.
    expect(_text(tester, 'match-pad-label'), 'Мой подход');
    await _tapKey(tester, 'training-hits-4');
    expect(_text(tester, 'match-pad-label'), 'Подход соперника');
    await _tapNow(tester, 'training-hits-5');
    expect(_reset, findsOneWidget);
    expect(find.text('Свой ритуал. Одна стрела.'), findsOneWidget);
    expect(_chip(tester, 'match-diff'), 'Отстаю на 1');
    await _tapNow(tester, 'training-reset-skip');
    expect(_reset, findsNothing);

    // End 2 — the strip closes by itself after 30 s.
    await _tapKey(tester, 'training-hits-3');
    await _tapNow(tester, 'training-hits-4');
    expect(_reset, findsOneWidget);
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
    expect(_reset, findsNothing);

    // End 3: no strip after the last end; 12:12 asks for the centre.
    await _tapKey(tester, 'training-hits-5');
    await _tapNow(tester, 'training-hits-3');
    expect(_reset, findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('12:12'), findsOneWidget);
    expect(find.text('Ничья. Кто ближе к центру?'), findsOneWidget);
    await _tapKey(tester, 'match-shootoff-me');
    expect(_chip(tester, 'match-result'), 'Победа');

    // Fixing end 1 of the opponent: 5 → 3 makes me lead by 2.
    await tester.tap(find.widgetWithText(ActionChip, '4:5'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('training-hits-4')).last);
    await tester.pumpAndSettle();
    expect(_text(tester, 'match-edit-label'), 'Подход соперника');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('training-hits-3')).last);
    await tester.pumpAndSettle();
    expect(find.text('12:10'), findsOneWidget);
    expect(_chip(tester, 'match-diff'), 'Веду на 2');
  });

  testWidgets('«Начать» → «Матч» starts a training with the match', (
    tester,
  ) async {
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
    await _tapKey(tester, 'training-start');
    await _tapKey(tester, 'training-kind-match');
    expect(find.text('Новый матч'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('match-opponent-name')),
      'Ерлан',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'match-start');
    expect(app.location, startsWith('/training/s/'));
    expect(find.text('против Ерлан'), findsOneWidget);
    expect(await store.rows('u1', TrainingTable.sessions), hasLength(1));
  });

  testWidgets('«Начать» → «Матч», then back: no empty training', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = MemoryTrainingStore();
    await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-start');
    await _tapKey(tester, 'training-kind-match');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(await store.rows('u1', TrainingTable.sessions), isEmpty);
  });

  testWidgets('a virtual opponent: catching up from −3, its end first', (
    tester,
  ) async {
    final app = await _openMatch(tester);
    await _tapKey(tester, 'match-virtual');
    await _tapKey(tester, 'match-scenario-catch_up');
    // No history: the level is asked.
    expect(find.text('Сколько из 5 ты обычно попадаешь?'), findsOneWidget);
    await _tapKey(tester, 'match-usual-3');
    await _tapKey(tester, 'match-start');
    expect(find.text('виртуальный: Догоняю'), findsOneWidget);
    expect(_chip(tester, 'match-diff'), 'Отстаю на 3');
    // The opponent's end is on screen before the archer shoots.
    expect(_text(tester, 'match-virtual-end'), startsWith('Соперник: '));
    final drawn = _text(tester, 'match-virtual-end');
    final theirs = int.parse(drawn.substring('Соперник: '.length));
    // Leaving and coming back does not draw the end again.
    final here = app.location;
    for (var i = 0; i < 5; i++) {
      app.router.go('/training');
      await tester.pumpAndSettle();
      app.router.go(here);
      await tester.pumpAndSettle();
      expect(_text(tester, 'match-virtual-end'), drawn);
    }
    await _tapNow(tester, 'training-hits-5');
    expect(_reset, findsOneWidget);
    expect(find.widgetWithText(ActionChip, '5:$theirs'), findsOneWidget);
  });

  testWidgets('an ordinary block has no reset strip', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await pumpApp(
      tester,
      id: _signedIn(),
      training: MemoryTrainingStore(),
      location: '/training',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-start');
    await tester.tap(find.text('Начать блок'));
    await tester.pumpAndSettle();
    await _tapNow(tester, 'training-hits-4');
    expect(_reset, findsNothing);
  });
}
