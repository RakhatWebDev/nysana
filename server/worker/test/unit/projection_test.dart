import 'package:nysana_worker/src/model.dart';
import 'package:nysana_worker/src/projection.dart';
import 'package:nysana_worker/src/store.dart';
import 'package:test/test.dart';

/// Строка `proj_stage_status`, минимально достаточная для [diffStage] —
/// каждая свёртка несёт ровно одну такую строку (§7, §12), и на ней
/// проверяется только то, что этот файл проверяет напрямую.
Map<String, Object?> _status({
  String stageId = 's1',
  List<String> flags = const [],
  String? error,
  int computedAtSeq = 10,
  int computedAtStageEventNo = 3,
  String coreVersion = 'core-1',
}) => {
  'stage_id': stageId,
  'flags': flags,
  'error': error,
  'computed_at_seq': computedAtSeq,
  'computed_at_stage_event_no': computedAtStageEventNo,
  'core_version': coreVersion,
};

const _cursor = Cursor('100', 5);
const _tournamentId = 't1';

StageWrite _diff(ProjectionSet next, ProjectionSet current) =>
    diffStage(next, current, tournamentId: _tournamentId, cursor: _cursor);

void main() {
  group('diffStage: proj_stage_status always upserts, never diffs', () {
    test('carries stage_id/tournament_id/cursor/flags/error through to the '
        'StageWrite even when nothing else changed', () {
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [
            _status(flags: ['tie_unresolved:tb:1'], error: null),
          ],
        },
      );

      final w = _diff(next, next);

      expect(w.stageId, 's1');
      expect(w.tournamentId, _tournamentId);
      expect(w.cursor, _cursor);
      expect(w.flags, ['tie_unresolved:tb:1']);
      expect(w.error, isNull);
      expect(w.computedAtSeq, 10);
      expect(w.computedAtStageEventNo, 3);
      expect(w.coreVersion, 'core-1');
    });

    test('an error ProjectionSet still produces a StageWrite (only '
        'proj_stage_status is present, no other table is touched)', () {
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_standing': [
            {'stage_id': 's1', 'entry_id': 'e1', 'computed_at_seq': 9},
          ],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status(error: 'boom')],
        },
      );

      final w = _diff(next, current);

      expect(w.error, 'boom');
      expect(w.upserts, isEmpty);
      expect(w.deletes, isEmpty);
    });

    test('rejects a next set without exactly one proj_stage_status row', () {
      expect(
        () => _diff(const ProjectionSet(), const ProjectionSet()),
        throwsArgumentError,
      );
    });
  });

  group('diffStage: absent table key vs empty list', () {
    test('a table missing from next is left alone: no delete, even though '
        'current has rows for it', () {
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_standing': [
            {'stage_id': 's1', 'entry_id': 'e1', 'computed_at_seq': 9},
          ],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
        },
      );

      final w = _diff(next, current);

      expect(w.upserts.containsKey('proj_standing'), isFalse);
      expect(w.deletes.containsKey('proj_standing'), isFalse);
    });

    test('an empty list in next deletes every row current has for that '
        'table', () {
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_standing': [
            {'stage_id': 's1', 'entry_id': 'e1', 'computed_at_seq': 9},
            {'stage_id': 's1', 'entry_id': 'e2', 'computed_at_seq': 9},
          ],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_standing': const <Map<String, Object?>>[],
        },
      );

      final w = _diff(next, current);

      expect(w.upserts.containsKey('proj_standing'), isFalse);
      expect(
        w.deletes['proj_standing'],
        unorderedEquals([
          {'stage_id': 's1', 'entry_id': 'e1'},
          {'stage_id': 's1', 'entry_id': 'e2'},
        ]),
      );
    });
  });

  group('diffStage: row-level diff', () {
    test('a byte-for-byte unchanged row is not written', () {
      final row = {
        'stage_id': 's1',
        'entry_id': 'e1',
        'rank': 1,
        'total': 30,
        'tiebreak': {'total': 30},
        'tie_group': null,
        'qualified': true,
        'seed': 1,
        'computed_at_seq': 10,
        'core_version': 'core-1',
      };
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_standing': [row],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          // Свежая карта с теми же значениями, но собранная заново — не тот
          // же объект, что в current: диф должен сравнивать поля, не identity.
          'proj_standing': [Map<String, Object?>.of(row)],
        },
      );

      final w = _diff(next, current);

      expect(w.upserts, isEmpty);
      expect(w.deletes, isEmpty);
    });

    test('a changed field makes the row an upsert; an untouched sibling row '
        'in the same table is skipped', () {
      final unchanged = {
        'stage_id': 's1',
        'entry_id': 'e1',
        'rank': 1,
        'total': 30,
        'computed_at_seq': 10,
        'core_version': 'core-1',
      };
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_standing': [
            unchanged,
            {...unchanged, 'entry_id': 'e2', 'rank': 2, 'total': 25},
          ],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_standing': [
            Map<String, Object?>.of(unchanged),
            {...unchanged, 'entry_id': 'e2', 'rank': 2, 'total': 26},
          ],
        },
      );

      final w = _diff(next, current);

      expect(w.upserts['proj_standing'], hasLength(1));
      expect(w.upserts['proj_standing']!.single['entry_id'], 'e2');
      expect(w.upserts['proj_standing']!.single['total'], 26);
      expect(w.deletes, isEmpty);
    });

    test('a row with a new key (not present in current at all) is an '
        'upsert', () {
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_standing': const <Map<String, Object?>>[],
        },
      );
      final row = {
        'stage_id': 's1',
        'entry_id': 'e1',
        'rank': 1,
        'total': 30,
        'computed_at_seq': 10,
        'core_version': 'core-1',
      };
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_standing': [row],
        },
      );

      final w = _diff(next, current);

      expect(w.upserts['proj_standing'], [row]);
      expect(w.deletes, isEmpty);
    });

    test('jsonb fields compare canonically: key order and map identity do '
        'not matter, only the value', () {
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_unit_score': [
            {
              'unit_id': 'u1',
              'side': 1,
              'arrows': [10, 9, 8],
              'total': 27,
              'flags': [
                {'code': 'a', 'ref': 'x'},
              ],
              'computed_at_seq': 10,
              'core_version': 'core-1',
            },
          ],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_unit_score': [
            {
              // Тот же набор значений в другом порядке ключей карты.
              'core_version': 'core-1',
              'computed_at_seq': 10,
              'flags': [
                {'ref': 'x', 'code': 'a'},
              ],
              'total': 27,
              'arrows': [10, 9, 8],
              'side': 1,
              'unit_id': 'u1',
            },
          ],
        },
      );

      final w = _diff(next, current);

      expect(w.upserts, isEmpty);
      expect(w.deletes, isEmpty);
    });

    test('a genuinely different jsonb value (not just re-ordered) is an '
        'upsert', () {
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_unit_score': [
            {
              'unit_id': 'u1',
              'side': 1,
              'arrows': [10, 9, 8],
              'total': 27,
              'flags': const <Object?>[],
              'computed_at_seq': 10,
              'core_version': 'core-1',
            },
          ],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_unit_score': [
            {
              'unit_id': 'u1',
              'side': 1,
              'arrows': [10, 9, 9],
              'total': 28,
              'flags': const <Object?>[],
              'computed_at_seq': 10,
              'core_version': 'core-1',
            },
          ],
        },
      );

      final w = _diff(next, current);

      expect(w.upserts['proj_unit_score'], hasLength(1));
      expect(w.deletes, isEmpty);
    });

    test('a multi-column key (proj_bracket_slot) matches and deletes by the '
        'full key, not a single column', () {
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_bracket_slot': [
            {
              'stage_id': 's1',
              'kind': 'main',
              'round': 1,
              'position': 1,
              'entry_id': 'e1',
              'source': 'seed:1',
              'conflict': false,
              'computed_at_seq': 10,
              'core_version': 'core-1',
            },
            {
              'stage_id': 's1',
              'kind': 'main',
              'round': 1,
              'position': 2,
              'entry_id': 'e2',
              'source': 'seed:2',
              'conflict': false,
              'computed_at_seq': 10,
              'core_version': 'core-1',
            },
          ],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_bracket_slot': [
            {
              'stage_id': 's1',
              'kind': 'main',
              'round': 1,
              'position': 1,
              'entry_id': 'e1',
              'source': 'seed:1',
              'conflict': false,
              'computed_at_seq': 10,
              'core_version': 'core-1',
            },
          ],
        },
      );

      final w = _diff(next, current);

      expect(w.upserts, isEmpty);
      expect(w.deletes['proj_bracket_slot'], [
        {'stage_id': 's1', 'kind': 'main', 'round': 1, 'position': 2},
      ]);
    });
  });

  group('diffStage: unknown table', () {
    test('throws when next carries a table without a known primary key', () {
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status()],
          'proj_nonsense': [
            {'x': 1},
          ],
        },
      );

      expect(() => _diff(next, const ProjectionSet()), throwsArgumentError);
    });
  });
}
