import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

import '../../support/app_harness.dart';

const _profile = Profile(
  personId: 'p1',
  nysanaNo: 10001,
  names: PersonNames(
    base: NameForm(familyName: 'Сапаров', givenName: 'Арман'),
  ),
);

RecordLine _line(
  int total,
  String family,
  String given,
  DateTime on, {
  RecordKind kind = RecordKind.set,
  DateTime? until,
}) => RecordLine(
  total: total,
  onDate: on,
  until: until,
  kind: kind,
  display: EntryDisplay(familyName: family, givenName: given),
  tournamentSlug: 'altyn-orda-demo',
  tournamentName: const LocalizedText({'ru': 'Алтын Орда'}),
);

CountryRecords _records() {
  final new60 = _line(60, 'Сапаров', 'Арман', DateTime(2026, 9, 11));
  return CountryRecords(
    categories: const [
      RecordCategory(
        key: 'jamby',
        name: LocalizedText({'ru': 'Жамбы'}),
        max: 25,
      ),
      RecordCategory(
        key: 'qalqan',
        name: LocalizedText({'ru': 'Қалқан (казахский)'}),
        max: 63,
      ),
    ],
    records: [
      CountryRecord(
        category: 'qalqan',
        sex: RecordSex.m,
        total: 60,
        holders: [new60],
        history: [
          new60,
          _line(
            59,
            'Ахметов',
            'Нурлан',
            DateTime(2026, 6, 1),
            kind: RecordKind.equal,
            until: DateTime(2026, 9, 11),
          ),
        ],
      ),
    ],
  );
}

void main() {
  testWidgets('a guest opens the country records and a record\'s history', (
    tester,
  ) async {
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: FakeCompetitionsRepository(records: _records()),
      location: '/tournaments',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-records')));
    await tester.pumpAndSettle();
    expect(app.location, '/records');
    expect(find.text('Рекорды Казахстана'), findsOneWidget);
    expect(find.text('Жамбы · из 25'), findsOneWidget);
    expect(find.text('Рекорда пока нет'), findsNWidgets(3));
    expect(find.text('60 из 63'), findsOneWidget);
    expect(find.textContaining('Сапаров Арман'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('record-qalqan-m')));
    await tester.pumpAndSettle();
    expect(find.text('История рекорда'), findsOneWidget);
    expect(find.text('Ахметов Нурлан'), findsOneWidget);
    expect(find.textContaining('повторил рекорд'), findsOneWidget);
    expect(find.textContaining('продержался 102 дня'), findsOneWidget);
  });

  testWidgets('no records yet', (tester) async {
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: FakeCompetitionsRepository(
        records: const CountryRecords(categories: [], records: []),
      ),
      location: '/records',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('records-empty')), findsOneWidget);
  });

  testWidgets('the qualification table marks a record holder', (tester) async {
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: FakeCompetitionsRepository(
        tournaments: [sampleTournament()],
        recordHolders: {
          't-1': const [
            RecordHolderEntry(
              entryId: 'p-2',
              categoryKey: 'puta',
              total: 60,
              max: 63,
            ),
          ],
        },
      ),
      location: '/tournaments/altyn-orda-demo',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Квалификация'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('record-badge-p-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('record-badge-p-1')), findsNothing);
  });

  testWidgets('a record holder sees the title in the profile', (tester) async {
    await pumpApp(
      tester,
      id: FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
      ),
      competitions: FakeCompetitionsRepository(
        titlesOf: {
          '': [
            RecordTitle(
              categoryKey: 'qalqan',
              categoryName: const LocalizedText({'ru': 'Қалқан (казахский)'}),
              sex: RecordSex.m,
              total: 59,
              max: 63,
              onDate: DateTime(2026, 9, 11),
              tournamentSlug: 'altyn-orda-demo',
              tournamentName: const LocalizedText({'ru': 'Алтын Орда'}),
            ),
          ],
        },
      ),
      location: '/me',
    );
    await tester.pumpAndSettle();
    expect(find.text('Рекордсмен Казахстана'), findsOneWidget);
    expect(find.text('Қалқан (казахский), 59 из 63'), findsOneWidget);
  });
}
