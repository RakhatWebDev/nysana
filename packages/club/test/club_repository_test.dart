import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

void main() {
  test('a P0001 code from the server becomes a ClubError', () async {
    final repo = ClubRpcRepository(
      (fn, p) async => throw const PostgrestException(
        message: 'club_not_head',
        code: 'P0001',
      ),
    );
    await expectLater(
      repo.decide('c', 'u', accept: true),
      throwsA(ClubError.notHead),
    );
  });

  test(
    'an error the app calls a network error becomes ClubError.network',
    () async {
      final repo = ClubRpcRepository(
        (fn, p) async => throw StateError('offline'),
        isNetworkError: (e) => e is StateError,
      );
      await expectLater(repo.myClubs(), throwsA(ClubError.network));
    },
  );

  test('roster reads roles, status and a hidden name', () async {
    String? called;
    final repo = ClubRpcRepository((fn, p) async {
      called = '$fn ${p['p_club']}';
      return [
        {
          'user_id': 'u1',
          'nysana_no': 'KZ-10001',
          'display_name': 'Арман Ахметов',
          'name_hidden': false,
          'roles': ['head', 'leader'],
          'status': 'active',
        },
        {
          'user_id': 'u2',
          'nysana_no': 'KZ-10002',
          'display_name': null,
          'name_hidden': true,
          'roles': <String>[],
          'status': 'pending',
        },
      ];
    });
    final roster = await repo.roster('c1');
    expect(called, 'club_roster c1');
    expect(roster.first.roles, {ClubRole.head, ClubRole.leader});
    expect(roster.first.label, 'Арман Ахметов');
    expect(roster.last.status, MemberStatus.pending);
    expect(roster.last.label, 'KZ-10002');
  });

  test('myClubs: a leader can lead, a plain member cannot', () async {
    final repo = ClubRpcRepository(
      (fn, p) async => [
        {
          'club_id': 'c1',
          'name': 'Жебе',
          'city': 'Алматы',
          'join_code': 'ABC234',
          'roles': ['leader'],
          'status': 'active',
        },
        {
          'club_id': 'c2',
          'name': 'Сұңқар',
          'city': 'Астана',
          'roles': ['coach'],
          'status': 'active',
        },
      ],
    );
    final clubs = await repo.myClubs();
    expect(clubs.first.canLead, isTrue);
    expect(clubs.first.joinCode, 'ABC234');
    expect(clubs.last.canLead, isFalse);
  });

  test('preview by an unknown code is null', () async {
    final repo = ClubRpcRepository((fn, p) async => <Object?>[]);
    expect(await repo.preview('ZZZZZZ'), isNull);
  });
}
