import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../support/app_harness.dart';
import '../../support/strings.dart';

const _profile = Profile(
  personId: 'p1',
  nysanaNo: 10001,
  names: PersonNames(
    base: NameForm(familyName: 'Family', givenName: 'Given'),
  ),
);

/// A repository whose session stream fails until [fail] is false.
final class _FailingSessions implements IdRepository {
  var fail = true;
  var listens = 0;

  @override
  Session get current => const GuestSession();

  @override
  Stream<Session> get sessions {
    listens++;
    return fail
        ? Stream.error(StateError('sessions failed'))
        : Stream.value(const GuestSession());
  }

  @override
  Future<IdResult> sendEmailCode(String email) async => const IdResult.ok();

  @override
  Future<IdResult> verifyEmailCode(String email, String code) async =>
      const IdResult.ok();

  @override
  Future<IdResult> signInWithGoogle() async => const IdResult.ok();

  @override
  Future<IdResult> signOut() async => const IdResult.ok();

  @override
  Future<IdResult> refresh() async => const IdResult.ok();

  @override
  Future<void> dispose() async {}
}

void main() {
  group('8. /me signed in', () {
    testWidgets('ProfileLoading shows only the spinner', (tester) async {
      final id = FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileLoading()),
      );
      await pumpApp(tester, id: id, location: '/me');
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text(profilePlaceholder), findsNothing);
      expect(find.text(signOutButton), findsNothing);
      expect(find.text(guestInvite), findsNothing);
    });

    testWidgets('ProfileNone invites to find oneself, and «Выйти»', (
      tester,
    ) async {
      final id = FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileNone()),
      );
      await pumpApp(tester, id: id, location: '/me');
      await tester.pumpAndSettle();
      expect(find.text(profileNoneInvite), findsOneWidget);
      expect(find.text(signOutButton), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(guestInvite), findsNothing);
    });

    testWidgets('ProfileLoaded shows the number and «Выйти»', (tester) async {
      final id = FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
      );
      await pumpApp(tester, id: id, location: '/me');
      await tester.pumpAndSettle();
      expect(find.text(profilePlaceholder), findsNothing);
      expect(find.text('KZ-10001'), findsOneWidget);
      expect(find.text(signOutButton), findsOneWidget);
    });

    testWidgets('ProfileFailed shows ErrorBanner; retry refreshes', (
      tester,
    ) async {
      final id = FakeIdRepository(
        const SignedInSession(
          userId: 'u1',
          profile: ProfileFailed(IdError.network),
        ),
      );
      await pumpApp(tester, id: id, location: '/me');
      await tester.pumpAndSettle();
      expect(find.byType(ErrorBanner), findsOneWidget);
      expect(find.text(networkError), findsOneWidget);
      expect(find.text(profilePlaceholder), findsNothing);
      expect(find.text(signOutButton), findsNothing);

      await tester.tap(find.text(retry));
      await tester.pump();
      expect(id.calls, ['refresh']);
    });

    testWidgets('«Выйти» signs out and shows the invitation', (tester) async {
      final id = FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileNone()),
      );
      await pumpApp(tester, id: id, location: '/me');
      await tester.pumpAndSettle();
      await tester.tap(find.text(signOutButton));
      await tester.pumpAndSettle();
      expect(id.calls, ['signOut']);
      expect(find.text(guestInvite), findsOneWidget);
      expect(find.text(profilePlaceholder), findsNothing);
    });
  });

  testWidgets(
    'a failed session stream: generic ErrorBanner, retry resubscribes',
    (tester) async {
      final id = _FailingSessions();
      await pumpApp(tester, id: id, location: '/me', retry: (_, _) => null);
      await tester.pumpAndSettle();
      expect(find.byType(ErrorBanner), findsOneWidget);
      expect(find.text(genericError), findsOneWidget);
      expect(id.listens, 1);

      id.fail = false;
      await tester.tap(find.text(retry));
      await tester.pumpAndSettle();
      expect(id.listens, 2);
      expect(find.text(guestInvite), findsOneWidget);
    },
  );

  group('the preferences show in every state', () {
    for (final session in <Session>[
      const SessionRestoring(),
      const GuestSession(),
      const SignedInSession(userId: 'u1', profile: ProfileLoading()),
      const SignedInSession(userId: 'u1', profile: ProfileNone()),
      const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
      const SignedInSession(
        userId: 'u1',
        profile: ProfileFailed(IdError.unknown),
      ),
    ]) {
      testWidgets('$session', (tester) async {
        await pumpApp(tester, id: FakeIdRepository(session), location: '/me');
        await tester.pump();
        expect(find.text('Язык'), findsOneWidget);
        expect(find.text('Тема'), findsOneWidget);
        for (final option in [
          'Қазақша',
          'Русский',
          'English',
          'Как в системе',
          'Светлая',
          'Тёмная',
        ]) {
          expect(find.text(option), findsOneWidget, reason: option);
        }
      });
    }
  });
}
