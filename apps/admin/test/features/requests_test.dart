import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/data/operator_types.dart';
import 'package:nysana_id/testing.dart';

import '../support/fake_operator_repository.dart';
import '../support/harness.dart';

void main() {
  late FakeOperatorRepository ops;
  late String requestId;

  setUp(() {
    final requests = fixtureRequests();
    requestId = requests.single.id;
    ops = FakeOperatorRepository(requests: {RequestStatus.pending: requests});
  });

  testWidgets('approve asks first, then hands the profile over', (
    tester,
  ) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
    );
    await tester.tap(find.text('Одобрить'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Передать профиль Тестова Айгерим (KZ-13458) аккаунту aigerim@example.kz?',
      ),
      findsOneWidget,
    );
    // The coach still manages it: the switch is offered and on.
    expect(find.text('Закрыть доступ нынешним управляющим'), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Одобрить'),
      ),
    );
    await tester.pumpAndSettle();
    expect(ops.calls, contains('approve($requestId, endManagers: false)'));
    expect(find.text('Заявка одобрена'), findsOneWidget);
  });

  testWidgets('cancelling the approval does nothing', (tester) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
    );
    await tester.tap(find.text('Одобрить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(ops.calls.where((c) => c.startsWith('approve')), isEmpty);
  });

  testWidgets('reject sends the reason', (tester) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
    );
    await tester.tap(find.text('Отклонить'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  нет документов ');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Отклонить'),
      ),
    );
    await tester.pumpAndSettle();
    expect(ops.calls, contains('reject($requestId, reason: нет документов)'));
    expect(find.text('Заявка отклонена'), findsOneWidget);
  });

  testWidgets('a server refusal is shown in words and the list is re-read', (
    tester,
  ) async {
    ops.commandResult = const OpFailed(OpError.requestNotPending);
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
    );
    final readsBefore = ops.calls.where((c) => c.startsWith('requests')).length;
    await tester.tap(find.text('Одобрить'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Одобрить'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Эту заявку уже разобрали.'), findsOneWidget);
    expect(
      ops.calls.where((c) => c.startsWith('requests')).length,
      greaterThan(readsBefore),
    );
  });

  testWidgets('a failed read shows the error with Retry', (tester) async {
    ops.readError = OpError.network;
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
    );
    expect(
      find.text('Нет связи с сервером. Попробуйте ещё раз.'),
      findsOneWidget,
    );
  });

  testWidgets('the status switch shows resolved requests', (tester) async {
    final router = await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
    );
    await tester.tap(find.text('Одобрены'));
    await tester.pumpAndSettle();
    expect(router.state.uri.toString(), '/requests?status=approved');
    expect(ops.calls, contains('requests(approved, ru)'));
    expect(find.text('Здесь пока пусто'), findsOneWidget);
  });
}
