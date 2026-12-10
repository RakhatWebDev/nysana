import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/profile/claim_screen.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

import '../../support/app_harness.dart';

const _adult = ClaimPreview(
  personId: 'p7',
  nysanaNoText: 'KZ-10007',
  displayName: 'Тестов Арман',
  isMinor: false,
  status: ClaimCodeStatus.available,
);
const _child = ClaimPreview(
  personId: 'k1',
  nysanaNoText: 'KZ-10008',
  displayName: 'Тестова Дана',
  isMinor: true,
  status: ClaimCodeStatus.available,
);

const _noProfile = SignedInSession(userId: 'u1', profile: ProfileNone());

void main() {
  testWidgets('a guest signs in first; the code waits through it', (
    tester,
  ) async {
    final id = FakeIdRepository();
    final app = await pumpApp(tester, id: id, location: '/c/ABCDE-FGHJK');
    await tester.pumpAndSettle();
    expect(find.textContaining('Это код с вашей карточки'), findsOneWidget);
    expect(app.prefs.getString(pendingClaimCodeKey), 'ABCDEFGHJK');
  });

  testWidgets('back to the waiting code after a sign-in that left the page', (
    tester,
  ) async {
    final profile = FakeProfileRepository()..claimCodes['ABCDEFGHJK'] = _adult;
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(_noProfile),
      profile: profile,
      saved: {pendingClaimCodeKey: 'ABCDEFGHJK'},
    );
    await tester.pumpAndSettle();
    expect(app.location, '/c/ABCDEFGHJK');
    expect(find.text('KZ-10007'), findsOneWidget);
    expect(app.prefs.getString(pendingClaimCodeKey), isNull);
  });

  testWidgets('the archer takes the profile', (tester) async {
    final id = FakeIdRepository(_noProfile);
    final profile = FakeProfileRepository()..claimCodes['ABCDEFGHJK'] = _adult;
    final app = await pumpApp(
      tester,
      id: id,
      profile: profile,
      location: '/c/abcde-fghjk',
    );
    await tester.pumpAndSettle();
    expect(find.text('KZ-10007'), findsOneWidget);
    expect(find.text('Тестов Арман'), findsOneWidget);
    await tester.tap(find.text('Да, это я — забрать профиль'));
    await tester.pumpAndSettle();
    expect(profile.calls, contains('claimWithCode(ABCDEFGHJK, self)'));
    expect(id.calls, contains('refresh'));
    expect(app.location, '/me');
  });

  testWidgets('a parent takes a child profile as a ward', (tester) async {
    final profile = FakeProfileRepository()..claimCodes['MNPQRSTUVW'] = _child;
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(_noProfile),
      profile: profile,
      location: '/c/MNPQRSTUVW',
    );
    await tester.pumpAndSettle();
    expect(find.text('Детский профиль'), findsOneWidget);
    expect(find.text('Да, это я — забрать профиль'), findsNothing);
    await tester.tap(find.text('Я родитель'));
    await tester.pumpAndSettle();
    expect(profile.calls, contains('claimWithCode(MNPQRSTUVW, parent)'));
    expect(app.location, '/me/person/k1');
  });

  testWidgets('a refusal is shown in words', (tester) async {
    final profile = FakeProfileRepository()
      ..claimCodes['ABCDEFGHJK'] = _adult
      ..onClaimWithCode = (_, _) async =>
          const RegistryFailed(RegistryError.claimCodeUsed);
    await pumpApp(
      tester,
      id: FakeIdRepository(_noProfile),
      profile: profile,
      location: '/c/ABCDEFGHJK',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Да, это я — забрать профиль'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Этот код уже использован'), findsOneWidget);
  });

  testWidgets('an unknown code', (tester) async {
    await pumpApp(
      tester,
      id: FakeIdRepository(_noProfile),
      location: '/c/ZZZZZZZZZZ',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Этот код не подходит'), findsOneWidget);
  });

  testWidgets('an account with its own profile is told about duplicates', (
    tester,
  ) async {
    final profile = FakeProfileRepository()..claimCodes['ABCDEFGHJK'] = _adult;
    await pumpApp(
      tester,
      id: FakeIdRepository(
        const SignedInSession(
          userId: 'u1',
          profile: ProfileLoaded(
            Profile(
              personId: 'own',
              nysanaNo: 10001,
              names: PersonNames(
                base: NameForm(familyName: 'Тестов', givenName: 'Бек'),
              ),
            ),
          ),
        ),
      ),
      profile: profile,
      location: '/c/ABCDEFGHJK',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('это дубль'), findsOneWidget);
    expect(find.text('Да, это я — забрать профиль'), findsNothing);
  });
}
