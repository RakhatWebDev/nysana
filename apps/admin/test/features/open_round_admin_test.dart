import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/open_round_repository.dart';
import 'package:nysana_id/testing.dart';

import '../support/fake_open_round_admin.dart';
import '../support/harness.dart';

void main() {
  testWidgets('the operator adds a season; overlapping ones are refused', (
    tester,
  ) async {
    final repo = FakeOpenRoundAdminRepository();
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      openRound: repo,
      location: '/pilot?tab=seasons',
    );
    expect(find.text('Сезонов пока нет'), findsOneWidget);

    Future<void> add(String name, String from, String to) async {
      await tester.tap(find.byKey(const ValueKey('season-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('season-name')), name);
      await tester.enterText(find.byKey(const ValueKey('season-starts')), from);
      await tester.enterText(find.byKey(const ValueKey('season-ends')), to);
      await tester.enterText(find.byKey(const ValueKey('season-best')), '8');
      await tester.tap(find.byKey(const ValueKey('season-save')));
      await tester.pumpAndSettle();
    }

    await add('Сезон 2027', '2027-01-10', '2027-11-30');
    expect(find.text('Сезон 2027'), findsOneWidget);
    expect((await repo.seasons()).single.bestWeeks, 8);

    await add('Ещё', '2027-05-01', '2027-12-31');
    expect(find.text('Сезон пересекается с другим'), findsOneWidget);
    expect(await repo.seasons(), hasLength(1));
  });

  testWidgets('the week: counted or why not; the operator removes a result', (
    tester,
  ) async {
    final repo = FakeOpenRoundAdminRepository(
      attempts: const [
        OpenRoundAttempt(
          compId: 'b1',
          userId: 'u1',
          hits: 22,
          attempt: 1,
          counted: true,
          name: 'Азамат',
          club: 'Жебе',
          sex: 'm',
        ),
        OpenRoundAttempt(
          compId: 'b2',
          userId: 'u2',
          hits: 25,
          attempt: 1,
          counted: false,
          name: 'Сая',
          club: 'Жебе',
          sex: 'f',
          reason: 'few_witnesses',
        ),
      ],
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      openRound: repo,
      location: '/pilot?tab=openRound',
    );
    expect(find.textContaining('22 из 25 · муж. · В зачёте'), findsOneWidget);
    expect(
      find.textContaining('25 из 25 · жен. · Меньше трёх свидетелей'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('or-toggle-b1-u1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('or-exclude-reason')),
      'жалоба клуба',
    );
    await tester.tap(find.byKey(const ValueKey('or-exclude-confirm')));
    await tester.pumpAndSettle();
    expect(repo.excluded, {('b1', 'u1'): 'жалоба клуба'});
    expect(
      find.textContaining('Снят оператором · жалоба клуба'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('or-toggle-b1-u1')));
    await tester.pumpAndSettle();
    expect(repo.excluded, isEmpty);
  });
}
