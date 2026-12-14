import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/training/end_timer.dart';
import 'package:nysana/features/training/end_timer_screen.dart';
import 'package:nysana/features/training/end_timer_signals.dart';
import 'package:nysana/l10n/generated/nysana_app_localizations.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../support/app_harness.dart';

const _s = Duration(seconds: 1);
Duration _at(num seconds) =>
    Duration(microseconds: (seconds * Duration.microsecondsPerSecond).round());

final class _Recorder implements EndTimerSignals {
  final played = <EndTimerSignal>[];
  final screenOn = <bool>[];
  var prepared = 0;

  @override
  void prepare() => prepared++;

  @override
  Future<void> play(EndTimerSignal signal) async => played.add(signal);

  @override
  Future<void> keepScreenOn(bool on) async => screenOn.add(on);
}

void main() {
  group('endSeconds', () {
    test('20 s per arrow: Жамбы 100, Орта Азия 140, Пута и Қалқан 180', () {
      expect(endSeconds(5), 100);
      expect(endSeconds(7), 140);
      expect(endSeconds(9), 180);
    });

    test('stays within the limits', () {
      expect(endSeconds(0), kMinEndSeconds);
      expect(endSeconds(36), kMaxEndSeconds);
    });
  });

  group('EndTimer.at', () {
    const t = EndTimer(shootSeconds: 100);

    test('prepares for 10 s, counting down', () {
      expect(
        t.at(Duration.zero),
        const EndTimerReading(EndTimerPhase.prepare, 10, 1),
      );
      expect(t.at(_at(0.4)).secondsLeft, 10);
      expect(t.at(_at(9.5)).secondsLeft, 1);
    });

    test('then shoots, counting the whole shooting time', () {
      final r = t.at(_at(10));
      expect(r.phase, EndTimerPhase.shoot);
      expect(r.secondsLeft, 100);
      expect(r.shootFraction, 1);
      expect(t.at(_at(60)).secondsLeft, 50);
      expect(t.at(_at(60)).shootFraction, closeTo(0.5, 1e-9));
    });

    test('the last 30 s are a warning', () {
      expect(t.at(_at(79.9)).phase, EndTimerPhase.shoot);
      expect(t.at(_at(80)).phase, EndTimerPhase.warning);
      expect(t.at(_at(80)).secondsLeft, 30);
      expect(t.at(_at(109.9)).secondsLeft, 1);
    });

    test('time is up at the end and after it', () {
      expect(t.at(_at(110)), const EndTimerReading(EndTimerPhase.over, 0, 0));
      expect(t.at(_at(500)).phase, EndTimerPhase.over);
      expect(t.total, _at(110));
    });

    test('a short time is a warning from its first second', () {
      const short = EndTimer(shootSeconds: 20);
      expect(short.at(_at(10)).phase, EndTimerPhase.warning);
    });

    test('no preparation shoots at once', () {
      const now = EndTimer(shootSeconds: 100, prepareSeconds: 0);
      expect(now.at(Duration.zero).phase, EndTimerPhase.shoot);
    });
  });

  group('EndTimer.signalsBetween', () {
    const t = EndTimer(shootSeconds: 100);

    test('the opening tick: to the line', () {
      expect(t.signalsBetween(null, Duration.zero), [EndTimerSignal.toLine]);
    });

    test('each boundary sounds once, on the tick that reaches it', () {
      expect(t.signalsBetween(_at(9.9), _at(10)), [EndTimerSignal.start]);
      expect(t.signalsBetween(_at(10), _at(10.1)), isEmpty);
      expect(t.signalsBetween(_at(79.99), _at(80.01)), [
        EndTimerSignal.warning,
      ]);
      expect(t.signalsBetween(_at(109), _at(111)), [EndTimerSignal.stop]);
      expect(t.signalsBetween(_at(111), _at(120)), isEmpty);
    });

    test('a long gap (a paused app) plays everything it skipped, in order', () {
      expect(t.signalsBetween(null, _at(200)), [
        EndTimerSignal.toLine,
        EndTimerSignal.start,
        EndTimerSignal.warning,
        EndTimerSignal.stop,
      ]);
    });

    test('a short time has no separate warning', () {
      const short = EndTimer(shootSeconds: 30);
      expect(short.signalsBetween(null, _at(100)), [
        EndTimerSignal.toLine,
        EndTimerSignal.start,
        EndTimerSignal.stop,
      ]);
    });

    test('no preparation: no «to the line», the start at once', () {
      const now = EndTimer(shootSeconds: 100, prepareSeconds: 0);
      expect(now.signalsBetween(null, Duration.zero), [EndTimerSignal.start]);
    });
  });

  group('EndTimerScreen', () {
    Future<_Recorder> pumpTimer(
      WidgetTester tester, {
      int seconds = 100,
    }) async {
      final rec = _Recorder();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [endTimerSignalsProvider.overrideWithValue(rec)],
          child: MaterialApp(
            theme: NysanaTheme.light(),
            locale: const Locale('ru'),
            supportedLocales: NysanaAppLocalizations.supportedLocales,
            localizationsDelegates: const [
              NysanaAppLocalizations.delegate,
              ...NysanaUiLocalizations.localizationsDelegates,
            ],
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => showEndTimer(context, shootSeconds: seconds),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      return rec;
    }

    String left(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('training-timer-left')))
        .data!;

    String phase(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('training-timer-phase')))
        .data!;

    testWidgets('runs through the phases with their signals', (tester) async {
      final rec = await pumpTimer(tester);
      expect(phase(tester), 'Приготовиться');
      expect(left(tester), '10');
      expect(rec.played, [EndTimerSignal.toLine]);
      expect(rec.screenOn, [true]);
      expect(find.text('из 100 с'), findsOneWidget);

      await tester.pump(_s * 10);
      expect(phase(tester), 'Стрельба');
      expect(left(tester), '100');
      expect(rec.played.last, EndTimerSignal.start);

      await tester.pump(_s * 70);
      expect(phase(tester), 'Осталось 30 секунд');
      expect(left(tester), '30');
      expect(rec.played.last, EndTimerSignal.warning);

      await tester.pump(_s * 30);
      expect(phase(tester), 'Время!');
      expect(left(tester), '0');
      expect(find.text('Коснитесь экрана, чтобы вернуться'), findsOneWidget);
      expect(rec.played, [
        EndTimerSignal.toLine,
        EndTimerSignal.start,
        EndTimerSignal.warning,
        EndTimerSignal.stop,
      ]);

      // Nothing more after the end.
      await tester.pump(_s * 60);
      expect(rec.played, hasLength(4));

      await tester.tap(find.byKey(const ValueKey('training-timer-screen')));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
      expect(rec.screenOn, [true, false]);
    });

    testWidgets('a tap stops it early and plays nothing more', (tester) async {
      final rec = await pumpTimer(tester, seconds: 140);
      await tester.pump(_s * 20);
      expect(left(tester), '130');
      expect(find.text('Коснитесь экрана, чтобы остановить'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('training-timer-screen')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('training-timer-screen')), findsNothing);
      await tester.pump(_s * 200);
      expect(rec.played, [EndTimerSignal.toLine, EndTimerSignal.start]);
      expect(rec.screenOn, [true, false]);
    });
  });

  testWidgets('the training: «Таймер 100 с» at the end, own time by long '
      'press', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileNone()),
      ),
      location: '/training',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('training-start')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Начать блок').last);
    await tester.pumpAndSettle();
    final location = app.location;

    // Жамбы, 5 arrows: 100 s by the rule.
    final button = find.byKey(const ValueKey('training-timer'));
    expect(
      find.descendant(of: button, matching: find.text('Таймер 100 с')),
      findsOneWidget,
    );

    // Own time: 100 → 120 s, kept on the phone.
    await tester.longPress(button);
    await tester.pumpAndSettle();
    expect(
      find.text('5 стрел × 20 с = 100 с, плюс 10 с на подготовку'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('training-timer-more')));
    await tester.tap(find.byKey(const ValueKey('training-timer-more')));
    await tester.pump();
    expect(find.text('120 с'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('training-timer-save')));
    await tester.pumpAndSettle();
    expect(find.text('Таймер 120 с'), findsOneWidget);
    expect(app.prefs.getInt('nysana.training.endSeconds.5'), 120);

    // The timer opens over everything and a tap brings the end back.
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('из 120 с'), findsOneWidget);
    await tester.pump(_s * 15);
    await tester.tap(find.byKey(const ValueKey('training-timer-screen')));
    await tester.pumpAndSettle();
    expect(app.location, location);
    expect(find.byKey(const ValueKey('training-hits-3')), findsOneWidget);

    // Back to the target's time: the saved one is cleared.
    await tester.longPress(button);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('training-timer-reset')));
    await tester.tap(find.byKey(const ValueKey('training-timer-save')));
    await tester.pumpAndSettle();
    expect(find.text('Таймер 100 с'), findsOneWidget);
    expect(app.prefs.getInt('nysana.training.endSeconds.5'), isNull);
  });
}
