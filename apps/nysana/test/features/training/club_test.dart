import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_club/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

import '../../support/app_harness.dart';

const _profile = Profile(
  personId: 'p1',
  nysanaNo: 10001,
  names: PersonNames(
    base: NameForm(familyName: 'Ахметов', givenName: 'Арман'),
  ),
);

FakeIdRepository _withId() => FakeIdRepository(
  const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
);

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f.last);
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('no club: create one, become its head, invite by QR and code', (
    tester,
  ) async {
    final club = FakeClubRepository();
    final app = await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-club');
    expect(app.location, '/training/club');
    expect(find.text('Вы пока не в клубе'), findsOneWidget);

    await _tapKey(tester, 'club-create');
    await tester.enterText(find.byKey(const ValueKey('club-field-1')), 'Жебе');
    await tester.enterText(
      find.byKey(const ValueKey('club-field-2')),
      'Алматы',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'club-field-ok');
    expect(club.calls, ['create(Жебе)']);
    expect(app.location, startsWith('/training/club/'));
    expect(find.text('Жебе'), findsWidgets);
    expect(find.textContaining('Руководитель'), findsOneWidget);

    await _tapKey(tester, 'club-invite');
    expect(find.byKey(const ValueKey('club-qr')), findsOneWidget);
    expect(find.byKey(const ValueKey('club-code')), findsOneWidget);
  });

  testWidgets('the head accepts a request and gives the leader role', (
    tester,
  ) async {
    final club = FakeClubRepository();
    final id = club.seed(
      name: 'Жебе',
      members: {
        'u1': ('Я', {ClubRole.head, ClubRole.leader}, MemberStatus.active),
        'u2': ('Дана', <ClubRole>{}, MemberStatus.pending),
      },
    );
    await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training/club/$id',
    );
    await tester.pumpAndSettle();
    expect(find.text('Заявки'), findsOneWidget);
    await _tapKey(tester, 'club-accept-u2');
    expect(club.calls, ['decide(u2, true)']);
    expect(find.text('Заявки'), findsNothing);
    await _tapKey(tester, 'club-member-u2');
    await _tapKey(tester, 'club-role-leader');
    expect(club.calls.last, 'setRoles(u2, [leader])');
    expect(find.textContaining('Ведущий'), findsNWidgets(2));
  });

  testWidgets('the head brings back a declined person', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final club = FakeClubRepository();
    final id = club.seed(
      name: 'Жебе',
      members: {
        'u1': ('Я', {ClubRole.head, ClubRole.leader}, MemberStatus.active),
        'u2': ('Дана', <ClubRole>{}, MemberStatus.pending),
      },
    );
    await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training/club/$id',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('club-removed')), findsNothing);
    await _tapKey(tester, 'club-decline-u2');
    expect(find.text('Отклонённые и исключённые: 1'), findsOneWidget);
    await _tapKey(tester, 'club-removed');
    await _tapKey(tester, 'club-restore-u2');
    expect(club.calls, ['decide(u2, false)', 'restore(u2)']);
    expect(find.byKey(const ValueKey('club-removed')), findsNothing);
    expect(find.byKey(const ValueKey('club-member-u2')), findsOneWidget);
  });

  testWidgets('a plain member sees no invite and no requests, and can leave', (
    tester,
  ) async {
    final club = FakeClubRepository();
    final id = club.seed(
      name: 'Жебе',
      members: {
        'u0': ('Тренер', {ClubRole.head}, MemberStatus.active),
        'u1': ('Я', <ClubRole>{}, MemberStatus.active),
        'u3': ('Ержан', <ClubRole>{}, MemberStatus.pending),
      },
    );
    // A tall phone: «Выйти из клуба» sits under the coach section.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final app = await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training/club/$id',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('club-invite')), findsNothing);
    expect(find.text('Ержан'), findsNothing);
    await _tapKey(tester, 'club-leave');
    expect(club.calls, ['leave($id)']);
    expect(app.location, '/training/club');
  });

  testWidgets('joining by link: the club name, the consent, the request', (
    tester,
  ) async {
    final club = FakeClubRepository();
    club.seed(name: 'Жебе', code: 'ABC234');
    await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/club/join/abc234',
    );
    await tester.pumpAndSettle();
    expect(find.text('Жебе'), findsOneWidget);
    expect(find.textContaining('увидят ваше имя'), findsOneWidget);
    await _tapKey(tester, 'club-join-send');
    expect(club.calls, ['join(ABC234)']);
    expect(find.byKey(const ValueKey('club-join-sent')), findsOneWidget);
  });

  testWidgets('an unknown code says so', (tester) async {
    await pumpApp(
      tester,
      id: _withId(),
      club: FakeClubRepository(),
      location: '/club/join/ZZZZZZ',
    );
    await tester.pumpAndSettle();
    expect(find.text('Клуб с таким кодом не найден'), findsOneWidget);
  });

  testWidgets('without a Nysana ID the club asks to get one', (tester) async {
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileNone()),
      ),
      location: '/training/club',
    );
    await tester.pumpAndSettle();
    expect(find.text('Для клуба нужен Nysana ID'), findsOneWidget);
    await tester.tap(find.text('Получить Nysana ID'));
    await tester.pumpAndSettle();
    expect(app.location, '/me/find');
  });

  testWidgets('offline: the saved roster with a note', (tester) async {
    final club = FakeClubRepository();
    final id = club.seed(
      name: 'Жебе',
      members: {
        'u1': ('Я', {ClubRole.head}, MemberStatus.active),
        'u2': ('Дана', <ClubRole>{}, MemberStatus.active),
      },
    );
    await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training/club/$id',
    );
    await tester.pumpAndSettle();
    expect(find.text('Дана'), findsOneWidget);

    club.offline = true;
    await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training/club/$id',
      relaunch: true,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('club-offline')), findsOneWidget);
    expect(find.text('Дана'), findsOneWidget);
  });
}
