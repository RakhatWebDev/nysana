import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/operator_types.dart';

import '../support/harness.dart';

void main() {
  test('a queue row from the server parses', () {
    final r = fixtureRequests().single;
    expect(r.kind, RequestKind.claimProfile);
    expect(r.status, RequestStatus.pending);
    expect(r.note, 'Это мой профиль');
    expect(r.requesterEmail, 'aigerim@example.kz');
    expect(r.requesterHasProfile, isFalse);
    expect(r.person.nysanaNo, 'KZ-13458');
    expect(r.person.displayName, 'Тестова Айгерим');
    expect(r.person.birthYear, 1995);
    expect(r.person.owned, isFalse);
    expect(r.managers.single.email, 'coach@example.kz');
    expect(r.managers.single.relation, ManagerRelation.coach);
    expect(r.managers.single.isActive, isTrue);
    expect(r.otherPerson, isNull);
    expect(r.resolvedAt, isNull);
  });

  test('a person card from the server parses', () {
    final c = fixtureCard();
    expect(c.brief.nysanaNo, 'KZ-13458');
    expect(c.birthDate, DateTime(1995, 3, 4));
    expect(c.sex, 'f');
    expect(c.names, {'kk': 'Тестова Әйгерім', 'ru': 'Тестова Айгерим'});
    expect(c.ownerId, isNull);
    expect(c.managers, hasLength(1));
    expect(c.requests.single.requesterEmail, 'aigerim@example.kz');
    expect(c.mergedIntoPerson, isNull);
    expect(c.mergedFrom, isEmpty);
  });

  test(
    'an unknown status is an error, an unknown relation reads as creator',
    () {
      expect(() => RequestStatus.parse('open'), throwsFormatException);
      expect(ManagerRelation.parse('uncle'), ManagerRelation.creator);
    },
  );
}
