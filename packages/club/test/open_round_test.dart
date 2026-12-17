import 'package:nysana_club/nysana_club.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the week table: rows by sex, my place, why not counted', () async {
    final calls = <(String, Map<String, Object?>)>[];
    final repo = OpenRoundRpcRepository((fn, params) async {
      calls.add((fn, params));
      return {
        'week': '2026-12-14',
        'current_week': '2026-12-14',
        'ends_at': '2026-12-20T19:00:00+00:00',
        'my_sex': 'm',
        'club_shot': true,
        'me': {
          'hits': 22,
          'counted': true,
          'reason': null,
          'sex': 'm',
          'place': 1,
          'of': 3,
        },
        'rows': [
          {
            'sex': 'm',
            'hits': 22,
            'me': true,
            'place': 1,
            'name': 'Азамат',
            'nysana_no': 'KZ-10002',
            'club': 'Жебе',
            'region': 'almaty',
          },
          {'sex': 'f', 'hits': 18, 'me': false, 'place': 1, 'name': null},
        ],
      };
    });
    final w = await repo.week(DateTime.utc(2026, 12, 16));
    expect(calls.single.$1, 'open_round_week');
    expect(calls.single.$2, {'p_week': '2026-12-16'});
    expect(w.week, DateTime.utc(2026, 12, 14));
    expect(w.isCurrent, isTrue);
    expect(w.endsAt, DateTime.utc(2026, 12, 20, 19));
    expect(w.of(OpenRoundSex.men).single.name, 'Азамат');
    expect(w.of(OpenRoundSex.women).single.name, isNull);
    expect((w.mine!.place, w.mine!.of, w.mine!.counted), (1, 3, true));

    final none = OpenRoundWeek.fromJson({
      'week': '2026-12-14',
      'current_week': '2026-12-14',
      'ends_at': '2026-12-20T19:00:00Z',
      'club_shot': false,
      'me': {'hits': 25, 'counted': false, 'reason': 'few_witnesses'},
      'rows': <Object?>[],
    });
    expect(none.mine!.reason, OpenRoundReason.fewWitnesses);
    expect(none.mySex, isNull);
  });

  test('season and cup', () async {
    final repo = OpenRoundRpcRepository(
      (fn, params) async => switch (fn) {
        'open_round_season' => {
          'season': {
            'id': 's1',
            'name': 'Сезон 2027',
            'starts_on': '2027-01-01',
            'ends_on': '2027-11-30',
            'best_weeks': 10,
          },
          'seasons': <Object?>[],
          'rows': [
            {'sex': 'm', 'points': 120, 'weeks': 6, 'me': false, 'place': 1},
          ],
        },
        _ => {
          'month': '2026-12-01',
          'visible': true,
          'regions': 3,
          'rows': [
            {
              'region': 'almaty',
              'place': 1,
              'points': 8,
              'people': 6,
              'top5_avg': 19.4,
            },
          ],
        },
      },
    );
    final s = await repo.season();
    expect(s.season!.bestWeeks, 10);
    expect((s.rows.single.score, s.rows.single.weeks), (120, 6));
    final c = await repo.regionCup();
    expect(c.visible, isTrue);
    expect(c.rows.single.top5Avg, 19.4);
  });

  test('club summary carries the region', () {
    final c = ClubSummary.fromJson({
      'club_id': 'c',
      'name': 'Жебе',
      'city': 'Алматы',
      'roles': ['head'],
      'status': 'active',
      'region': 'almaty',
    });
    expect(c.region, 'almaty');
    expect(kzRegions, hasLength(20));
  });
}
