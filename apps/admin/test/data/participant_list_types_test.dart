import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/participant_list_types.dart';

// Fixtures: the answers of the local Supabase stack (migration
// 20261210000200_participant_lists.sql) for one linked and one new person.
Object? _fixture(String name) =>
    jsonDecode(File('test/fixtures/participant_$name.json').readAsStringSync());

void main() {
  test('operator_participant_list parses', () {
    final list = ParticipantList.fromJson(
      _fixture('list')! as Map<String, dynamic>,
    );
    expect(list.title, 'Чемпионат РК 2027');
    expect(list.rows, hasLength(2));
    final linked = list.rows[0];
    expect(linked.created, isFalse);
    expect(linked.consent, ListConsent.granted);
    expect(linked.region, 'Атырау');
    expect(linked.claimCode, matches(RegExp(r'^[A-Z2-9]{5}-[A-Z2-9]{5}$')));
    final child = list.rows[1];
    expect(child.created, isTrue);
    expect(child.person.isMinor, isTrue);
    expect(child.birthYear, 2014);
    expect(child.consent, ListConsent.unknown);
  });

  test('operator_match_participants parses', () {
    final matches = parseMatches(_fixture('match')! as List<dynamic>);
    expect(matches.keys, [2]);
    expect(matches[2]!.single.yearMatch, isTrue);
    expect(matches[2]!.single.person.nysanaNo, startsWith('KZ-'));
  });

  test('operator_participant_lists parses', () {
    final lists = [
      for (final l in _fixture('lists')! as List<dynamic>)
        ParticipantListSummary.fromJson(l as Map<String, dynamic>),
    ];
    expect(lists.single.rows, 2);
    expect(lists.single.claimed, 0);
  });
}
