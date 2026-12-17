import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/operator_types.dart';
import 'package:nysana_admin/shared/config.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

import '../support/fake_operator_repository.dart';
import '../support/harness.dart';

void main() {
  testWidgets('a guest sees the sign-in panel', (tester) async {
    await pumpAdmin(tester, id: FakeIdRepository());
    expect(find.text('Вход оператора'), findsOneWidget);
    expect(find.byType(IdSignInPanel), findsOneWidget);
    expect(find.text('Заявки'), findsNothing);
  });

  testWidgets('an unconfigured build says so instead of the panel', (
    tester,
  ) async {
    await pumpAdmin(tester, id: FakeIdRepository(), config: const AppConfig());
    expect(find.text('Эта сборка не подключена к серверу.'), findsOneWidget);
    expect(find.byType(IdSignInPanel), findsNothing);
  });

  testWidgets('while the profile loads nothing is decided', (tester) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(
        const SignedInSession(userId: 'u', profile: ProfileLoading()),
      ),
      settle: false,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      find.text('Этот аккаунт — не администратор платформы'),
      findsNothing,
    );
  });

  testWidgets('a signed-in non-operator is refused and can sign out', (
    tester,
  ) async {
    final id = FakeIdRepository(
      const SignedInSession(
        userId: 'u',
        email: 'someone@example.kz',
        profile: ProfileNone(),
      ),
    );
    final ops = FakeOperatorRepository();
    await pumpAdmin(tester, id: id, operator: ops);
    expect(
      find.text('Этот аккаунт — не администратор платформы'),
      findsOneWidget,
    );
    expect(ops.calls, isEmpty, reason: 'no operator call for a non-operator');
    await tester.tap(find.text('Выйти'));
    await tester.pumpAndSettle();
    expect(id.calls, contains('signOut'));
  });

  testWidgets('an operator lands on the waiting requests with a count', (
    tester,
  ) async {
    final ops = FakeOperatorRepository(
      requests: {RequestStatus.pending: fixtureRequests()},
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
    );
    expect(find.text('Заявки'), findsOneWidget);
    expect(find.text('От aigerim@example.kz'), findsOneWidget);
    expect(find.text('KZ-13458 · Тестова Айгерим'), findsOneWidget);
    expect(find.textContaining('coach@example.kz — тренер'), findsOneWidget);
    expect(ops.calls, contains('requests(pending, ru)'));
    // The rail badge.
    final badge = tester.widget<Badge>(find.byType(Badge).first);
    expect(badge.isLabelVisible, isTrue);
    expect((badge.label! as Text).data, '1');
  });

  testWidgets('a session that ends returns to sign-in', (tester) async {
    final id = FakeIdRepository(operatorSession);
    await pumpAdmin(tester, id: id);
    id.session = const GuestSession();
    await tester.pumpAndSettle();
    expect(find.byType(IdSignInPanel), findsOneWidget);
  });
}
