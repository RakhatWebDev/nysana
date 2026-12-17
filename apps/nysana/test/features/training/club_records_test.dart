import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/training/club/club_records.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_club/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

import '../../support/app_harness.dart';

const _profile = Profile(
  personId: 'p1',
  nysanaNo: 10001,
  names: PersonNames(
    base: NameForm(familyName: 'Ахметов', givenName: 'Арман'),
  ),
);

void main() {
  testWidgets('a member sees the club records, the holder\'s badge and the '
      'history', (tester) async {
    final club = FakeClubRepository();
    final id = club.seed(
      name: 'Жебе',
      members: {
        'u1': ('Я', {ClubRole.head, ClubRole.leader}, MemberStatus.active),
        'u2': ('Дана', <ClubRole>{}, MemberStatus.active),
      },
    );
    final set = ClubRecordLine(
      userId: 'u2',
      displayName: 'Дана',
      total: 22,
      at: DateTime(2026, 12, 15, 18),
    );
    final records = FakeClubRecordsRepository({
      id: [
        ClubRecord(
          targetKey: 'jamby',
          women: true,
          total: 22,
          max: 25,
          holders: [set],
          history: [set],
        ),
      ],
    });
    await pumpApp(
      tester,
      id: FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
      ),
      club: club,
      location: '/training/club/$id',
      overrides: [clubRecordsRepositoryProvider.overrideWithValue(records)],
    );
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('club-record-jamby-f'));
    await tester.ensureVisible(tile);
    expect(find.text('Рекорды клуба'), findsOneWidget);
    expect(find.text('Жамбы · 30 м · Женщины'), findsOneWidget);
    expect(find.text('22 из 25'), findsOneWidget);
    expect(find.byKey(const ValueKey('club-record-badge-u2')), findsOneWidget);
    expect(find.byKey(const ValueKey('club-record-badge-u1')), findsNothing);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('История рекорда'), findsOneWidget);
  });

  testWidgets('no club records yet', (tester) async {
    final club = FakeClubRepository();
    final id = club.seed(
      name: 'Жебе',
      members: {
        'u1': ('Я', {ClubRole.head, ClubRole.leader}, MemberStatus.active),
      },
    );
    await pumpApp(
      tester,
      id: FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
      ),
      club: club,
      location: '/training/club/$id',
      overrides: [
        clubRecordsRepositoryProvider.overrideWithValue(
          FakeClubRecordsRepository(),
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('club-records-empty')), findsOneWidget);
  });
}
