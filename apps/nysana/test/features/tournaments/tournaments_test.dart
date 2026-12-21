import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../support/app_harness.dart';
import '../../support/strings.dart';

const _profile = Profile(
  personId: 'p1',
  nysanaNo: 10001,
  names: PersonNames(
    base: NameForm(familyName: 'Сапаров', givenName: 'Арман'),
  ),
);

FakeIdRepository _athlete() => FakeIdRepository(
  const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
);

const _name = 'Кубок Алтын Орда — демо';
const _slug = 'altyn-orda-demo';

void main() {
  testWidgets('a guest sees the tournament list and opens a tournament', (
    tester,
  ) async {
    final repo = FakeCompetitionsRepository(tournaments: [sampleTournament()]);
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: repo,
      location: '/tournaments',
    );
    await tester.pumpAndSettle();
    expect(find.text('Сейчас идут'), findsOneWidget);
    expect(find.text('Мои турниры'), findsNothing);
    expect(find.text(_name), findsOneWidget);
    expect(find.text('Идёт'), findsOneWidget);

    await tester.tap(find.text(_name));
    await tester.pumpAndSettle();
    expect(app.location, '/tournaments/$_slug');
    // Two programmes; the first is chosen; its bracket has started, so the
    // page opens on it, at the round being shot.
    expect(find.text('Пута · Мужчины'), findsOneWidget);
    expect(find.text('Қалқан · Мужчины'), findsOneWidget);
    expect(find.textContaining('8 участников'), findsOneWidget);
    expect(find.textContaining('Дистанция: 30 м'), findsOneWidget);
    expect(find.text('Финал'), findsOneWidget);
    expect(find.text('Сейчас раунд 2'), findsOneWidget);
    expect(find.text('Вы участвуете в этом турнире'), findsNothing);

    // Semifinal: the shoot-off is explained.
    await tester.tap(find.text('Полуфинал'));
    await tester.pumpAndSettle();
    expect(find.text('в перестрелке'), findsOneWidget);

    // The 1/4 final shows a hidden name by its bib.
    await tester.tap(find.text('1/4 финала'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Участник № 15'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(BracketView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Участник № 15'), findsOneWidget);

    // Qualification, by place.
    await tester.tap(find.text('Квалификация'));
    await tester.pumpAndSettle();
    expect(find.text('Ахметов Нурлан'), findsOneWidget);
    expect(find.text('300'), findsOneWidget);

    // The other programme: qualification only, no bracket yet. Back to
    // the top of the page first (the bracket scroll moved the header away).
    await tester.drag(find.byType(TabBarView), const Offset(0, 800));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Қалқан · Мужчины'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сетка'));
    await tester.pumpAndSettle();
    expect(find.text('Сетка ещё не составлена'), findsOneWidget);
  });

  testWidgets('an athlete sees their tournament first and themselves in it', (
    tester,
  ) async {
    final repo = FakeCompetitionsRepository(
      tournaments: [sampleTournament()],
      own: sampleOwnEntries,
    );
    final app = await pumpApp(
      tester,
      id: _athlete(),
      competitions: repo,
      location: '/tournaments',
    );
    await tester.pumpAndSettle();
    expect(find.text('Мои турниры'), findsOneWidget);
    expect(find.text('Сейчас идут'), findsNothing);

    await tester.tap(find.text(_name));
    await tester.pumpAndSettle();
    expect(find.text('Вы участвуете в этом турнире'), findsOneWidget);
    expect(
      find.text('Пута · Мужчины: Сейчас стреляете: Финал'),
      findsOneWidget,
    );
    expect(
      find.text('Қалқан · Мужчины: Квалификация: 2 место из 4'),
      findsOneWidget,
    );

    await tester.tap(find.text('Мои результаты'));
    await tester.pumpAndSettle();
    expect(app.location, '/tournaments/$_slug/me');
    expect(find.text('Я в турнире'), findsOneWidget);
    expect(find.text('Сейчас стреляете: Финал'), findsOneWidget);
    expect(find.text('Квалификация: 2 место из 8'), findsOneWidget);
    expect(find.text('1/4 финала'), findsOneWidget);
    expect(find.text('против Жанов Ален'), findsOneWidget);
    expect(find.text('13 : 10 · по очкам'), findsOneWidget);
    expect(find.text('12 : 12 · в перестрелке'), findsOneWidget);
    expect(find.text('Победа'), findsNWidgets(2));
    expect(find.text('293'), findsOneWidget); // qualification total
    expect(find.text('2 / 0'), findsOneWidget); // matches won / lost
  });

  testWidgets('after the tournament the athlete sees their place', (
    tester,
  ) async {
    final repo = FakeCompetitionsRepository(
      tournaments: [sampleTournament(finished: true)],
      own: sampleOwnEntries,
    );
    await pumpApp(
      tester,
      id: _athlete(),
      competitions: repo,
      location: '/tournaments/$_slug/me',
    );
    await tester.pumpAndSettle();
    expect(find.text('2 место'), findsOneWidget);
    expect(find.text('Поражение'), findsOneWidget);
    expect(find.text('5 : 6 · по очкам'), findsOneWidget);
    expect(find.textContaining('каждые 30 секунд'), findsNothing);
  });

  testWidgets('a prize won in the draw shows on «Я в турнире»', (tester) async {
    final data = sampleTournament(finished: true);
    final repo = FakeCompetitionsRepository(
      tournaments: [data],
      own: sampleOwnEntries,
      prizesOf: {
        '': [
          OwnPrize(
            tournamentId: data.tournament.id,
            prize: 'Кепка',
            drawnAt: DateTime.utc(2027, 1, 29, 7),
          ),
          OwnPrize(
            tournamentId: 'other',
            prize: 'Колчан',
            drawnAt: DateTime.utc(2027, 1, 29, 8),
          ),
        ],
      },
    );
    await pumpApp(
      tester,
      id: _athlete(),
      competitions: repo,
      location: '/tournaments/$_slug/me',
    );
    await tester.pumpAndSettle();
    expect(find.text('Вы выиграли в розыгрыше: Кепка'), findsOneWidget);
    expect(find.textContaining('Колчан'), findsNothing);
  });

  testWidgets('the tournament page opens on the results once there are '
      'places', (tester) async {
    final repo = FakeCompetitionsRepository(
      tournaments: [sampleTournament(finished: true)],
    );
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: repo,
      location: '/tournaments/$_slug',
    );
    await tester.pumpAndSettle();
    expect(find.text('Завершён'), findsOneWidget);
    expect(find.byType(FinalPlacesList), findsOneWidget);
    expect(find.text('Ахметов Нурлан'), findsOneWidget);
  });

  testWidgets('a live tournament reads its results again every 30 s', (
    tester,
  ) async {
    final repo = FakeCompetitionsRepository(tournaments: [sampleTournament()]);
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: repo,
      location: '/tournaments/$_slug',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('каждые 30 секунд'), findsOneWidget);
    final before = repo.reads;
    // The final ends while the page is open.
    repo.data[_slug] = sampleTournament(finished: true);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(repo.reads, before + 1);
    expect(find.text('Завершён'), findsOneWidget);
  });

  testWidgets('a hidden tournament tab stops polling', (tester) async {
    final repo = FakeCompetitionsRepository(tournaments: [sampleTournament()]);
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: repo,
      location: '/tournaments/$_slug',
    );
    await tester.pumpAndSettle();
    app.router.go('/');
    await tester.pumpAndSettle();
    final before = repo.reads;
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(repo.reads, before);
    app.router.go('/tournaments/$_slug');
    await tester.pumpAndSettle();
    final visible = repo.reads;
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(repo.reads, greaterThan(visible));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a guest on «me» is asked to sign in', (tester) async {
    final repo = FakeCompetitionsRepository(tournaments: [sampleTournament()]);
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: repo,
      location: '/tournaments/$_slug/me',
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Войдите, чтобы видеть своё место, соперников и статистику'),
      findsOneWidget,
    );
    expect(find.text(signInButton), findsOneWidget);
  });

  testWidgets('someone not entered is told so', (tester) async {
    final repo = FakeCompetitionsRepository(tournaments: [sampleTournament()]);
    await pumpApp(
      tester,
      id: _athlete(),
      competitions: repo,
      location: '/tournaments/$_slug/me',
    );
    await tester.pumpAndSettle();
    expect(find.text('Вас нет среди участников этого турнира'), findsOneWidget);
  });

  testWidgets('an unknown tournament', (tester) async {
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      location: '/tournaments/nope',
    );
    await tester.pumpAndSettle();
    expect(find.text('Турнир не найден'), findsOneWidget);
  });

  testWidgets('a failed list read offers a retry', (tester) async {
    final repo = FakeCompetitionsRepository(tournaments: [sampleTournament()])
      ..error = const CompetitionsException(CompetitionsError.network);
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: repo,
      location: '/tournaments',
      retry: (_, _) => null,
    );
    await tester.pumpAndSettle();
    expect(find.byType(ErrorBanner), findsOneWidget);
    repo.error = null;
    await tester.tap(find.text(retry));
    await tester.pumpAndSettle();
    expect(find.text(_name), findsOneWidget);
  });
}
