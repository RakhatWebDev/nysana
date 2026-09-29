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

/// [data] с добавленными метаданными свёртки (§7: `computed_at_seq`/
/// `core_version` — одни и те же на каждой строке одного прохода
/// `foldStage`, не на конкретную строку). Реалистичный фикстур для `current`/
/// `next` — на живом рефолде `next`'s `seq` всегда выше, чем то, что уже
/// записано (fix round 1: диф это игнорирует при сравнении, но фикстуры
/// теста должны выглядеть как настоящий рефолд, а не как повторная запись
/// того же прохода).
Map<String, Object?> _row(
  Map<String, Object?> data, {
  required int seq,
  String coreVersion = 'core-1',
}) => {...data, 'computed_at_seq': seq, 'core_version': coreVersion};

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
    test('a row unchanged in everything but fold metadata is not written — '
        'next has a higher computed_at_seq than current, as a live refold '
        'really would', () {
      final data = {
        'stage_id': 's1',
        'entry_id': 'e1',
        'rank': 1,
        'total': 30,
        'tiebreak': {'total': 30},
        'tie_group': null,
        'qualified': true,
        'seed': 1,
      };
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status(computedAtSeq: 10)],
          'proj_standing': [_row(data, seq: 10)],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status(computedAtSeq: 15)],
          // Тот же набор данных, собранный заново для более свежего
          // прохода (выше computed_at_seq/другой core_version) — рефолд, у
          // которого в этой строке ничего по существу не изменилось.
          'proj_standing': [
            _row(Map<String, Object?>.of(data), seq: 15, coreVersion: 'core-2'),
          ],
        },
      );

      final w = _diff(next, current);

      expect(w.upserts, isEmpty);
      expect(w.deletes, isEmpty);
      // Метаданные всей свёртки (не строки) всё равно свежие в StageWrite
      // — их несёт proj_stage_status, который эту метаданную-логику не
      // разделяет (см. группу выше).
      expect(w.computedAtSeq, 15);
    });

    test('a changed field makes the row an upsert with the fresh metadata; an '
        'untouched sibling row in the same table is skipped and keeps its '
        'old metadata in the DB', () {
      final unchangedData = {
        'stage_id': 's1',
        'entry_id': 'e1',
        'rank': 1,
        'total': 30,
      };
      final changedData = {
        'stage_id': 's1',
        'entry_id': 'e2',
        'rank': 2,
        'total': 25,
      };
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status(computedAtSeq: 10)],
          'proj_standing': [
            _row(unchangedData, seq: 10),
            _row(changedData, seq: 10),
          ],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status(computedAtSeq: 15)],
          'proj_standing': [
            _row(Map<String, Object?>.of(unchangedData), seq: 15),
            _row({...changedData, 'total': 26}, seq: 15),
          ],
        },
      );

      final w = _diff(next, current);

      expect(w.upserts['proj_standing'], hasLength(1));
      final upserted = w.upserts['proj_standing']!.single;
      expect(upserted['entry_id'], 'e2');
      expect(upserted['total'], 26);
      // Строка, которая реально меняется, несёт свежие метаданные —
      // только неизменные строки их не получают.
      expect(upserted['computed_at_seq'], 15);
      expect(w.deletes, isEmpty);
    });

    test('a row with a new key (not present in current at all) is an '
        'upsert', () {
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status(computedAtSeq: 10)],
          'proj_standing': const <Map<String, Object?>>[],
        },
      );
      final row = _row({
        'stage_id': 's1',
        'entry_id': 'e1',
        'rank': 1,
        'total': 30,
      }, seq: 15);
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status(computedAtSeq: 15)],
          'proj_standing': [row],
        },
      );

      final w = _diff(next, current);

      expect(w.upserts['proj_standing'], [row]);
      expect(w.deletes, isEmpty);
    });

    test('jsonb fields compare canonically: key order and map identity do not '
        'matter, only the value — a metadata-only refold with a re-ordered '
        'but equal jsonb value is still not written', () {
      final current = ProjectionSet(
        tables: {
          'proj_stage_status': [_status(computedAtSeq: 10)],
          'proj_unit_score': [
            _row({
              'unit_id': 'u1',
              'side': 1,
              'arrows': [10, 9, 8],
              'total': 27,
              'flags': [
                {'code': 'a', 'ref': 'x'},
              ],
            }, seq: 10),
          ],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status(computedAtSeq: 15)],
          'proj_unit_score': [
            _row(
              {
                // Тот же набор значений в другом порядке ключей карты.
                'flags': [
                  {'ref': 'x', 'code': 'a'},
                ],
                'total': 27,
                'arrows': [10, 9, 8],
                'side': 1,
                'unit_id': 'u1',
              },
              seq: 15,
              coreVersion: 'core-2',
            ),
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
          'proj_stage_status': [_status(computedAtSeq: 10)],
          'proj_unit_score': [
            _row({
              'unit_id': 'u1',
              'side': 1,
              'arrows': [10, 9, 8],
              'total': 27,
              'flags': const <Object?>[],
            }, seq: 10),
          ],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status(computedAtSeq: 15)],
          'proj_unit_score': [
            _row({
              'unit_id': 'u1',
              'side': 1,
              'arrows': [10, 9, 9],
              'total': 28,
              'flags': const <Object?>[],
            }, seq: 15),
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
          'proj_stage_status': [_status(computedAtSeq: 10)],
          'proj_bracket_slot': [
            _row({
              'stage_id': 's1',
              'kind': 'main',
              'round': 1,
              'position': 1,
              'entry_id': 'e1',
              'source': 'seed:1',
              'conflict': false,
            }, seq: 10),
            _row({
              'stage_id': 's1',
              'kind': 'main',
              'round': 1,
              'position': 2,
              'entry_id': 'e2',
              'source': 'seed:2',
              'conflict': false,
            }, seq: 10),
          ],
        },
      );
      final next = ProjectionSet(
        tables: {
          'proj_stage_status': [_status(computedAtSeq: 15)],
          'proj_bracket_slot': [
            _row({
              'stage_id': 's1',
              'kind': 'main',
              'round': 1,
              'position': 1,
              'entry_id': 'e1',
              'source': 'seed:1',
              'conflict': false,
            }, seq: 15),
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

  group('diffStage: metadata-only refold (fix round 1)', () {
    test(
      'a refold that changes nothing but the stage-wide computed_at_seq/'
      'core_version across every table produces no upserts and no deletes '
      'at all — the changed-tables set for the public message is then empty',
      () {
        final standing = {
          'stage_id': 's1',
          'entry_id': 'e1',
          'rank': 1,
          'total': 30,
        };
        final slot = {
          'stage_id': 's1',
          'kind': 'main',
          'round': 1,
          'position': 1,
          'entry_id': 'e1',
          'source': 'seed:1',
          'conflict': false,
        };
        final current = ProjectionSet(
          tables: {
            'proj_stage_status': [_status(computedAtSeq: 10)],
            'proj_standing': [_row(standing, seq: 10)],
            'proj_bracket_slot': [_row(slot, seq: 10)],
          },
        );
        final next = ProjectionSet(
          tables: {
            'proj_stage_status': [_status(computedAtSeq: 11)],
            'proj_standing': [_row(Map<String, Object?>.of(standing), seq: 11)],
            'proj_bracket_slot': [_row(Map<String, Object?>.of(slot), seq: 11)],
          },
        );

        final w = _diff(next, current);

        expect(w.upserts, isEmpty);
        expect(w.deletes, isEmpty);
        final changedTables = {...w.upserts.keys, ...w.deletes.keys};
        expect(changedTables, isEmpty);
        // proj_stage_status still carries the fresh seq regardless — that
        // part of the write is never metadata-only (§5.2: the cursor must
        // be current on every pass).
        expect(w.computedAtSeq, 11);
      },
    );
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
