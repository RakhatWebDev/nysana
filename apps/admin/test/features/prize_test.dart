import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/data/prize_repository.dart';
import 'package:nysana_admin/data/setup_types.dart';
import 'package:nysana_id/testing.dart';

import '../support/fake_operator_repository.dart';
import '../support/fake_setup_repository.dart';
import '../support/harness.dart';

final class _FakePrizes implements PrizeRepository {
  _FakePrizes({this.eligible = 2});

  int eligible;
  final drawn = <PrizeDraw>[];
  final calls = <String>[];

  @override
  Future<OpResult<PrizePool>> pool(
    String tournamentId, {
    String? competitionId,
  }) async {
    calls.add('pool $tournamentId $competitionId');
    return OpOk(PrizePool(eligible: eligible, participants: 5, owned: 3));
  }

  @override
  Future<OpResult<List<PrizeDraw>>> draws(
    String tournamentId, {
    required String languageCode,
  }) async => OpOk(List.of(drawn));

  @override
  Future<OpResult<PrizeDraw>> draw(
    String tournamentId,
    String prize, {
    String? competitionId,
    required String languageCode,
  }) async {
    calls.add('draw $prize');
    if (eligible == 0) return const OpFailed(OpError.prizePoolEmpty);
    eligible--;
    final d = PrizeDraw(
      id: 'd${drawn.length + 1}',
      prize: prize,
      name: 'Сапаров Арман',
      nysanaNo: 'KZ-10010',
      region: const {'ru': 'Атырау'},
      pool: eligible + 1,
      handed: true,
      drawnAt: DateTime(2027, 1, 29, 12, 5),
    );
    drawn.insert(0, d);
    return OpOk(d);
  }

  @override
  Future<OpResult<void>> notHanded(String drawId) async {
    calls.add('not handed $drawId');
    final i = drawn.indexWhere((d) => d.id == drawId);
    final d = drawn[i];
    drawn[i] = PrizeDraw(
      id: d.id,
      prize: d.prize,
      name: d.name,
      nysanaNo: d.nysanaNo,
      region: d.region,
      pool: d.pool,
      handed: false,
      drawnAt: d.drawnAt,
    );
    return const OpOk(null);
  }
}

FakeSetupRepository _setup() => FakeSetupRepository(
  initial: TournamentSetup(
    tournament: SetupTournament(
      id: 't1',
      slug: 'altyn-orda-demo',
      names: const {'ru': 'Кубок Алтын Орда — демо'},
      startsOn: DateTime(2027, 1, 28),
      endsOn: DateTime(2027, 1, 30),
      venue: 'Атырау',
      timezone: 'Asia/Almaty',
      visibility: 'public',
      status: 'running',
    ),
    programs: const [],
    staff: const [],
  ),
);

Future<void> _open(WidgetTester tester, PrizeRepository prizes) async {
  await pumpAdmin(
    tester,
    id: FakeIdRepository(operatorSession),
    operator: FakeOperatorRepository(people: const [], cards: const {}),
    setup: _setup(),
    prizes: prizes,
    location: '/tournaments/t1',
  );
  await tester.ensureVisible(find.text('Розыгрыш'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Розыгрыш'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('draw a prize: the winner on the big screen, then in the list', (
    tester,
  ) async {
    final prizes = _FakePrizes();
    await _open(tester, prizes);
    expect(
      find.text('В барабане: 2. Участников 5, с профилем 3.'),
      findsOneWidget,
    );
    expect(find.text('Ещё ничего не разыграли'), findsOneWidget);

    // No prize name — the button is off.
    final button = find.byKey(const Key('prize-draw'));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('prize-name')), 'Кепка');
    await tester.pump();
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(prizes.calls, contains('draw Кепка'));
    expect(find.byKey(const Key('prize-screen')), findsOneWidget);
    expect(find.text('Сапаров Арман'), findsOneWidget);
    expect(find.text('Атырау'), findsOneWidget);
    await tester.tap(find.byKey(const Key('prize-screen-close')));
    await tester.pumpAndSettle();

    expect(find.text('Кепка · Сапаров Арман'), findsOneWidget);
    expect(
      find.text('В барабане: 1. Участников 5, с профилем 3.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('prize-not-handed-d1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('prize-not-handed-confirm')));
    await tester.pumpAndSettle();
    expect(prizes.calls, contains('not handed d1'));
    expect(find.textContaining('Не вручён'), findsOneWidget);
    expect(find.byKey(const Key('prize-not-handed-d1')), findsNothing);
  });

  testWidgets('an empty drum: the button is off', (tester) async {
    await _open(tester, _FakePrizes(eligible: 0));
    await tester.enterText(find.byKey(const Key('prize-name')), 'Кепка');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('prize-draw')))
          .onPressed,
      isNull,
    );
  });
}
