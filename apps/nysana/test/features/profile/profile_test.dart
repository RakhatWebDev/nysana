// Plan of stage 1, tasks 6–7: one's own profile with its QR code and public
// page switch, editing names without losing other languages, the public
// page /p/KZ-… for a guest, and profiles kept for others.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

import '../../support/app_harness.dart';
import '../../support/strings.dart';

const _names = PersonNames(
  base: NameForm(familyName: 'Тестов', givenName: 'Айдар'),
  kk: NameForm(familyName: 'Тестов', givenName: 'Айдар', patronymic: 'Тестұлы'),
  ru: NameForm(familyName: 'Тестов', givenName: 'Айдар'),
  latin: 'Testov Aidar',
);

Profile _me({bool isPublic = false}) => Profile(
  personId: 'p1',
  nysanaNo: 10001,
  names: _names,
  sex: PersonSex.male,
  country: 'KZ',
  birthDate: DateTime.utc(1990, 5, 1),
  isPublic: isPublic,
);

final _child = Profile(
  personId: 'w1',
  nysanaNo: 10050,
  names: const PersonNames(
    base: NameForm(familyName: 'Тестов', givenName: 'Бала'),
    ru: NameForm(familyName: 'Тестов', givenName: 'Бала'),
  ),
  birthDate: DateTime.utc(DateTime.now().year - 8, 3, 2),
  isMinorProfile: true,
);

const _ward = Ward(
  personId: 'w1',
  nysanaNo: 10050,
  names: PersonNames(
    base: NameForm(familyName: 'Тестов', givenName: 'Бала'),
    ru: NameForm(familyName: 'Тестов', givenName: 'Бала'),
  ),
  isMinor: true,
  relation: WardRelation.parent,
);

SignedInSession _signedIn(Profile p, {List<Ward> wards = const []}) =>
    SignedInSession(userId: 'u1', profile: ProfileLoaded(p), wards: wards);

/// A tall phone-sized window (400 × 1600 logical pixels), so forms fit
/// above the bottom bar without scrolling.
void _tall(WidgetTester tester) {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(1200, 4800);
  addTearDown(tester.view.reset);
}

