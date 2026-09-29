import 'dart:async';

import 'package:nysana_worker/src/lease.dart';
import 'package:nysana_worker/src/model.dart';
import 'package:nysana_worker/src/pg_store.dart';
import 'package:nysana_worker/src/projection.dart';
import 'package:nysana_worker/src/store.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

/// `proj_stage_status` минимально достаточная свёртка — несёт свой ключ
/// (стата всегда одна на этап, §7, §12).
ProjectionSet _statusOnly(String stageId, {int seq = 1}) => ProjectionSet(
  tables: {
    'proj_stage_status': [
      {
        'stage_id': stageId,
        'flags': const <String>[],
        'error': null,
        'computed_at_seq': seq,
        'computed_at_stage_event_no': 1,
        'core_version': 'core-write-test',
      },
    ],
  },
);

Future<List<Map<String, Object?>>> _messagesFor(
  Connection admin,
  String topic,
) async {
  final r = await admin.execute(
    Sql.named(
      // Только сообщения проекций: с подпроекта 4 в служебный канал идут и
      // сигналы о назначениях (их шлёт создание мира), а этот файл
      // проверяет именно рассылку воркера.
      "select payload, private from realtime.messages "
      "where topic = @t and event = 'projection'",
    ),
    parameters: {'t': topic},
  );
  return [for (final row in r) row.toColumnMap()];
}

Future<void> _setVisibility(
  Connection admin,
  String tournamentId,
  String visibility,
) => admin.execute(
  Sql.named(
    'update public.tournament set visibility = @v::public.visibility '
    'where id = @t::uuid',
  ),
  parameters: {'v': visibility, 't': tournamentId},
);

