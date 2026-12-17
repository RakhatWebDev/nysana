import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/operator_types.dart';
import 'package:nysana_id/testing.dart';

import '../support/fake_operator_repository.dart';
import '../support/harness.dart';

void main() {
  testWidgets('tournaments list: switch the major mark', (tester) async {
    final ops = FakeOperatorRepository(people: const [], cards: const {})
      ..tournamentList = [
        OperatorTournament(
          id: 't1',
          slug: 'altyn-orda-atyrau-2026',
          names: const {'ru': 'Алтын Орда — Атырау'},
          startsOn: DateTime(2026, 11, 20),
          status: 'closed',
          isPublic: true,
          major: false,
        ),
      ];
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
      location: '/tournaments',
    );
    expect(find.text('Алтын Орда — Атырау'), findsOneWidget);
    expect(find.textContaining('20.11.2026'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(ops.calls, contains('setTournamentMajor(t1, major: true)'));
    expect(find.text('Турнир отмечен большим'), findsOneWidget);
  });

  testWidgets('tournaments list: the «Кто победит» voting round', (
    tester,
  ) async {
    final ops = FakeOperatorRepository(people: const [], cards: const {})
      ..tournamentList = [
        OperatorTournament(
          id: 't1',
          slug: 'altyn-orda-atyrau-2026',
          names: const {'ru': 'Алтын Орда — Атырау'},
          startsOn: DateTime(2026, 11, 20),
          status: 'closed',
          isPublic: true,
          major: false,
        ),
      ];
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
      location: '/tournaments',
    );
    expect(find.text('Со всех кругов'), findsOneWidget);
    await tester.tap(find.byKey(const Key('vote-round-t1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('С полуфинала').last);
    await tester.pumpAndSettle();
    expect(ops.calls, contains('setVoteFromRound(t1, 2)'));
    expect(find.text('Круг голосования сохранён'), findsOneWidget);
    expect(find.text('С полуфинала'), findsOneWidget);
  });
}
