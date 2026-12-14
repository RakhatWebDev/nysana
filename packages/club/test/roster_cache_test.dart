import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_club/nysana_club.dart';

final class _Memory implements KeyValue {
  final Map<String, String> data = {};
  @override
  String? get(String key) => data[key];
  @override
  Future<void> set(String key, String value) async => data[key] = value;
}

void main() {
  test('a saved roster comes back as it was', () async {
    final store = _Memory();
    final cache = RosterCache(store);
    await cache.save('c1', const [
      ClubMember(
        userId: 'u1',
        nysanaNo: 'KZ-10001',
        displayName: 'Арман',
        nameHidden: false,
        roles: {ClubRole.leader},
        status: MemberStatus.active,
      ),
    ]);
    final back = cache.load('c1')!;
    expect(back.single.userId, 'u1');
    expect(back.single.roles, {ClubRole.leader});
    expect(back.single.label, 'Арман');
  });

  test('an unknown club or a broken value is null', () async {
    final store = _Memory()..data['nysana.club.roster.c2'] = '{broken';
    final cache = RosterCache(store);
    expect(cache.load('c1'), isNull);
    expect(cache.load('c2'), isNull);
  });
}
