import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/app/not_found_screen.dart';
import 'package:nysana/shared/config.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/app_harness.dart';
import '../support/strings.dart';

/// Tab label, location and the phrase the section shows to a guest.
const _walk = [
  ('Турниры', '/tournaments', tournamentsPhrase),
  ('Мой клуб', '/training/club', 'Войдите, чтобы вступить в клуб'),
  ('Тренировки', '/training', trainingPhrase),
  ('Профиль', '/me', guestInvite),
  ('Главная', '/', homePhrase),
];

Future<void> _walkTabs(WidgetTester tester, AppHarness app) async {
  for (final (label, location, phrase) in _walk) {
    await tester.tap(tab(label));
    await tester.pumpAndSettle();
    expect(app.location, location, reason: label);
    expect(find.text(phrase), findsOneWidget, reason: label);
  }
}

void main() {
  testWidgets('1. a guest walks all five tabs', (tester) async {
    final app = await pumpApp(tester, id: FakeIdRepository());
    await tester.pumpAndSettle();
    expect(app.location, '/');
    expect(find.text(homePhrase), findsOneWidget);
    for (final label in ruTabs) {
      expect(tab(label), findsOneWidget, reason: label);
    }
    await _walkTabs(tester, app);
  });

  testWidgets('2. re-tapping the current tab keeps the location', (
    tester,
  ) async {
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(),
      location: '/training/club',
    );
    await tester.pumpAndSettle();
    await tester.tap(tab('Мой клуб'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(app.location, '/training/club');
    expect(find.text('Войдите, чтобы вступить в клуб'), findsOneWidget);

    await tester.tap(tab('Главная'));
    await tester.pumpAndSettle();
    await tester.tap(tab('Главная'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(app.location, '/');
  });

  testWidgets('League deep link and Club tab both remain reachable', (
    tester,
  ) async {
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(),
      location: '/league',
    );
    await tester.pumpAndSettle();
    expect(find.text(leaguePhrase), findsOneWidget);
    await tester.tap(tab('Мой клуб'));
    await tester.pumpAndSettle();
    expect(app.location, '/training/club');
    await tester.tap(find.byKey(const ValueKey('club-league')));
    await tester.pumpAndSettle();
    expect(app.location, '/league');
  });

  group('3. a cold start while the session restores', () {
    for (final (location, phrase) in [
      ('/me', guestInvite),
      ('/p/KZ-10001', publicResults),
      ('/tournaments', tournamentsPhrase),
    ]) {
      testWidgets('on $location: no invitation, no /sign-in', (tester) async {
        final id = FakeIdRepository(const SessionRestoring());
        final app = await pumpApp(
          tester,
          id: id,
          profile: publicProfiles(),
          location: location,
        );
        await tester.pump();
        expect(app.location, location);
        expect(find.text(guestInvite), findsNothing);
        expect(find.text(signInEmailSend), findsNothing);
        if (location == '/me') {
          expect(find.byType(CircularProgressIndicator), findsOneWidget);
        }

        id.session = const GuestSession();
        await tester.pumpAndSettle();
        expect(app.location, location);
        expect(find.text(phrase), findsOneWidget);
        expect(find.text(signInEmailSend), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
      });
    }
  });

  group('4. /p/:no', () {
    for (final raw in ['10001', 'kz-10001', 'KZ-010001', '%20KZ-10001%20']) {
      testWidgets('/p/$raw lands on /p/KZ-10001', (tester) async {
        final app = await pumpApp(
          tester,
          id: FakeIdRepository(),
          profile: publicProfiles(),
          location: '/p/$raw',
        );
        await tester.pumpAndSettle();
        expect(app.location, '/p/KZ-10001');
        expect(find.text('KZ-10001'), findsOneWidget);
        expect(find.text(publicResults), findsOneWidget);
      });
    }

    testWidgets('/p/KZ-0042 is canonical and stays', (tester) async {
      final app = await pumpApp(
        tester,
        id: FakeIdRepository(),
        profile: publicProfiles(),
        location: '/p/KZ-0042',
      );
      await tester.pumpAndSettle();
      expect(app.location, '/p/KZ-0042');
      expect(find.text('KZ-0042'), findsOneWidget);
    });

    testWidgets('/p/abc shows the page\'s own not-found state', (tester) async {
      final app = await pumpApp(
        tester,
        id: FakeIdRepository(),
        location: '/p/abc',
      );
      await tester.pumpAndSettle();
      expect(app.location, '/p/abc');
      expect(find.text(publicNotFound), findsOneWidget);
      expect(find.byType(NotFoundScreen), findsNothing);
      expect(find.text(signInEmailSend), findsNothing);
    });

    testWidgets('the page has no bottom bar; back goes Home on a cold start', (
      tester,
    ) async {
      final app = await pumpApp(
        tester,
        id: FakeIdRepository(),
        location: '/p/KZ-10001',
      );
      await tester.pumpAndSettle();
      expect(find.byType(NysanaBottomBar), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(app.location, '/');
      expect(find.text(homePhrase), findsOneWidget);
    });
  });

  testWidgets('4. an unknown path shows NotFoundScreen, which leads Home', (
    tester,
  ) async {
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(),
      location: '/nowhere/at/all',
    );
    await tester.pumpAndSettle();
    expect(find.byType(NotFoundScreen), findsOneWidget);
    expect(find.text(notFound), findsOneWidget);
    await tester.tap(find.text(notFoundAction));
    await tester.pumpAndSettle();
    expect(app.location, '/');
    expect(find.text(homePhrase), findsOneWidget);
  });

  group('5. /sign-in', () {
    testWidgets('«Войти» opens it; system back returns to /me with the bar', (
      tester,
    ) async {
      final app = await pumpApp(
        tester,
        id: FakeIdRepository(),
        location: '/me',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(signInButton));
      await tester.pumpAndSettle();
      expect(app.location, '/sign-in');
      expect(find.text(signInEmailSend), findsOneWidget);
      expect(find.byType(NysanaBottomBar), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(app.location, '/me');
      expect(find.text(guestInvite), findsOneWidget);
      expect(find.byType(NysanaBottomBar), findsOneWidget);
    });

    testWidgets('the AppBar back returns to /me', (tester) async {
      final app = await pumpApp(
        tester,
        id: FakeIdRepository(),
        location: '/me',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(signInButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(app.location, '/me');
      expect(find.byType(NysanaBottomBar), findsOneWidget);
    });

    testWidgets('a cold start: the AppBar back goes Home', (tester) async {
      final app = await pumpApp(
        tester,
        id: FakeIdRepository(),
        location: '/sign-in',
      );
      await tester.pumpAndSettle();
      expect(find.text(signInEmailSend), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(app.location, '/');
    });
  });

  testWidgets('6. system back on a non-Home tab root lands on Home', (
    tester,
  ) async {
    for (final location in [
      '/league',
      '/tournaments',
      '/training',
      '/me',
      '/training/club',
    ]) {
      final app = await pumpApp(
        tester,
        id: FakeIdRepository(),
        location: location,
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(app.location, '/', reason: location);
      expect(find.text(homePhrase), findsOneWidget, reason: location);
      expect(find.byType(NysanaBottomBar), findsOneWidget);
    }
  });

  testWidgets('7. the session is followed from launch, not from /me', (
    tester,
  ) async {
    final id = FakeIdRepository();
    await pumpApp(tester, id: id);
    await tester.pump();
    id.session = const SignedInSession(userId: 'u1', profile: ProfileNone());
    await tester.pump();

    await tester.tap(tab('Профиль'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text(profileNoneInvite), findsOneWidget);
  });

  testWidgets('12. an unconfigured build walks the tabs; sign-in is off', (
    tester,
  ) async {
    final app = await pumpApp(
      tester,
      id: const UnconfiguredIdRepository(),
      config: const AppConfig(),
    );
    await tester.pumpAndSettle();
    expect(find.text(homePhrase), findsOneWidget);
    await _walkTabs(tester, app);

    await tester.tap(tab('Профиль'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(signInButton));
    await tester.pumpAndSettle();
    expect(app.location, '/sign-in');
    expect(find.text(signInUnavailable), findsOneWidget);
    expect(find.text(signInEmailSend), findsNothing);
  });
}