/// Scrolls [finder] into view, then taps it.
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('own profile (task 6)', () {
    testWidgets('number, names, private birth date; no QR while hidden', (
      tester,
    ) async {
      await pumpApp(
        tester,
        id: FakeIdRepository(_signedIn(_me())),
        location: '/me',
      );
      await tester.pumpAndSettle();
      expect(find.text('KZ-10001'), findsOneWidget);
      expect(find.text('Тестов Айдар'), findsWidgets);
      expect(find.text('Тестов Айдар Тестұлы'), findsOneWidget);
      expect(find.text('Testov Aidar'), findsOneWidget);
      expect(find.text('01.05.1990'), findsOneWidget);
      expect(
        find.text('Не показывается на публичной странице'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('profileQr')), findsNothing);
      expect(find.text('Скопировать ссылку'), findsNothing);
      // v3 RC1: real tournament history (empty here); league and training
      // are links to their sections, not empty placeholders.
      expect(find.text('Здесь появятся ваши турниры и места'), findsOneWidget);
      expect(
        find.text('Здесь появятся ваши туры и место в лиге'),
        findsNothing,
      );
      expect(find.text('Лига'), findsWidgets);
    });

    testWidgets('a public profile shows its QR code and copies the link', (
      tester,
    ) async {
      _tall(tester);
      await pumpApp(
        tester,
        id: FakeIdRepository(_signedIn(_me(isPublic: true))),
        location: '/me',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profileQr')), findsOneWidget);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await _tap(tester, find.text('Скопировать ссылку'));
      expect(copied, 'https://nysana.test/p/KZ-10001');
      expect(find.text('Ссылка скопирована'), findsOneWidget);
    });

    testWidgets('the switch publishes the page and refreshes the session', (
      tester,
    ) async {
      _tall(tester);
      final id = FakeIdRepository(_signedIn(_me()));
      final profiles = FakeProfileRepository();
      id.onRefresh = () async {
        id.session = _signedIn(_me(isPublic: true));
        return const IdResult.ok();
      };
      await pumpApp(tester, id: id, profile: profiles, location: '/me');
      await tester.pumpAndSettle();
      // The first switch; the reminders switch sits in the settings below.
      await _tap(tester, find.byType(Switch).first);
      expect(profiles.calls, ['setPublic(p1, true)']);
      expect(id.calls, ['refresh']);
      expect(find.byKey(const Key('profileQr')), findsOneWidget);
    });

    testWidgets('editing the ru name sends only the ru form', (tester) async {
      _tall(tester);
      final id = FakeIdRepository(_signedIn(_me()));
      final profiles = FakeProfileRepository()..people['p1'] = _me();
      final app = await pumpApp(
        tester,
        id: id,
        profile: profiles,
        location: '/me',
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Изменить'));
      expect(app.location, '/me/person/p1/edit');

      await tester.enterText(find.byKey(const Key('ru-given')), 'Айдос');
      await _tap(tester, find.text('Сохранить'));
      expect(profiles.calls.take(2), [
        'person(p1)',
        'updatePerson(p1, names: {"ru":{"family_name":"Тестов",'
            '"given_name":"Айдос"}})',
      ]);
      expect(id.calls, ['refresh']);
      expect(app.location, '/me');
      expect(find.text('Сохранено'), findsOneWidget);
    });

    testWidgets('a half-filled form and a bad date are not sent', (
      tester,
    ) async {
      _tall(tester);
      final profiles = FakeProfileRepository()..people['p1'] = _me();
      await pumpApp(
        tester,
        id: FakeIdRepository(_signedIn(_me())),
        profile: profiles,
        location: '/me/person/p1/edit',
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('kk-given')), '');
      await tester.enterText(find.byKey(const Key('birthDate')), '31.02.1990');
      await _tap(tester, find.text('Сохранить'));
      expect(find.text('Укажите и фамилию, и имя'), findsOneWidget);
      expect(find.text('Введите дату в виде ДД.ММ.ГГГГ'), findsOneWidget);
      expect(profiles.calls, ['person(p1)']);
    });

    testWidgets('a server error shows its text and keeps the form', (
      tester,
    ) async {
      _tall(tester);
      final profiles = FakeProfileRepository()
        ..people['p1'] = _me()
        ..onUpdatePerson = (_) async =>
            const RegistryFailed(RegistryError.network);
      final app = await pumpApp(
        tester,
        id: FakeIdRepository(_signedIn(_me())),
        profile: profiles,
        location: '/me/person/p1/edit',
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('country')), 'kg');
      await _tap(tester, find.text('Сохранить'));
      expect(profiles.calls.last, 'updatePerson(p1, country: KG)');
      expect(find.text(networkError), findsOneWidget);
      expect(app.location, '/me/person/p1/edit');
    });
  });

  group('public page /p/:no (task 6)', () {
    testWidgets('a guest sees the name, number, country and no birth date', (
      tester,
    ) async {
      _tall(tester);
      await pumpApp(
        tester,
        id: FakeIdRepository(const GuestSession()),
        profile: publicProfiles(),
        location: '/p/KZ-10001',
      );
      await tester.pumpAndSettle();
      expect(find.text('Тестов Айдар'), findsOneWidget);
      expect(find.text('KZ-10001'), findsOneWidget);
      expect(find.text('KZ'), findsOneWidget);
      expect(find.text('Дата рождения'), findsNothing);
      expect(find.byKey(const Key('profileQr')), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      expect(find.text(publicResults), findsOneWidget);
    });

    testWidgets("a child's page has no country", (tester) async {
      _tall(tester);
      final profiles = FakeProfileRepository()
        ..publicPeople[10050] = publicPerson(
          10050,
          ru: 'Тестов Бала',
          country: null,
          isMinor: true,
        );
      await pumpApp(
        tester,
        id: FakeIdRepository(const GuestSession()),
        profile: profiles,
        location: '/p/KZ-10050',
      );
      await tester.pumpAndSettle();
      expect(find.text('Тестов Бала'), findsOneWidget);
      expect(find.text('Страна'), findsNothing);
    });

    testWidgets('a hidden or unknown page reads as not found', (tester) async {
      _tall(tester);
      final profiles = FakeProfileRepository();
      await pumpApp(
        tester,
        id: FakeIdRepository(const GuestSession()),
        profile: profiles,
        location: '/p/KZ-10002',
      );
      await tester.pumpAndSettle();
      expect(find.text(publicNotFound), findsOneWidget);
      expect(profiles.calls, ['publicPerson(10002)']);
    });

    testWidgets('a failed read offers a retry', (tester) async {
      _tall(tester);
      var fail = true;
      final profiles = FakeProfileRepository()
        ..publicPeople[10001] = publicPerson(10001)
        ..onPublicPerson = (n) async => fail
            ? const RegistryFailed(RegistryError.network)
            : RegistryOk(publicPerson(n));
      await pumpApp(
        tester,
        id: FakeIdRepository(const GuestSession()),
        profile: profiles,
        location: '/p/KZ-10001',
      );
      await tester.pumpAndSettle();
      expect(find.text(networkError), findsOneWidget);
      fail = false;
      await tester.tap(find.text(retry));
      await tester.pumpAndSettle();
      expect(find.text('Тестов Айдар'), findsOneWidget);
    });
  });

  group('profiles kept for others (task 7)', () {
    testWidgets('the list shows only the session wards and opens one', (
      tester,
    ) async {
      _tall(tester);
      final profiles = FakeProfileRepository()..people['w1'] = _child;
      final app = await pumpApp(
        tester,
        id: FakeIdRepository(_signedIn(_me(), wards: [_ward])),
        profile: profiles,
        location: '/me/wards',
      );
      await tester.pumpAndSettle();
      expect(find.text('Тестов Бала'), findsOneWidget);
      expect(find.text('KZ-10050 · Родитель'), findsOneWidget);
      expect(find.text('Ребёнок'), findsOneWidget);
      expect(find.text('Передать профиль'), findsOneWidget);

      await _tap(tester, find.text('Тестов Бала'));
      expect(app.location, '/me/person/w1');
      expect(find.text('KZ-10050'), findsOneWidget);
      expect(
        find.textContaining('Страница ребёнка показывает только имя'),
        findsOneWidget,
      );
    });

    testWidgets("a child's birth date is read-only for its manager", (
      tester,
    ) async {
      _tall(tester);
      final profiles = FakeProfileRepository()..people['w1'] = _child;
      await pumpApp(
        tester,
        id: FakeIdRepository(_signedIn(_me(), wards: [_ward])),
        profile: profiles,
        location: '/me/person/w1/edit',
      );
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('birthDate')),
          matching: find.byType(TextField),
        ),
      );
      expect(field.enabled, isFalse);
      expect(
        find.text(
          'Дату рождения ребёнка меняет только администратор платформы',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a child ward shows how to hand over later, no code', (
      tester,
    ) async {
      _tall(tester);
      final profiles = FakeProfileRepository()..people['w1'] = _child;
      await pumpApp(
        tester,
        id: FakeIdRepository(_signedIn(_me(), wards: [_ward])),
        profile: profiles,
        location: '/me/person/w1',
      );
      await tester.pumpAndSettle();
      expect(find.text('Показать код'), findsNothing);
      expect(find.textContaining('нажмёт «Это я»'), findsOneWidget);
    });

    testWidgets('an adult ward: Show the code issues a one-time code', (
      tester,
    ) async {
      _tall(tester);
      final grown = Profile(
        personId: 'w1',
        nysanaNo: 10050,
        names: const PersonNames(
          base: NameForm(familyName: 'Тестов', givenName: 'Бала'),
          ru: NameForm(familyName: 'Тестов', givenName: 'Бала'),
        ),
        birthDate: DateTime.utc(DateTime.now().year - 19, 3, 2),
      );
      final profiles = FakeProfileRepository()..people['w1'] = grown;
      await pumpApp(
        tester,
        id: FakeIdRepository(_signedIn(_me(), wards: [_ward])),
        profile: profiles,
        location: '/me/person/w1',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('уже 18'), findsOneWidget);
      await tester.tap(find.text('Показать код'));
      await tester.pumpAndSettle();
      expect(profiles.calls, contains('issueHandoverCode(w1)'));
      expect(find.text('ABCDE-FGHJK'), findsOneWidget);
      expect(find.text('Показать код'), findsNothing);
    });

    testWidgets("someone else's profile is refused", (tester) async {
      _tall(tester);
      await pumpApp(
        tester,
        id: FakeIdRepository(_signedIn(_me())),
        location: '/me/person/x9',
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Нет прав на это действие. Войдите снова и повторите.'),
        findsOneWidget,
      );
    });

    testWidgets("a child's profile is not sent without the consent mark", (
      tester,
    ) async {
      _tall(tester);
      final id = FakeIdRepository(_signedIn(_me()));
      final profiles = FakeProfileRepository();
      final app = await pumpApp(
        tester,
        id: id,
        profile: profiles,
        location: '/me/wards/new',
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('ru-family')), 'Тестов');
      await tester.enterText(find.byKey(const Key('ru-given')), 'Бала');
      await tester.enterText(
        find.byKey(const Key('birthDate')),
        '02.03.${DateTime.now().year - 8}',
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Создать профиль'));
      expect(
        find.text('Без отметки согласия профиль ребёнка не создаётся'),
        findsOneWidget,
      );
      expect(profiles.calls, isEmpty);

      await _tap(tester, find.byKey(const Key('guardianConsent')));
      await _tap(tester, find.text('Создать профиль'));
      expect(profiles.calls, [
        'createManagedPerson({"ru":{"family_name":"Тестов","given_name":'
            '"Бала"}}, relation: parent, isMinor: false, '
            'guardianConsent: true, confirmNew: false)',
      ]);
      expect(id.calls, ['refresh']);
      expect(app.location, '/me/wards');
      expect(find.text('Профиль создан: KZ-10050'), findsOneWidget);
    });

    testWidgets('similar records come first; «someone else» confirms', (
      tester,
    ) async {
      final profiles = FakeProfileRepository()
        ..onCreateManagedPerson = (confirmNew) async => confirmNew
            ? const RegistryOk(
                Registered(
                  personId: 'w2',
                  nysanaNo: 10051,
                  nysanaNoText: 'KZ-10051',
                ),
              )
            : const RegistryOk(
                CandidatesFound([
                  PersonCandidate(
                    personId: 'x1',
                    nysanaNoText: 'KZ-10007',
                    displayName: 'Тестов Ата',
                    birthYear: 1950,
                    country: 'KZ',
                    hasOwner: false,
                  ),
                ]),
              );
      await pumpApp(
        tester,
        id: FakeIdRepository(_signedIn(_me())),
        profile: profiles,
        location: '/me/wards/new',
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Тренер'));
      await tester.enterText(find.byKey(const Key('ru-family')), 'Тестов');
      await tester.enterText(find.byKey(const Key('ru-given')), 'Ата');
      await tester.enterText(find.byKey(const Key('birthDate')), '01.01.1950');
      await _tap(tester, find.text('Создать профиль'));
      expect(find.text('Похожие профили уже есть'), findsOneWidget);
      expect(find.text('Тестов Ата · KZ-10007 · 1950 · KZ'), findsOneWidget);

      await _tap(tester, find.text('Это другой человек — создать'));
      expect(profiles.calls, hasLength(2));
      expect(profiles.calls.last, contains('relation: coach'));
      expect(profiles.calls.last, contains('guardianConsent: false'));
      expect(profiles.calls.last, contains('confirmNew: true'));
      expect(find.text('Профиль создан: KZ-10051'), findsOneWidget);
    });
  });
}
