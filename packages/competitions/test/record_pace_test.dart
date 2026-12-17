import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';

/// Qalqan 7 ends × 9 arrows × 1: the best total is 63.
RecordPace? qalqan(int total, int ends, {int record = 59}) => recordPace(
  total: total,
  endsShot: ends,
  ends: 7,
  arrows: 9,
  arrowMax: 1,
  record: record,
);

CountryRecords records({int total = 59}) => CountryRecords.fromJson({
  'categories': [
    {
      'key': 'qalqan',
      'name': {'ru': 'Қалқан'},
      'max': 63,
    },
  ],
  'records': [
    {'category': 'qalqan', 'sex': 'm', 'total': total},
  ],
});

TournamentData data({
  String? sex = 'm',
  int qualArrows = 9,
  String lifecycle = 'open',
}) => TournamentData(
  tournament: sampleTournament().tournament,
  programs: [
    Program(
      competitionId: 'c',
      disciplineKey: 'qalqan',
      disciplineName: const LocalizedText({'ru': 'Қалқан'}),
      categoryKey: 'men',
      categoryName: const LocalizedText({'ru': 'Мужчины'}),
      sex: sex,
    ),
  ],
  stages: [
    StageInfo(
      id: 'q',
      competitionId: 'c',
      kind: StageKind.qualification,
      seq: 1,
      lifecycle: lifecycle,
    ),
  ],
  entries: const [],
  standings: const [
    StandingRow(stageId: 'q', entryId: 'a', rank: 1, total: 36),
    StandingRow(stageId: 'q', entryId: 'b', rank: 2, total: 30),
    StandingRow(stageId: 'q', entryId: 'c', rank: 3, total: 61),
  ],
  matches: const [],
  finalPlaces: const [],
  loadedAt: DateTime(2027),
  formats: [
    ProgramFormat(
      competitionId: 'c',
      qualEnds: 7,
      qualArrows: qualArrows,
      arrowMax: 1,
    ),
  ],
  endsShot: const {'a': 4, 'b': 4, 'c': 7},
);

void main() {
  group('recordPace', () {
    test('half the ends shot and on pace: needed of what is left', () {
      // 36 after 4 of 7: 36·7 = 252 ≥ 59·4 = 236; 27 left, 24 needed.
      expect(qalqan(36, 4), const RecordChase(record: 59, need: 24, left: 27));
    });

    test('fewer than half the ends: nothing yet', () {
      expect(qalqan(27, 3), isNull);
    });

    test('behind the pace: nothing', () {
      expect(qalqan(30, 4), isNull);
    });

    test('out of reach: nothing', () {
      // 32 after 4 is on a 56 pace only, and 32 + 27 = 59 cannot beat 59.
      expect(qalqan(33, 4, record: 60), isNull);
      expect(qalqan(32, 4, record: 59), isNull);
    });

    test('above the record: new record, even when finished', () {
      expect(qalqan(60, 7), const RecordBeaten(record: 59));
      expect(qalqan(53, 6), const RecordChase(record: 59, need: 7, left: 9));
    });

    test('finished at the record or below: nothing', () {
      expect(qalqan(59, 7), isNull);
      expect(qalqan(58, 7), isNull);
    });

    test('nothing shot: nothing', () {
      expect(qalqan(0, 0), isNull);
    });
  });

  group('recordPaces', () {
    test('the paces of a standard programme against its record', () {
      final p = recordPaces(data(), 'c', records());
      expect(p.keys, unorderedEquals(['a', 'c']));
      expect(p['a'], const RecordChase(record: 59, need: 24, left: 27));
      expect(p['c'], const RecordBeaten(record: 59));
    });

    test('no sex, no standard round or no record: none', () {
      expect(recordPaces(data(sex: null), 'c', records()), isEmpty);
      expect(recordPaces(data(qualArrows: 5), 'c', records()), isEmpty);
      expect(recordPaces(data(), 'c', CountryRecords.empty), isEmpty);
      expect(
        recordPaces(data(lifecycle: 'certified'), 'c', records()),
        isEmpty,
      );
    });
  });

  testWidgets('the qualification row says how far the record is', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        localizationsDelegates:
            NysanaCompetitionsLocalizations.localizationsDelegates,
        supportedLocales: NysanaCompetitionsLocalizations.supportedLocales,
        home: Scaffold(
          body: QualificationTable(
            lines: [
              for (final s in data().standings) QualificationLine(s, null),
            ],
            recordPaces: recordPaces(data(), 'c', records()),
          ),
        ),
      ),
    );
    expect(find.text('Идёт на рекорд: нужно 24 из 27'), findsOneWidget);
    expect(find.text('Новый рекорд (был 59)'), findsOneWidget);
    expect(find.byKey(const ValueKey('record-pace-b')), findsNothing);
  });
}
