import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../support/app_harness.dart';
import '../../support/strings.dart';

const _title = 'Найдём вас в реестре';
const _noProfile = SignedInSession(userId: 'u1', profile: ProfileNone());

const _profile = Profile(
  personId: 'p9',
  nysanaNo: 10042,
  names: PersonNames(
    base: NameForm(familyName: 'Тестов', givenName: 'Айдар'),
  ),
);

const _ownerless = PersonCandidate(
  personId: 'p7',
  nysanaNoText: 'KZ-10007',
  displayName: 'Тестов Айдар',
  birthYear: 1990,
  country: 'KZ',
  hasOwner: false,
);
const _owned = PersonCandidate(
  personId: 'p8',
  nysanaNoText: 'KZ-10008',
  displayName: 'Тестов Айдар Серікұлы',
  birthYear: 1990,
  country: 'KZ',
  hasOwner: true,
);

Finder _field(String label) => find.widgetWithText(TextField, label);

Future<void> _search(
  WidgetTester tester, {
  String family = 'Тестов',
  String given = 'Айдар',
  String year = '1990',
}) async {
  await tester.enterText(_field('Фамилия'), family);
  await tester.enterText(_field('Имя'), given);
  await tester.enterText(_field('Год рождения'), year);
  await tester.tap(find.text('Найти'));
  await tester.pumpAndSettle();
}

