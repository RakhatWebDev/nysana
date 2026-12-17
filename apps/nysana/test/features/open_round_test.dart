import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_club/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

import '../support/app_harness.dart';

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

FakeClubRepository _club({bool head = false}) => FakeClubRepository()
  ..seed(
    name: 'Жебе',
    members: {
      'u1': (
        'Я',
        head ? {ClubRole.head, ClubRole.leader} : <ClubRole>{},
        MemberStatus.active,
      ),
      'u2': ('Ерлан', {ClubRole.head}, MemberStatus.active),
      'u3': ('Дамир', <ClubRole>{}, MemberStatus.active),
    },
  );

OpenRoundWeek _week({OpenRoundMine? mine, bool clubShot = true}) =>
    OpenRoundWeek(
      week: DateTime.utc(2026, 12, 14),
      currentWeek: DateTime.utc(2026, 12, 14),
      endsAt: DateTime.utc(2026, 12, 20, 19),
      clubShot: clubShot,
      mySex: OpenRoundSex.men,
      mine: mine,
      rows: const [
        OpenRoundRow(
          sex: OpenRoundSex.men,
          place: 1,
          score: 22,
          me: true,
          name: 'Арман Ахметов',
          club: 'Жебе',
          region: 'almaty',
        ),
        OpenRoundRow(
          sex: OpenRoundSex.men,
          place: 2,
          score: 20,
          me: false,
          name: 'Ерлан',
          club: 'Жебе',
        ),
        OpenRoundRow(
          sex: OpenRoundSex.women,
          place: 1,
          score: 18,
          me: false,
          club: 'Жебе',
        ),
      ],
    );

Future<void> _seek(WidgetTester tester, Finder f) async {
  for (final delta in [200.0, -200.0]) {
    if (f.evaluate().isNotEmpty) return;
    try {
      await tester.scrollUntilVisible(
        f,
        delta,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 40,
      );
    } on StateError {
      // Not that way: try the other.
    }
  }
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await _seek(tester, f);
  await Scrollable.ensureVisible(tester.element(f.last), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an open round board: standard format, no extra series, '
      'no bracket', (tester) async {
    final app = await pumpApp(
      tester,
      id: _withId(),
      club: _club(),
      location: '/training/club/club0',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'club-open-round-new');
    expect(app.location, '/training/club/club0/board?open=1');
    expect(find.byKey(const ValueKey('board-open-format')), findsOneWidget);
    expect(find.byKey(const ValueKey('board-target-jamby')), findsNothing);
    expect(find.byKey(const ValueKey('board-ends-minus')), findsNothing);
    await _tapKey(tester, 'board-member-u2');
    await _tapKey(tester, 'board-member-u3');
    await _tapKey(tester, 'board-start');
    expect(app.location, startsWith('/training/board/'));
    expect(find.text('Открытый тур недели'), findsOneWidget);
    expect(find.textContaining('5×5'), findsWidgets);
    expect(find.byKey(const ValueKey('board-more-end')), findsNothing);
    expect(find.byKey(const ValueKey('board-more-round')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('board-menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('board-bracket')), findsNothing);
  });

  testWidgets('home: the open round card with my place', (tester) async {
    final app = await pumpApp(
      tester,
      id: _withId(),
      club: _club(),
      openRound: FakeOpenRoundRepository(
        currentWeek: _week(
          mine: const OpenRoundMine(hits: 22, counted: true, place: 1, of: 3),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('home-open-round'));
    await _seek(tester, card);
    expect(find.textContaining('22 из 25 · 1-е место из 3'), findsOneWidget);
    await _tapKey(tester, 'home-open-round');
    expect(app.location, '/training/open-round');
  });

  testWidgets('home: no result yet, the club has not shot', (tester) async {
    await pumpApp(
      tester,
      id: _withId(),
      club: _club(),
      openRound: FakeOpenRoundRepository(
        currentWeek: _week(clubShot: false),
      ),
    );
    await tester.pumpAndSettle();
    await _seek(tester, find.byKey(const ValueKey('home-open-round')));
    expect(find.textContaining('Твой клуб ещё не стрелял'), findsOneWidget);
  });

  testWidgets('the week table: men and women apart, why not counted, '
      'no season yet', (tester) async {
    await pumpApp(
      tester,
      id: _withId(),
      club: _club(),
      openRound: FakeOpenRoundRepository(
        currentWeek: _week(
          mine: const OpenRoundMine(
            hits: 25,
            counted: false,
            reason: OpenRoundReason.fewWitnesses,
          ),
        ),
      ),
      location: '/training/open-round',
    );
    await tester.pumpAndSettle();
    expect(find.text('25 из 25 · не в зачёте'), findsOneWidget);
    expect(
      find.text('На доске меньше трёх полных результатов членов клуба'),
      findsOneWidget,
    );
    expect(find.text('Арман Ахметов'), findsOneWidget);
    expect(find.text('Участник'), findsNothing);
    // The cup is hidden until clubs from three regions exist.
    expect(find.byKey(const ValueKey('open-round-cup')), findsNothing);
    await tester.tap(find.text('Женщины'));
    await tester.pumpAndSettle();
    expect(find.text('Участник'), findsOneWidget);
    expect(find.text('Арман Ахметов'), findsNothing);
    await tester.tap(find.text('Сезон'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('open-round-no-season')), findsOneWidget);
  });

  testWidgets('the regions cup once three regions take part', (tester) async {
    final app = await pumpApp(
      tester,
      id: _withId(),
      club: _club(),
      openRound: FakeOpenRoundRepository(
        currentWeek: _week(),
        cup: RegionCup(
          month: DateTime.utc(2026, 12),
          visible: true,
          rows: const [
            RegionCupRow(
              region: 'almaty',
              place: 1,
              points: 8,
              people: 6,
              top5Avg: 19.4,
            ),
            RegionCupRow(region: 'astana', place: 2, points: 5, people: 5),
          ],
        ),
      ),
      location: '/training/open-round',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-round-cup')));
    await tester.pumpAndSettle();
    expect(app.location, '/training/open-round/cup');
    expect(find.text('Алматы'), findsOneWidget);
    expect(find.text('19.4'), findsOneWidget);
    expect(find.text('Астана'), findsOneWidget);
  });

  testWidgets('the head sets the club region', (tester) async {
    final rounds = FakeOpenRoundRepository(currentWeek: _week());
    await pumpApp(
      tester,
      id: _withId(),
      club: _club(head: true),
      openRound: rounds,
      location: '/training/club/club0',
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Не указана — нужна для кубка областей'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('club-region')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('club-region-shymkent')));
    await tester.pumpAndSettle();
    expect(rounds.regions, {'club0': 'shymkent'});
  });
}
