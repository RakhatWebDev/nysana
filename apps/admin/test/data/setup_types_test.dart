import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/setup_types.dart';

void main() {
  test('operator_tournament_setup parses (local Supabase answer)', () {
    final json =
        jsonDecode(
              File('test/fixtures/tournament_setup.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final s = TournamentSetup.fromJson(json);
    expect(s.tournament.name('ru'), 'Кубок Алматы 2027');
    expect(s.tournament.status, 'draft');
    expect(s.programs, hasLength(1));
    final p = s.programs.single;
    expect(p.category, SetupCategory.men);
    expect(p.started, isFalse);
    expect(p.entries, hasLength(8));
    expect(p.targetCount, 2);
    expect(p.entries.first.nysanaId, 'KZ-11044');
    expect(p.entries.first.target, 1);
    expect(p.entries.first.position, 'A');
    expect(s.staff.single.role, 'judge');
    expect(s.staff.single.targets, [2]);
    expect(s.staff.single.competitionId, p.competitionId);
  });

  test('an unknown category is an error', () {
    expect(() => SetupCategory.parse('mixed'), throwsFormatException);
  });
}