Future<void> _fillRegistration(
  WidgetTester tester, {
  String birthDate = '05.03.1990',
}) async {
  await tester.enterText(_field('Дата рождения'), birthDate);
  await tester.tap(find.text('Мужской'));
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('sign-in → the registry', () {
    testWidgets('an email sign-in without a profile goes on to /me/find', (
      tester,
    ) async {
      final id = FakeIdRepository();
      id.onVerifyEmailCode = (_, _) async {
        id.session = _noProfile;
        return const IdResult.ok();
      };
      final app = await pumpApp(tester, id: id, location: '/me');
      await tester.pumpAndSettle();
      await tester.tap(find.text(signInButton));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'a@example.kz');
      await tester.tap(find.text(signInEmailSend));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '123456');
      await tester.tap(find.text('Войти'));
      await tester.pumpAndSettle();

      expect(id.calls, [
        'sendEmailCode(a@example.kz)',
        'verifyEmailCode(a@example.kz, 123456)',
      ]);
      expect(app.location, '/me/find');
      expect(find.text(_title), findsOneWidget);

      // Back leads to Profile, which offers the same step.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(app.location, '/me');
      expect(find.text(profileNoneInvite), findsOneWidget);
    });

    testWidgets('a person with a profile goes to Profile', (tester) async {
      final id = FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
      );
      final app = await pumpApp(tester, id: id, location: '/sign-in');
      await tester.pumpAndSettle();
      expect(app.location, '/me');
    });

    testWidgets('waits while the profile is read', (tester) async {
      final id = FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileLoading()),
      );
      final app = await pumpApp(tester, id: id, location: '/sign-in');
      await tester.pumpAndSettle();
      expect(app.location, '/sign-in');
      id.session = const SignedInSession(userId: 'u1', profile: ProfileNone());
      await tester.pumpAndSettle();
      expect(app.location, '/me/find');
    });

    testWidgets('Profile «Найти себя» opens the search', (tester) async {
      final app = await pumpApp(
        tester,
        id: FakeIdRepository(_noProfile),
        location: '/me',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Найти себя'));
      await tester.pumpAndSettle();
      expect(app.location, '/me/find');
    });

    testWidgets('a pending request shows in Profile', (tester) async {
      final id = FakeIdRepository(
        SignedInSession(
          userId: 'u1',
          profile: ProfileNone(
            pendingClaim: PendingClaim(
              id: 'r1',
              personId: 'p7',
              createdAt: DateTime.utc(2026, 12, 9),
            ),
          ),
        ),
      );
      await pumpApp(tester, id: id, location: '/me');
      await tester.pumpAndSettle();
      expect(find.text(profileClaimPending), findsOneWidget);
      expect(find.text('Найти себя'), findsNothing);
    });
  });

  group('«Это я»', () {
    testWidgets('asks for an ownerless record; an owned one has no button', (
      tester,
    ) async {
      final id = FakeIdRepository(_noProfile);
      final registry = FakeRegistryRepository()
        ..onFindCandidates = (_, _) async =>
            const RegistryOk([_ownerless, _owned]);
      await pumpApp(tester, id: id, registry: registry, location: '/me/find');
      await tester.pumpAndSettle();
      await _search(tester);

      expect(registry.calls, [
        'setLocale(ru)',
        'findCandidates({"ru":{"family_name":"Тестов","given_name":"Айдар"}}, '
            '1990)',
      ]);
      expect(find.text('Кто-то из них — вы?'), findsOneWidget);
      expect(find.text('KZ-10007 · 1990 · Казахстан'), findsOneWidget);
      expect(find.text('Уже привязан к аккаунту'), findsOneWidget);
      expect(find.text('Это я'), findsOneWidget);

      await tester.tap(find.text('Это я'));
      await tester.pumpAndSettle();
      expect(find.text('Запросить этот профиль?'), findsOneWidget);
      await tester.tap(find.text('Отправить заявку'));
      await tester.pumpAndSettle();

      expect(registry.calls.last, 'requestProfile(p7)');
      expect(id.calls, ['refresh']);
      expect(find.text('Заявка отправлена'), findsOneWidget);
    });

    testWidgets('a cancelled confirmation sends nothing', (tester) async {
      final registry = FakeRegistryRepository()
        ..onFindCandidates = (_, _) async => const RegistryOk([_ownerless]);
      await pumpApp(
        tester,
        id: FakeIdRepository(_noProfile),
        registry: registry,
        location: '/me/find',
      );
      await tester.pumpAndSettle();
      await _search(tester);
      await tester.tap(find.text('Это я'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(registry.calls.where((c) => c.startsWith('request')), isEmpty);
      expect(find.text('Кто-то из них — вы?'), findsOneWidget);
    });

    testWidgets('a request already pending shows its message', (tester) async {
      final registry = FakeRegistryRepository()
        ..onFindCandidates = ((_, _) async => const RegistryOk([_ownerless]))
        ..onRequestProfile = ((_, _) async =>
            const RegistryFailed(RegistryError.requestPending));
      await pumpApp(
        tester,
        id: FakeIdRepository(_noProfile),
        registry: registry,
        location: '/me/find',
      );
      await tester.pumpAndSettle();
      await _search(tester);
      await tester.tap(find.text('Это я'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Отправить заявку'));
      await tester.pumpAndSettle();
      expect(
        find.text('Заявка на этот профиль уже отправлена.'),
        findsOneWidget,
      );
      expect(find.text('Заявка отправлена'), findsNothing);
    });
  });

  group('«Меня здесь нет»', () {
    testWidgets('registers after the candidates and shows the number', (
      tester,
    ) async {
      final id = FakeIdRepository(_noProfile);
      final registry = FakeRegistryRepository()
        ..onFindCandidates = (_, _) async => const RegistryOk([_owned]);
      late (DateTime, PersonSex, String) sent;
      registry.onRegisterSelf = (names, birthDate, sex, country, _) async {
        sent = (birthDate, sex, country);
        return const RegistryOk(
          Registered(personId: 'p9', nysanaNo: 10042, nysanaNoText: 'KZ-10042'),
        );
      };
      final app = await pumpApp(
        tester,
        id: id,
        registry: registry,
        location: '/me/find',
      );
      await tester.pumpAndSettle();
      await _search(tester);
      await _tapVisible(tester, find.text('Меня здесь нет'));

      // The names carry over; the patronymic is asked now.
      expect(find.text('Тестов'), findsOneWidget);
      await tester.enterText(_field('Отчество (необязательно)'), 'Серікұлы');
      await _fillRegistration(tester);
      await _tapVisible(tester, find.text('Получить Nysana ID'));

      expect(registry.calls.last, 'registerSelf(confirmNew: true)');
      expect(sent, (DateTime(1990, 3, 5), PersonSex.male, 'KZ'));
      expect(id.calls, ['refresh']);
      expect(find.text('Ваш номер Nysana ID'), findsOneWidget);
      expect(find.text('KZ-10042'), findsOneWidget);

      // The number stays on screen when the profile arrives.
      id.session = const SignedInSession(
        userId: 'u1',
        profile: ProfileLoaded(_profile),
      );
      await tester.pumpAndSettle();
      expect(find.text('KZ-10042'), findsOneWidget);

      await tester.tap(find.text('В профиль'));
      await tester.pumpAndSettle();
      expect(app.location, '/me');
    });

    testWidgets('no candidates: the server may still find some first', (
      tester,
    ) async {
      final registry = FakeRegistryRepository();
      registry.onRegisterSelf = (_, _, _, _, confirmNew) async => confirmNew
          ? const RegistryOk(
              Registered(
                personId: 'p9',
                nysanaNo: 10042,
                nysanaNoText: 'KZ-10042',
              ),
            )
          : const RegistryOk(CandidatesFound([_ownerless]));
      await pumpApp(
        tester,
        id: FakeIdRepository(_noProfile),
        registry: registry,
        location: '/me/find',
      );
      await tester.pumpAndSettle();
      await _search(tester);
      expect(
        find.text('Похожих записей нет. Создайте свой профиль.'),
        findsOneWidget,
      );
      await _tapVisible(tester, find.text('Создать профиль'));
      await _fillRegistration(tester);
      await _tapVisible(tester, find.text('Получить Nysana ID'));

      expect(registry.calls.last, 'registerSelf(confirmNew: false)');
      expect(
        find.text(
          'Мы нашли похожие записи. Проверьте их, прежде чем создавать новый '
          'профиль.',
        ),
        findsOneWidget,
      );
      expect(find.text('Это я'), findsOneWidget);

      await _tapVisible(tester, find.text('Меня здесь нет'));
      await _tapVisible(tester, find.text('Получить Nysana ID'));
      expect(registry.calls.last, 'registerSelf(confirmNew: true)');
      expect(find.text('KZ-10042'), findsOneWidget);
    });

    testWidgets('a child is told to ask a parent; nothing is sent', (
      tester,
    ) async {
      final registry = FakeRegistryRepository();
      await pumpApp(
        tester,
        id: FakeIdRepository(_noProfile),
        registry: registry,
        location: '/me/find',
      );
      await tester.pumpAndSettle();
      final year = DateTime.now().year - 10;
      await _search(tester, year: '$year');
      await _tapVisible(tester, find.text('Создать профиль'));
      await _fillRegistration(tester, birthDate: '01.01.$year');
      await _tapVisible(tester, find.text('Получить Nysana ID'));
      expect(registry.calls.where((c) => c.startsWith('register')), isEmpty);
      expect(
        find.textContaining('Профиль ребёнка создаёт родитель'),
        findsOneWidget,
      );
    });

    testWidgets('a bad date and no sex are field errors', (tester) async {
      final registry = FakeRegistryRepository();
      await pumpApp(
        tester,
        id: FakeIdRepository(_noProfile),
        registry: registry,
        location: '/me/find',
      );
      await tester.pumpAndSettle();
      await _search(tester);
      await _tapVisible(tester, find.text('Создать профиль'));
      await tester.enterText(_field('Дата рождения'), '31.02.1990');
      await _tapVisible(tester, find.text('Получить Nysana ID'));
      expect(registry.calls.where((c) => c.startsWith('register')), isEmpty);
      expect(find.text('Введите дату в виде ДД.ММ.ГГГГ'), findsOneWidget);
      expect(find.text('Выберите пол'), findsOneWidget);
    });
  });

  group('states', () {
    testWidgets('empty names and a bad year are not sent', (tester) async {
      final registry = FakeRegistryRepository();
      await pumpApp(
        tester,
        id: FakeIdRepository(_noProfile),
        registry: registry,
        location: '/me/find',
      );
      await tester.pumpAndSettle();
      await _search(tester, family: ' ', given: '', year: '199');
      expect(registry.calls, isEmpty);
      expect(find.text('Заполните поле'), findsNWidgets(2));
      expect(find.text('Введите год четырьмя цифрами'), findsOneWidget);
    });

    testWidgets('no connection: a banner whose «Повторить» searches again', (
      tester,
    ) async {
      var fail = true;
      final registry = FakeRegistryRepository()
        ..onFindCandidates = (_, _) async => fail
            ? const RegistryFailed(RegistryError.network)
            : const RegistryOk([_ownerless]);
      await pumpApp(
        tester,
        id: FakeIdRepository(_noProfile),
        registry: registry,
        location: '/me/find',
      );
      await tester.pumpAndSettle();
      await _search(tester);
      expect(find.byType(ErrorBanner), findsOneWidget);
      expect(find.text(networkError), findsOneWidget);

      fail = false;
      await tester.tap(find.text(retry));
      await tester.pumpAndSettle();
      expect(find.byType(ErrorBanner), findsNothing);
      expect(find.text('Это я'), findsOneWidget);
    });

    testWidgets('a failed registration keeps the form for a retry', (
      tester,
    ) async {
      var fail = true;
      final registry = FakeRegistryRepository()
        ..onRegisterSelf = (_, _, _, _, _) async => fail
            ? const RegistryFailed(RegistryError.network)
            : const RegistryOk(
                Registered(
                  personId: 'p9',
                  nysanaNo: 10042,
                  nysanaNoText: 'KZ-10042',
                ),
              );
      await pumpApp(
        tester,
        id: FakeIdRepository(_noProfile),
        registry: registry,
        location: '/me/find',
      );
      await tester.pumpAndSettle();
      await _search(tester);
      await _tapVisible(tester, find.text('Создать профиль'));
      await _fillRegistration(tester);
      await _tapVisible(tester, find.text('Получить Nysana ID'));
      expect(find.text(networkError), findsOneWidget);
      expect(find.text('Получить Nysana ID'), findsOneWidget);

      fail = false;
      await _tapVisible(tester, find.text(retry));
      expect(find.text('KZ-10042'), findsOneWidget);
    });

    testWidgets('a guest is invited to sign in', (tester) async {
      await pumpApp(tester, id: FakeIdRepository(), location: '/me/find');
      await tester.pumpAndSettle();
      expect(find.text(guestInvite), findsOneWidget);
    });

    testWidgets('a person with a profile is sent to it', (tester) async {
      final app = await pumpApp(
        tester,
        id: FakeIdRepository(
          const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
        ),
        location: '/me/find',
      );
      await tester.pumpAndSettle();
      expect(find.text('У вас уже есть профиль Nysana ID'), findsOneWidget);
      await tester.tap(find.text('В профиль'));
      await tester.pumpAndSettle();
      expect(app.location, '/me');
    });

    testWidgets('kk: the kk name form', (tester) async {
      final registry = FakeRegistryRepository();
      await pumpApp(
        tester,
        id: FakeIdRepository(_noProfile),
        registry: registry,
        location: '/me/find',
        saved: {'nysana.language': 'kk'},
      );
      await tester.pumpAndSettle();
      await tester.enterText(_field('Тегі'), 'Тестов');
      await tester.enterText(_field('Аты'), 'Айдар');
      await tester.enterText(_field('Туған жылы'), '1990');
      await tester.tap(find.text('Іздеу'));
      await tester.pumpAndSettle();
      expect(registry.calls, [
        'setLocale(kk)',
        'findCandidates({"kk":{"family_name":"Тестов","given_name":"Айдар"}}, '
            '1990)',
      ]);
    });
  });
}
