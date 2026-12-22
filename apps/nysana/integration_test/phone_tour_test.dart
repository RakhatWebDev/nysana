// The app on a real phone OS (ios.yml runs it on an iPhone simulator): the
// parts that go through the platform, not Dart. The diary's database file,
// the end timer's channel, the reminders, and the public screens.
//
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/phone_tour_test.dart \
//     --dart-define-from-file=config/<name>.json --dart-define=NYSANA_PILOT=false
//
// It only reads: a guest on the server from the defines (without them that
// part is skipped), then an archer with fakes instead of the server.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:nysana/app/app.dart';
import 'package:nysana/main.dart' as live;
import 'package:nysana/shared/config.dart';
import 'package:nysana/shared/local_reminders.dart';
import 'package:nysana/shared/preferences.dart';
import 'package:nysana_club/coach_testing.dart';
import 'package:nysana_club/testing.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_ui/nysana_ui.dart';
import 'package:nysana/features/training/club/club_providers.dart';
import 'package:nysana/features/training/coach/coach_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ids of the reminders the phone holds.
Future<List<int>> pendingReminderIds() async => [
  for (final r
      in await FlutterLocalNotificationsPlugin().pendingNotificationRequests())
    r.id,
];

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pump(const Duration(milliseconds: 300));
    if (Platform.isAndroid) await binding.convertFlutterSurfaceToImage();
    await tester.pump();
    await binding.takeScreenshot(name);
  }

  /// Frames for [d]: a live screen never settles (spinners, live refresh).
  Future<void> run(WidgetTester tester, Duration d) async {
    final end = DateTime.now().add(d);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> until(WidgetTester tester, Finder f) async {
    final end = DateTime.now().add(const Duration(seconds: 30));
    while (f.evaluate().isEmpty) {
      if (DateTime.now().isAfter(end)) fail('not on screen in 30 s: $f');
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final f = find.byKey(ValueKey(key));
    await until(tester, f);
    await tester.ensureVisible(f.last);
    await run(tester, const Duration(milliseconds: 400));
    await tester.tap(f.last);
    await run(tester, const Duration(milliseconds: 600));
  }

  Finder tab(int i) => find
      .descendant(
        of: find.byType(NysanaBottomBar),
        matching: find.byWidgetPredicate((w) => w is Text),
      )
      .at(i);

  Future<void> language(String code) async =>
      (await SharedPreferences.getInstance()).setString(
        AppLocaleNotifier.storageKey,
        code,
      );

  testWidgets(
    'a guest: home, tournaments, a tournament, sign-in',
    (tester) async {
      await language('ru');
      await live.main();
      await until(tester, find.byType(NysanaBottomBar));
      await run(tester, const Duration(seconds: 5));
      await shot(tester, '01-home');

      await tester.tap(tab(1));
      final tournament = find.byKey(
        const ValueKey('tournament-altyn-orda-atyrau-2026'),
      );
      await until(tester, tournament);
      await run(tester, const Duration(seconds: 1));
      await shot(tester, '02-tournaments');
      await tester.ensureVisible(tournament.first);
      await tester.tap(tournament.first);
      await run(tester, const Duration(seconds: 6));
      await shot(tester, '03-tournament');

      await tester.tap(tab(4));
      await run(tester, const Duration(seconds: 1));
      await tester.tap(find.text('Войти').first);
      await run(tester, const Duration(seconds: 2));
      expect(find.byType(TextField), findsWidgets);
      await shot(tester, '04-sign-in');
    },
    skip: !const AppConfig.fromEnvironment().isConfigured,
  );

  testWidgets('an archer: a training on the phone, the timer, reminders', (
    tester,
  ) async {
    await language('ru');
    final prefs = await SharedPreferences.getInstance();
    final reminders = LocalReminderScheduler();
    // The diary is the real one: its own SQLite file on the phone.
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          idRepositoryProvider.overrideWithValue(
            FakeIdRepository(
              const SignedInSession(userId: 'tour', profile: ProfileNone()),
            ),
          ),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          registryRepositoryProvider.overrideWithValue(
            FakeRegistryRepository(),
          ),
          competitionsRepositoryProvider.overrideWithValue(
            FakeCompetitionsRepository(),
          ),
          clubRepositoryProvider.overrideWithValue(FakeClubRepository()),
          coachRepositoryProvider.overrideWithValue(FakeCoachRepository()),
          reminderSchedulerProvider.overrideWithValue(const NoReminders()),
        ],
        child: const NysanaApp(),
      ),
    );
    await until(tester, find.byType(NysanaBottomBar));
    await tester.tap(tab(2));
    await tapKey(tester, 'training-start');
    await shot(tester, '05-new-block');
    await tester.ensureVisible(find.text('Начать блок').last);
    await tester.tap(find.text('Начать блок').last);
    for (final hits in [4, 3, 5]) {
      await tapKey(tester, 'training-hits-$hits');
    }
    expect(find.text('12/15'), findsOneWidget);
    await shot(tester, '06-training');

    await tapKey(tester, 'training-timer');
    await until(tester, find.byKey(const ValueKey('training-timer-screen')));
    await run(tester, const Duration(seconds: 3));
    await shot(tester, '07-timer');

    // The timer's own channel: an error there is silent in the app.
    const channel = MethodChannel('kz.nysana.live/end_timer');
    await channel.invokeMethod<void>('beeps', [100, 50, 100]);
    await channel.invokeMethod<void>('keepScreenOn', true);
    await channel.invokeMethod<void>('keepScreenOn', false);

    // Reminders reach the phone's own list. iOS keeps none without a
    // permission; the provisional one is given without a question.
    await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, provisional: true);
    await reminders.replace(
      first: 990,
      last: 999,
      channel: (id: 'tour', name: 'Tour'),
      notices: [
        ReminderNotice(
          id: 990,
          fireAt: DateTime.now().add(const Duration(days: 1)),
          title: 'Tour',
          body: 'Tour',
          payload: '/training',
        ),
      ],
    );
    expect(await pendingReminderIds(), contains(990));
    await reminders.replace(
      first: 990,
      last: 999,
      channel: (id: 'tour', name: 'Tour'),
      notices: const [],
    );
    expect(await pendingReminderIds(), isNot(contains(990)));
  });
}
