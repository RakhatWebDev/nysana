import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_club/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';

import '../../support/app_harness.dart';

FakeIdRepository _signedIn() => FakeIdRepository(
  const SignedInSession(userId: 'u1', profile: ProfileNone()),
);

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f.last);
  await tester.pumpAndSettle();
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

const _at = '2026-12-18T05:00:00Z';

Future<void> _put(
  MemoryTrainingStore store,
  TrainingTable t,
  Map<String, Object?> data,
) => store.writeLocal(
  'u1',
  TrainingRow(table: t, data: {...data, 'client_updated_at': _at}),
);

/// The server's copy of a club competition in the member's trainings.
Future<void> _seedCopy(MemoryTrainingStore store) async {
  await _put(store, TrainingTable.sessions, {
    'id': 's1',
    'started_at': _at,
    'ended_at': _at,
    'place': 'Жебе',
    'origin_comp_id': 'c1',
  });
  await _put(store, TrainingTable.blocks, {
    'id': 'b1',
    'session_id': 's1',
    'position': 1,
    'kind': 'ends',
    'scoring': 'hits',
    'discipline_key': 'jamby',
    'distance_m': 30,
    'arrows_per_end': 5,
    'origin_comp_id': 'c1',
  });
  await _put(store, TrainingTable.ends, {
    'id': 'e1',
    'block_id': 'b1',
    'position': 1,
    'arrows': 5,
    'hits': 4,
    'origin_comp_id': 'c1',
  });
}

Future<void> _wide(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 4000);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('a club competition copy is read-only; stats can be hidden', (
    tester,
  ) async {
    await _wide(tester);
    final store = MemoryTrainingStore();
    await _seedCopy(store);
    await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training/s/s1',
    );
    await tester.pumpAndSettle();
    expect(find.text('Клубное соревнование'), findsOneWidget);
    expect(find.text('Жебе'), findsOneWidget);
    expect(find.byKey(const ValueKey('training-menu')), findsNothing);
    final chip = tester.widget<ActionChip>(
      find.byKey(const ValueKey('training-end-e1')),
    );
    expect(chip.onPressed, isNull);

    // Only a board kept by someone else can be disowned.
    expect(find.byKey(const ValueKey('training-disown')), findsNothing);

    await _tapKey(tester, 'training-stats-hidden');
    final s = (await store.rows('u1', TrainingTable.sessions)).single;
    expect(s.data['stats_hidden'], isTrue);
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const ValueKey('training-stats-hidden')),
          )
          .value,
      isTrue,
    );
  });

  testWidgets('a copy of someone else\'s board: «Это не я»', (tester) async {
    await _wide(tester);
    final store = MemoryTrainingStore();
    await _seedCopy(store);
    await _put(store, TrainingTable.sessions, {
      'id': 's1',
      'started_at': _at,
      'ended_at': _at,
      'origin_comp_id': 'c1',
      'origin_kind': 'board',
    });
    final club = FakeClubRepository();
    final app = await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      club: club,
      location: '/training/s/s1',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-disown');
    expect(club.calls, isEmpty);
    await _tapKey(tester, 'training-disown-ok');
    expect(club.calls, ['disownBoard(c1)']);
    expect(app.location, '/training');
    expect(find.text('Убрано из вашего дневника'), findsOneWidget);
  });

  testWidgets('every member sees the club results: places, table, bracket', (
    tester,
  ) async {
    await _wide(tester);
    final club = FakeClubRepository()
      ..seed(
        name: 'Жебе',
        members: {
          'u1': ('Я', <ClubRole>{}, MemberStatus.active),
          'u2': (
            'Ерлан',
            {ClubRole.head, ClubRole.leader},
            MemberStatus.active,
          ),
        },
      );
    club.seedCompetition(
      'club0',
      ClubCompetition(
        compId: 'c1',
        startedAt: DateTime.utc(2026, 12, 18, 5),
        disciplineKey: 'jamby',
        distanceM: 30,
        bracketSize: 4,
        entries: const [
          ClubCompetitionEntry(
            entryId: 'a',
            name: 'Ерлан',
            guest: false,
            total: 20,
            seed: 1,
          ),
          ClubCompetitionEntry(
            entryId: 'b',
            name: 'Я',
            guest: false,
            total: 18,
            seed: 2,
          ),
          ClubCompetitionEntry(
            entryId: 'c',
            name: 'Асет',
            guest: true,
            total: 9,
          ),
        ],
        matches: const [
          ClubCompetitionMatch(
            round: 1,
            slot: 0,
            entryA: 'a',
            entryB: 'b',
            sumA: 12,
            sumB: 12,
            shootoffWinner: 'b',
          ),
        ],
        places: const [
          (entryId: 'b', place: 1),
          (entryId: 'a', place: 2),
          (entryId: 'c', place: 3),
        ],
      ),
    );
    final app = await pumpApp(
      tester,
      id: _signedIn(),
      club: club,
      location: '/training/club/club0',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('club-comp-new')), findsNothing);
    expect(find.textContaining('Победитель: Я'), findsOneWidget);
    await _tapKey(tester, 'club-result-c1');
    expect(app.location, '/training/club/club0/result/c1');
    expect(find.text('Итоговые места'), findsOneWidget);
    expect(find.text('Асет (гость)'), findsNWidgets(2));
    expect(find.text('Финал'), findsOneWidget);
    expect(find.text('12:12*'), findsOneWidget);
  });

  testWidgets('equal totals in the table follow the final places', (
    tester,
  ) async {
    // Тестовый вечер: Дана (5-е место) и Нурлан (6-е) с равной суммой
    // стояли в таблице наоборот.
    await _wide(tester);
    final club = FakeClubRepository()
      ..seed(
        name: 'Жебе',
        members: {
          'u1': ('Я', <ClubRole>{ClubRole.head}, MemberStatus.active),
        },
      );
    club.seedCompetition(
      'club0',
      ClubCompetition(
        compId: 'c1',
        startedAt: DateTime.utc(2026, 12, 18, 5),
        disciplineKey: 'jamby',
        bracketSize: 4,
        entries: const [
          ClubCompetitionEntry(
            entryId: 'n',
            name: 'Нурлан',
            guest: false,
            total: 17,
          ),
          ClubCompetitionEntry(
            entryId: 'd',
            name: 'Дана',
            guest: false,
            total: 17,
          ),
          ClubCompetitionEntry(
            entryId: 'w',
            name: 'Сауле',
            guest: false,
            total: 22,
            seed: 1,
          ),
        ],
        matches: const [],
        places: const [
          (entryId: 'w', place: 1),
          (entryId: 'd', place: 5),
          (entryId: 'n', place: 6),
        ],
      ),
    );
    await pumpApp(
      tester,
      id: _signedIn(),
      club: club,
      location: '/training/club/club0/result/c1',
    );
    await tester.pumpAndSettle();
    double y(String id) =>
        tester.getTopLeft(find.byKey(ValueKey('result-row-$id'))).dy;
    expect(y('w'), lessThan(y('d')));
    expect(y('d'), lessThan(y('n')));
  });
}
