import 'package:nysana_worker/src/store.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

/// Item 1 of the Tasks 7-8 review fix round: `ProjectionSet.error`'s row
/// must carry every `not null` column of `proj_stage_status`
/// (`journal.sql`) it is responsible for, or the row can never be inserted.
/// `tournament_id`/`cursor_tx`/`cursor_seq` are outside `foldStage`'s scope
/// (the write layer, Task 9, supplies them from the tournament's cursor and
/// the stage's own row) — this test stands in for that layer with plain
/// values, inside a transaction it rolls back, to prove the row `foldStage`
/// itself is responsible for has nothing missing on its side.
void main() {
  late Connection admin;

  setUpAll(() async {
    admin = await open();
    await installHelpers(admin);
  });

  tearDownAll(() async {
    await dropHelpers(admin);
    await admin.close();
  });

  test(
    'a ProjectionSet.error row is insertable into proj_stage_status',
    () async {
      final w = await newWorld(admin);
      final row = ProjectionSet.error(
        w.id('s1'),
        'boom: core exception',
        StackTrace.fromString('#0 test'),
        computedAtSeq: 42,
        computedAtStageEventNo: 3,
        coreVersion: '1.0.0',
      ).tables['proj_stage_status']!.single;

      await admin.execute('begin');
      addTearDown(() => admin.execute('rollback'));

      await admin.execute(
        Sql.named('''
          insert into public.proj_stage_status
            (stage_id, tournament_id, cursor_tx, cursor_seq,
             computed_at_stage_event_no, flags, error, computed_at_seq,
             core_version)
          values (@stage::uuid, @t::uuid, pg_current_xact_id(), 0,
                  @stageEventNo, @flags::text[], @error, @seq, @cv)
        '''),
        parameters: {
          'stage': row['stage_id'],
          't': w.id('t'),
          'stageEventNo': row['computed_at_stage_event_no'],
          'flags': row['flags'],
          'error': row['error'],
          'seq': row['computed_at_seq'],
          'cv': row['core_version'],
        },
      );

      final stored = await admin.execute(
        Sql.named('''
          select error, computed_at_seq, computed_at_stage_event_no,
                 core_version, flags
          from public.proj_stage_status where stage_id = @s::uuid
        '''),
        parameters: {'s': w.id('s1')},
      );
      final m = stored.first.toColumnMap();
      expect(m['error'], row['error']);
      expect(m['computed_at_seq'], 42);
      expect(m['computed_at_stage_event_no'], 3);
      expect(m['core_version'], '1.0.0');
      expect(m['flags'], isEmpty);
    },
  );
}
