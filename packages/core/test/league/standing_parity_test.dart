@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

/// Приёмка лиги (платформа §5.2): эталоны archers_league_kz
/// (test/fixtures/standings_cases.json, копия без изменений) проходят на
/// новом ядре без расхождений. Лиги старого приложения — отдельные
/// программы: таблица считается внутри каждой.
void main() {
  final cases =
      (jsonDecode(
                File(
                  'test/fixtures/league_standings_cases.json',
                ).readAsStringSync(),
              )
              as List)
          .cast<Map<String, Object?>>();

  test('the fixture has the five reference cases', () {
    expect(cases, hasLength(5));
  });

  for (final c in cases) {
    test('archers_league_kz: ${c['name']}', () {
      final leagues = (c['leagues']! as Map).cast<String, String>();
      final matches = [
        for (final m in (c['matches']! as List)) (m as Map<String, Object?>),
      ];
      final byLeague = <String, List<String>>{};
      leagues.forEach((id, l) => byLeague.putIfAbsent(l, () => []).add(id));

      final got = <Map<String, Object?>>[];
      for (final ids in byLeague.values) {
        final inputs = [
          for (final (i, m) in matches.indexed)
            if (ids.contains(m['p1']) && ids.contains(m['p2']))
              LeagueMatchInput(
                matchId: 'm$i',
                entry1: m['p1']! as String,
                entry2: m['p2']! as String,
                ends: [
                  for (final r in (m['rounds']! as List))
                    ((r as List)[0] as int, r[1] as int),
                ],
                completed: m['isFinished'] == true,
              ),
        ];
        for (final r in leagueStanding(entries: ids, matches: inputs)) {
          got.add({
            'athleteId': r.entryId,
            'place': r.place,
            'points': r.points,
            'jps': r.sets,
            'tos': r.hits,
            'wins': r.wins,
            'draws': r.draws,
            'losses': r.losses,
          });
        }
      }
      final expected = (c['expected']! as List).cast<Map<String, Object?>>();
      expect(
        {for (final r in got) r['athleteId']: r},
        {for (final r in expected) r['athleteId']: r},
      );
    });
  }
}
