import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

import '../../support/app_harness.dart';
import '../../support/strings.dart';

const _profile = Profile(
  personId: 'p7',
  nysanaNo: 10007,
  names: PersonNames(
    base: NameForm(familyName: 'Тестов', givenName: 'Айдар'),
  ),
);

SignedInSession _pending() => SignedInSession(
  userId: 'u1',
  profile: ProfileNone(
    pendingClaim: PendingClaim(
      id: 'r1',
      personId: 'p7',
      createdAt: DateTime.utc(2026, 12, 9),
    ),
  ),
);

void main() {
  testWidgets('a pending request is read again every 30 s and on resume, '
      'until the approval shows the profile', (tester) async {
    final id = FakeIdRepository(_pending());
    await pumpApp(tester, id: id, location: '/me');
    await tester.pumpAndSettle();
    expect(find.text(profileClaimPending), findsOneWidget);
    expect(id.calls, isEmpty);

    await tester.pump(const Duration(seconds: 30));
    expect(id.calls, ['refresh']);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 2));
    expect(id.calls, ['refresh'], reason: 'nothing in the background');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(id.calls, ['refresh', 'refresh']);

    // The administrator approved: the next read brings the profile.
    id.session = const SignedInSession(
      userId: 'u1',
      profile: ProfileLoaded(_profile),
    );
    await tester.pumpAndSettle();
    expect(find.text(profileClaimPending), findsNothing);
    await tester.pump(const Duration(minutes: 2));
    expect(id.calls, ['refresh', 'refresh'], reason: 'stops when approved');
  });
}