/// Строка проекции, общая для двух парных тестов ниже (приватный/публичный
/// турнир с одним и тем же входом) — только `proj_stage_status` не дал бы
/// публичному каналу вообще ничего слать (fix round 1: пустой набор
/// изменённых таблиц), так что для проверки самой видимости "публичный/
/// приватный" нужна настоящая строка данных.
ProjectionSet _withOneStandingRow(String stageId, String entryId) =>
    ProjectionSet(
      tables: {
        ..._statusOnly(stageId).tables,
        'proj_standing': [
          {
            'stage_id': stageId,
            'entry_id': entryId,
            'rank': 1,
            'total': 30,
            'tiebreak': null,
            'tie_group': null,
            'qualified': true,
            'seed': 1,
            'computed_at_seq': 1,
            'core_version': 'core-write-test',
          },
        ],
      },
    );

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

  // Аренда — общее состояние с другими IT-файлами этого пакета (task-9-brief
  // note): каждый тест здесь ставит эпоху сам, а не полагается на то, что её
  // оставил предыдущий файл/тест.
  const epoch = 1;
  setUp(
    () => admin.execute(
      Sql.named(
        'update public.worker_lease set epoch = @e, holder = @h, '
        'heartbeat_at = now() where singleton',
      ),
      parameters: {'e': epoch, 'h': 'write-test'},
    ),
  );

  test('upserted rows are visible after writeStage; a row that drops out of '
      'the next fold is deleted on the next write', () async {
    final w = await newWorld(admin);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    final stageId = w.id('s1');

    var next = ProjectionSet(
      tables: {
        ..._statusOnly(stageId).tables,
        'proj_standing': [
          {
            'stage_id': stageId,
            'entry_id': w.id('e1'),
            'rank': 1,
            'total': 30,
            // Реальное jsonb-значение (не null) — проверяет, что запись
            // кодирует его так, чтобы чтение назад дало то же самое.
            'tiebreak': {
              'code': 'tb',
              'values': [3, 2, 1],
            },
            'tie_group': 'tb:1',
            'qualified': true,
            'seed': 1,
            'computed_at_seq': 1,
            'core_version': 'core-write-test',
          },
          {
            'stage_id': stageId,
            'entry_id': w.id('e2'),
            'rank': 2,
            'total': 20,
            'tiebreak': null,
            'tie_group': null,
            'qualified': false,
            'seed': null,
            'computed_at_seq': 1,
            'core_version': 'core-write-test',
          },
        ],
      },
    );
    var current = await store.currentProjections(stageId);
    expect(current['proj_standing'], isEmpty);

    await store.writeStage(
      epoch,
      diffStage(
        next,
        current,
        tournamentId: w.id('t'),
        cursor: const Cursor('10', 1),
      ),
    );

    final afterFirst = await admin.execute(
      Sql.named(
        'select entry_id::text from public.proj_standing '
        'where stage_id = @s::uuid order by entry_id',
      ),
      parameters: {'s': stageId},
    );
    expect(afterFirst.map((r) => r.toColumnMap()['entry_id']).toSet(), {
      w.id('e1'),
      w.id('e2'),
    });

    // Вторая свёртка того же этапа: e2 больше не в выходе ядра — диф
    // должен его удалить, e1 остаётся нетронутым (та же строка).
    current = await store.currentProjections(stageId);
    final e1Row = current['proj_standing'].singleWhere(
      (r) => r['entry_id'] == w.id('e1'),
    );
    // Раунд-трип jsonb: тот же tiebreak, что был записан, а не что-то
    // урезанное/перепутанное кодировкой.
    expect(e1Row['tiebreak'], {
      'code': 'tb',
      'values': [3, 2, 1],
    });
    expect(e1Row['tie_group'], 'tb:1');
    next = ProjectionSet(
      tables: {
        ..._statusOnly(stageId, seq: 2).tables,
        'proj_standing': [e1Row],
      },
    );

    await store.writeStage(
      epoch,
      diffStage(
        next,
        current,
        tournamentId: w.id('t'),
        cursor: const Cursor('11', 1),
      ),
    );

    final afterSecond = await admin.execute(
      Sql.named(
        'select entry_id::text from public.proj_standing '
        'where stage_id = @s::uuid',
      ),
      parameters: {'s': stageId},
    );
    expect(afterSecond.map((r) => r.toColumnMap()['entry_id']).toList(), [
      w.id('e1'),
    ]);
  });

  test('proj_match/proj_bracket_slot round-trip through the generic upsert/'
      'delete path: non-uuid columns (kind/round/position/status), jsonb '
      '(state), and a full-delete on an empty list', () async {
    final w = await newWorld(admin);
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s2')},
    );
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    final stageId = w.id('s2');

    Future<String> matchId(String kind, int round, int position) async {
      final r = await admin.execute(
        Sql.named('select tests.match_id(@s::uuid, @k, @r, @p)::text'),
        parameters: {'s': stageId, 'k': kind, 'r': round, 'p': position},
      );
      return r.first.first! as String;
    }

    final m11 = await matchId('main', 1, 1);

    var next = ProjectionSet(
      tables: {
        ..._statusOnly(stageId).tables,
        'proj_match': [
          {
            'match_id': m11,
            'entry1': w.id('e1'),
            'entry2': w.id('e2'),
            'state': {
              'status': 'in_progress',
              'rounds1': [10],
              'rounds2': [9],
            },
            'status': 'in_progress',
            'winner_entry': null,
            'live': {'round': 2},
            'computed_at_seq': 1,
            'core_version': 'core-write-test',
          },
        ],
        'proj_bracket_slot': [
          {
            'stage_id': stageId,
            'kind': 'main',
            'round': 1,
            'position': 1,
            'entry_id': w.id('e1'),
            'source': 'seed:1',
            'conflict': false,
            'computed_at_seq': 1,
            'core_version': 'core-write-test',
          },
          {
            'stage_id': stageId,
            'kind': 'main',
            'round': 1,
            'position': 2,
            'entry_id': w.id('e2'),
            'source': 'seed:2',
            'conflict': false,
            'computed_at_seq': 1,
            'core_version': 'core-write-test',
          },
        ],
      },
    );
    var current = await store.currentProjections(stageId);

    await store.writeStage(
      epoch,
      diffStage(
        next,
        current,
        tournamentId: w.id('t'),
        cursor: const Cursor('50', 1),
      ),
    );

    final matchRow = await admin.execute(
      Sql.named(
        'select entry1::text, entry2::text, state, status, live '
        'from public.proj_match where match_id = @m::uuid',
      ),
      parameters: {'m': m11},
    );
    expect(matchRow, hasLength(1));
    final matchMap = matchRow.first.toColumnMap();
    expect(matchMap['entry1'], w.id('e1'));
    expect(matchMap['status'], 'in_progress');
    expect(matchMap['state'], {
      'status': 'in_progress',
      'rounds1': [10],
      'rounds2': [9],
    });
    expect(matchMap['live'], {'round': 2});

    final slotsBefore = await admin.execute(
      Sql.named(
        'select kind, round, "position" from public.proj_bracket_slot '
        'where stage_id = @s::uuid',
      ),
      parameters: {'s': stageId},
    );
    expect(slotsBefore, hasLength(2));

    // Пустой список — этот проход больше не ведёт ни одной строки слотов
    // сетки (например, свежая свёртка их не насчитала) — все удаляются.
    current = await store.currentProjections(stageId);
    next = ProjectionSet(
      tables: {
        ..._statusOnly(stageId, seq: 2).tables,
        'proj_bracket_slot': const <Map<String, Object?>>[],
      },
    );

    await store.writeStage(
      epoch,
      diffStage(
        next,
        current,
        tournamentId: w.id('t'),
        cursor: const Cursor('51', 1),
      ),
    );

    final slotsAfter = await admin.execute(
      Sql.named(
        'select 1 from public.proj_bracket_slot where stage_id = @s::uuid',
      ),
      parameters: {'s': stageId},
    );
    expect(slotsAfter, isEmpty);

    // proj_match не входил в next второй записи — не тронут (та же
    // строка, как и была).
    final matchStillThere = await admin.execute(
      Sql.named('select 1 from public.proj_match where match_id = @m::uuid'),
      parameters: {'m': m11},
    );
    expect(matchStillThere, hasLength(1));
  });

  test('the projection message becomes visible in realtime.messages only after '
      'writeStage commits', () async {
    final w = await newWorld(admin);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    final stageId = w.id('s1');
    final staffTopic = 't:${w.id('t')}:staff';
    final publicTopic = 't:${w.id('t')}:public';

    // Со времён fix round 1 публичный канал молчит на чистом рефолде без
    // изменений в данных (см. тест «metadata-only refold» ниже) — здесь
    // нужна настоящая строка, чтобы вообще было что слать публично.
    final stageWrite = diffStage(
      ProjectionSet(
        tables: {
          ..._statusOnly(stageId).tables,
          'proj_standing': [
            {
              'stage_id': stageId,
              'entry_id': w.id('e1'),
              'rank': 1,
              'total': 30,
              'tiebreak': null,
              'tie_group': null,
              'qualified': true,
              'seed': 1,
              'computed_at_seq': 1,
              'core_version': 'core-write-test',
            },
          ],
        },
      ),
      const ProjectionSet(),
      tournamentId: w.id('t'),
      cursor: const Cursor('20', 1),
    );

    final holderReady = Completer<void>();
    final releaseHolder = Completer<void>();
    final writeDone = store.writeStage(
      epoch,
      stageWrite,
      beforeCommit: () async {
        holderReady.complete();
        await releaseHolder.future;
      },
    );
    await holderReady.future;

    expect(await _messagesFor(admin, staffTopic), isEmpty);
    expect(await _messagesFor(admin, publicTopic), isEmpty);

    releaseHolder.complete();
    await writeDone;

    final staffMessages = await _messagesFor(admin, staffTopic);
    expect(staffMessages, hasLength(1));
    expect(staffMessages.single['payload'], {
      'kind': 'projection',
      'stage_id': stageId,
      'computed_at_seq': 1,
      'flags': const <Object?>[],
      'error': false,
      'id': isA<String>(),
    });

    // Мир по умолчанию публичный (tests.world) — публичный канал тоже
    // получает сообщение, раз проект действительно тронул proj_standing.
    final publicMessages = await _messagesFor(admin, publicTopic);
    expect(publicMessages, hasLength(1));
    expect(publicMessages.single['payload'], {
      'kind': 'projection',
      'stage_id': stageId,
      'tables': ['proj_standing'],
      'computed_at_seq': 1,
      'id': isA<String>(),
    });
  });

  test('a private tournament gets no message on its public channel, but the '
      'staff channel still gets one', () async {
    final w = await newWorld(admin);
    await _setVisibility(admin, w.id('t'), 'private');
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    final stageId = w.id('s1');

    await store.writeStage(
      epoch,
      diffStage(
        _withOneStandingRow(stageId, w.id('e1')),
        const ProjectionSet(),
        tournamentId: w.id('t'),
        cursor: const Cursor('30', 1),
      ),
    );

    expect(await _messagesFor(admin, 't:${w.id('t')}:public'), isEmpty);
    expect(await _messagesFor(admin, 't:${w.id('t')}:staff'), hasLength(1));
  });

  test('the same write for a public tournament (the world default) gets a '
      'message on both channels', () async {
    final w = await newWorld(admin);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    final stageId = w.id('s1');

    await store.writeStage(
      epoch,
      diffStage(
        _withOneStandingRow(stageId, w.id('e1')),
        const ProjectionSet(),
        tournamentId: w.id('t'),
        cursor: const Cursor('31', 1),
      ),
    );

    expect(await _messagesFor(admin, 't:${w.id('t')}:public'), hasLength(1));
    expect(await _messagesFor(admin, 't:${w.id('t')}:staff'), hasLength(1));
  });

  test('a metadata-only refold (fix round 1) — same data, only computed_at_seq '
      'moved on — sends no public message (nothing in it would tell a '
      'public viewer anything new) but still sends a staff one', () async {
    final w = await newWorld(admin);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    final stageId = w.id('s1');
    final staffTopic = 't:${w.id('t')}:staff';
    final publicTopic = 't:${w.id('t')}:public';

    final row = {
      'stage_id': stageId,
      'entry_id': w.id('e1'),
      'rank': 1,
      'total': 30,
      'tiebreak': null,
      'tie_group': null,
      'qualified': true,
      'seed': 1,
      'computed_at_seq': 1,
      'core_version': 'core-write-test',
    };
    await store.writeStage(
      epoch,
      diffStage(
        ProjectionSet(
          tables: {
            ..._statusOnly(stageId).tables,
            'proj_standing': [row],
          },
        ),
        const ProjectionSet(),
        tournamentId: w.id('t'),
        cursor: const Cursor('60', 1),
      ),
    );
    expect(await _messagesFor(admin, staffTopic), hasLength(1));
    expect(await _messagesFor(admin, publicTopic), hasLength(1));

    // Второй проход: та же строка (собранная заново, не тот же объект),
    // только computed_at_seq/core_version свежее — ничего по существу не
    // изменилось.
    final current = await store.currentProjections(stageId);
    await store.writeStage(
      epoch,
      diffStage(
        ProjectionSet(
          tables: {
            ..._statusOnly(stageId, seq: 2).tables,
            'proj_standing': [
              {...Map<String, Object?>.of(row), 'computed_at_seq': 2},
            ],
          },
        ),
        current,
        tournamentId: w.id('t'),
        cursor: const Cursor('61', 1),
      ),
    );

    // Один и тот же топик копит сообщения по всем writeStage этого теста —
    // staff получает второе (proj_stage_status пишется всегда), public не
    // получает ничего нового (упёрлись всё в те же 1 сообщение с первого
    // прохода).
    expect(await _messagesFor(admin, staffTopic), hasLength(2));
    expect(await _messagesFor(admin, publicTopic), hasLength(1));
  });

  test('writeStage with a stale epoch throws StaleEpoch and rolls back the '
      'whole transaction: no row, no message', () async {
    final w = await newWorld(admin);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    final stageId = w.id('s1');
    const staleEpoch = epoch + 1;

    final stageWrite = diffStage(
      ProjectionSet(
        tables: {
          ..._statusOnly(stageId).tables,
          'proj_standing': [
            {
              'stage_id': stageId,
              'entry_id': w.id('e1'),
              'rank': 1,
              'total': 30,
              'tiebreak': null,
              'tie_group': null,
              'qualified': true,
              'seed': 1,
              'computed_at_seq': 1,
              'core_version': 'core-write-test',
            },
          ],
        },
      ),
      const ProjectionSet(),
      tournamentId: w.id('t'),
      cursor: const Cursor('40', 1),
    );

    await expectLater(
      store.writeStage(staleEpoch, stageWrite),
      throwsA(isA<StaleEpoch>()),
    );

    final status = await admin.execute(
      Sql.named(
        'select 1 from public.proj_stage_status where stage_id = @s::uuid',
      ),
      parameters: {'s': stageId},
    );
    expect(status, isEmpty);
    final standing = await admin.execute(
      Sql.named('select 1 from public.proj_standing where stage_id = @s::uuid'),
      parameters: {'s': stageId},
    );
    expect(standing, isEmpty);
    expect(await _messagesFor(admin, 't:${w.id('t')}:staff'), isEmpty);
    expect(await _messagesFor(admin, 't:${w.id('t')}:public'), isEmpty);
  });

  test('two entries swapping seeds are written in one stage write '
      '(unique (stage_id, seed) is checked at commit, not per row)', () async {
    final w = await newWorld(admin);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    final stageId = w.id('s1');

    ProjectionSet seeded(Map<String, int> seedOf) => ProjectionSet(
      tables: {
        ..._statusOnly(stageId).tables,
        'proj_standing': [
          for (final MapEntry(key: e, value: seed) in seedOf.entries)
            {
              'stage_id': stageId,
              'entry_id': w.id(e),
              'rank': seed,
              'total': 10 - seed,
              'tiebreak': null,
              'tie_group': null,
              'qualified': true,
              'seed': seed,
              'computed_at_seq': 1,
              'core_version': 'core-write-test',
            },
        ],
      },
    );

    Future<void> write(ProjectionSet next) async => store.writeStage(
      epoch,
      diffStage(
        next,
        await store.currentProjections(stageId),
        tournamentId: w.id('t'),
        cursor: const Cursor('1', 1),
      ),
    );

    await write(seeded({'e1': 1, 'e2': 2}));
    // e2 обходит e1: e2 пишется первым и на миг занимает seed 1.
    await write(seeded({'e2': 1, 'e1': 2}));

    final rows = await admin.execute(
      Sql.named(
        'select entry_id::text, seed from public.proj_standing '
        'where stage_id = @s::uuid order by seed',
      ),
      parameters: {'s': stageId},
    );
    expect([for (final r in rows) r[0]], [w.id('e2'), w.id('e1')]);
  });
}
