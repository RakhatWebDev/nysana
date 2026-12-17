import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

import '../../support/app_harness.dart';

const _slug = 'altyn-orda-demo';

void main() {
  testWidgets('a tap on a bracket match opens its card; the commentator '
      'mode is a toggle', (tester) async {
    final repo = FakeCompetitionsRepository(
      tournaments: [sampleTournament()],
      previews: {
        'm-f': MatchPreview.fromJson(const {
          'side1': {'trophies': <Object?>[]},
          'side2': {'trophies': <Object?>[]},
          'h2h': {'played': 2, 'won1': 1, 'won2': 1},
        }),
      },
      recordHolders: {
        't-1': const [
          RecordHolderEntry(
            entryId: 'p-2',
            categoryKey: 'puta',
            total: 61,
            max: 63,
          ),
        ],
      },
    );
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: repo,
      location: '/tournaments/$_slug',
    );
    await tester.pumpAndSettle();
    // The bracket opens on the final, being shot.
    await tester.tap(find.byKey(const ValueKey('match-m-f')));
    await tester.pumpAndSettle();
    expect(app.location, '/match/$_slug/m-f');
    expect(find.text('Карточка матча'), findsOneWidget);
    expect(find.text('Пута · Мужчины · Финал'), findsOneWidget);
    expect(find.text('Путь по сетке'), findsNWidgets(2));
    expect(find.text('Лучший результат квалификации'), findsOneWidget);
    expect(find.text('Квалификация: 293, 2 место из 8'), findsOneWidget);
    // p-2 holds the country record: the title by the name, side 1 only.
    expect(find.byKey(const ValueKey('match-record-holder-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('match-record-holder-2')), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Встречались: 2, счёт 1–1'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Встречались: 2, счёт 1–1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('commentator-toggle')));
    await tester.pumpAndSettle();
    expect(app.location, '/match/$_slug/m-f?big=1');
    expect(find.text('Режим комментатора'), findsWidgets);
  });

  testWidgets('an unknown match', (tester) async {
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: FakeCompetitionsRepository(
        tournaments: [sampleTournament()],
      ),
      location: '/match/$_slug/nope',
    );
    await tester.pumpAndSettle();
    expect(find.text('Матч не найден'), findsOneWidget);
  });

  testWidgets('after the tournament the athlete gets «Моё выступление»', (
    tester,
  ) async {
    const profile = Profile(
      personId: 'p1',
      nysanaNo: 10001,
      names: PersonNames(
        base: NameForm(familyName: 'Сапаров', givenName: 'Арман'),
      ),
    );
    await pumpApp(
      tester,
      id: FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileLoaded(profile)),
      ),
      competitions: FakeCompetitionsRepository(
        tournaments: [sampleTournament(finished: true)],
        own: sampleOwnEntries,
      ),
      location: '/tournaments/$_slug/me',
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Моё выступление'), 200);
    expect(find.text('Моё выступление'), findsOneWidget);
    expect(
      find.text(
        'Квалификация 293 из 315, 2-е место. Победы: 1/4 финала, '
        'Полуфинал. Поражение: Финал. Итог — 2-е место.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('story-share')), findsOneWidget);
    // Qalqan is still being shot: no story for it.
    expect(find.byKey(const ValueKey('story-c-qalqan')), findsNothing);
  });
}
