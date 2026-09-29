import 'dart:convert';

import 'package:nysana_worker/src/lease.dart';
import 'package:nysana_worker/src/loop.dart';
import 'package:nysana_worker/src/pg_store.dart';
import 'package:nysana_worker/src/recompute.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

/// Дисциплина только с квалификацией (без сетки) — по умолчанию `tests.
/// world` ставит `tournament_discipline.params = '{}'`, которую
/// `parseDisciplineParams` не разбирает.
Map<String, Object?> _qualOnlyDiscipline() => {
  'stages': [
    {
      'format': 'qualification.ends@1',
      'params': {
        'ends': 1,
        'arrows_per_end': 2,
        'arrow_values': [0, 1, 2, 3],
        'input': 'end_total',
        'entry_mode': 'single',
        'tiebreak': [
          {'kind': 'total'},
        ],
      },
    },
  ],
};

Future<void> _setDiscipline(
  Connection admin,
  String tournamentDisciplineId,
  Map<String, Object?> params,
) => admin.execute(
  Sql.named(
    'update public.tournament_discipline set params = @p::jsonb '
    'where id = @id::uuid',
  ),
  parameters: {'p': jsonEncode(params), 'id': tournamentDisciplineId},
);

/// Событие уровня турнира (§2.8: `rules.approve`/`rules.reapproval_signed`
/// не несут `stage_id`), в отличие от `db.dart`'s `ev()`, которая всегда
/// ставит один.
Map<String, Object?> _tournamentEvent(
  World w,
  String type,
  Map<String, Object?> payload,
) => {
  'event_id': uuid(),
  'tournament_id': w.id('t'),
  'type': type,
  'source': 'device',
  'payload': payload,
};

const _hash =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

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

  const epoch = 1;
  setUp(
    () => admin.execute(
      Sql.named(
        'update public.worker_lease set epoch = @e, holder = @h, '
        'heartbeat_at = now() where singleton',
      ),
      parameters: {'e': epoch, 'h': 'recompute-test'},
    ),
  );

  test(
    'a rules_reapproved job inserted by the ingest trigger (reapproval '
    'signed by every required signer) gets recomputed and reaches done',
    () async {
      final w = await newWorld(admin);
      await _setDiscipline(admin, w.id('td'), _qualOnlyDiscipline());
      await admin.execute(
        Sql.named(
          'update public.tournament_discipline set params_validated_hash = @h '
          'where id = @id::uuid',
        ),
        parameters: {'h': _hash, 'id': w.id('td')},
      );
      await admin.execute(
        Sql.named('select tests.force_start(@s::uuid)'),
        parameters: {'s': w.id('s1')},
      );

      final td = await open();
      addTearDown(td.close);
      await actAs(td, w.id('u_td'));
      final approved = await submit(
        td,
        _tournamentEvent(w, 'rules.approve', {
          'rules_hash': _hash,
          'tournament_discipline_id': w.id('td'),
        }),
      );
      expect(approved['status'], 'accepted');

      final firstSignature = await submit(
        td,
        _tournamentEvent(w, 'rules.reapproval_signed', {
          'tournament_discipline_id': w.id('td'),
          'from_version': 1,
          'to_version': 2,
          'reason_code': 'bug',
        }),
      );
      expect(firstSignature['status'], 'accepted');

      final hj = await open();
      addTearDown(hj.close);
      await actAs(hj, w.id('u_hj'));
      final secondSignature = await submit(
        hj,
        _tournamentEvent(w, 'rules.reapproval_signed', {
          'tournament_discipline_id': w.id('td'),
          'from_version': 1,
          'to_version': 2,
          'reason_code': 'bug',
        }),
      );
      expect(secondSignature['status'], 'accepted');

      final jobBefore = await admin.execute(
        Sql.named('''
select id::text, status, scope
from public.recompute_job
where reason = 'rules_reapproved'
  and scope ->> 'tournament_discipline_id' = @td
'''),
        parameters: {'td': w.id('td')},
      );
      expect(jobBefore, hasLength(1));
      expect(jobBefore.first.toColumnMap()['status'], 'queued');
      final scope =
          jobBefore.first.toColumnMap()['scope']! as Map<String, Object?>;
      final stageIds = [
        for (final s in scope['stages']! as List<Object?>)
          (s! as Map<String, Object?>)['stage_id'],
      ];
      expect(stageIds, containsAll([w.id('s1'), w.id('s2')]));

      final worker = await openAsWorker();
      addTearDown(worker.close);
      final store = PgStore(worker);
      final queue = RecomputeQueue(store, epoch: epoch, coreVersion: 'rc-it');

      final handled = await queue.recomputeStep(
        const Duration(milliseconds: 500),
      );
      expect(handled, isTrue);

      final jobAfter = await admin.execute(
        Sql.named('''
select status, report from public.recompute_job
where reason = 'rules_reapproved'
  and scope ->> 'tournament_discipline_id' = @td
'''),
        parameters: {'td': w.id('td')},
      );
      final row = jobAfter.first.toColumnMap();
      expect(row['status'], 'done');
      expect(row['report'], isNotNull);

      // s1 has a real stage.started (force_start) — it gets a real
      // proj_stage_status row; s2 never started, so nothing to recompute
      // there (§6), no crash either.
      final status = await admin.execute(
        Sql.named(
          'select 1 from public.proj_stage_status where stage_id = @s::uuid',
        ),
        parameters: {'s': w.id('s1')},
      );
      expect(status, hasLength(1));
    },
  );

  test('live events update within the same iteration, ahead of a long '
      'recompute queue — one recomputeStep call takes only one job off a '
      'backlog of several', () async {
    final w = await newWorld(admin);
    await _setDiscipline(admin, w.id('td'), _qualOnlyDiscipline());
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );

    // A "long queue": three cheap operator jobs with empty scopes ahead of
    // the live event (§9: an operator SQL insert is exactly this) — tagged
    // with this test's own tournament id purely so this test can clean up
    // after itself (recompute_job has no per-test isolation: nothing
    // resets it between dart test invocations, unlike a pgTAP test's own
    // rolled-back transaction).
    for (var i = 0; i < 3; i++) {
      await admin.execute(
        Sql.named('''
insert into public.recompute_job (scope, reason, priority)
values (jsonb_build_object('stages', '[]'::jsonb, 'test_tag', @tag::text), 'operator', 0)
'''),
        parameters: {'tag': w.id('t')},
      );
    }
    addTearDown(
      () => admin.execute(
        Sql.named('''
delete from public.recompute_job where scope ->> 'test_tag' = @tag::text
'''),
        parameters: {'tag': w.id('t')},
      ),
    );

    Future<Object?> totalQueued() async {
      final r = await admin.execute(
        "select count(*) from public.recompute_job where status = 'queued'",
      );
      return r.first.first;
    }

    // The total, not just this test's own 3 tagged rows: a leftover queued
    // row from elsewhere would still count as part of "a long queue", and
    // the assertion below (exactly one taken, whichever it is) holds either
    // way — recomputeStep claims by priority/age, not by which test asked
    // for it.
    final queuedBefore = (await totalQueued())! as int;
    expect(queuedBefore, greaterThanOrEqualTo(3));

    final judge = await open();
    addTearDown(judge.close);
    await actAs(judge, w.id('u_j1'));
    final result = await submit(
      judge,
      ev(w, 'score.entered', 's1', endScore(w.id('e1'), 1)),
    );
    expect(result['status'], 'accepted');

    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    final loop = WorkerLoop(store, epoch: epoch, coreVersion: 'rc-it');
    final queue = RecomputeQueue(store, epoch: epoch, coreVersion: 'rc-it');

    // The order the design prescribes (§5.2 п.7): live work first, then
    // one queue step.
    await loop.iterate();
    final handled = await queue.recomputeStep(
      const Duration(milliseconds: 200),
    );
    expect(handled, isTrue);

    final unitScore = await admin.execute(
      Sql.named('''
select pus.total from public.proj_unit_score pus
join public.result_unit ru on ru.id = pus.unit_id
where ru.stage_id = @s::uuid
'''),
      parameters: {'s': w.id('s1')},
    );
    expect(unitScore, hasLength(1));
    expect(unitScore.first.first, 5);

    // Exactly one job left the backlog — the queue step does not drain a
    // long backlog in one call, so it cannot delay the next iteration's
    // live work either.
    expect(await totalQueued(), queuedBefore - 1);
  });

  test('stage_fresh is true for a stage recomputed without ever going '
      'through WorkerLoop.iterate() — fix round 1, п.1: no worker_cursor row '
      'for the tournament must not leave proj_stage_status.cursor_tx/'
      'cursor_seq at (0, 0), which would make every real event look '
      'unfolded', () async {
    final w = await newWorld(admin);
    await _setDiscipline(admin, w.id('td'), _qualOnlyDiscipline());
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );

    final judge = await open();
    addTearDown(judge.close);
    await actAs(judge, w.id('u_j1'));
    final result = await submit(
      judge,
      ev(w, 'score.entered', 's1', endScore(w.id('e1'), 1)),
    );
    expect(result['status'], 'accepted');

    // No WorkerLoop.iterate() at all — this tournament has no
    // worker_cursor row when the recompute below runs.
    final cursorRow = await admin.execute(
      Sql.named(
        'select 1 from public.worker_cursor where tournament_id = @t::uuid',
      ),
      parameters: {'t': w.id('t')},
    );
    expect(cursorRow, isEmpty);

    await admin.execute(
      Sql.named('''
insert into public.recompute_job (scope, reason, priority)
values (jsonb_build_object('stages', jsonb_build_array(@s::text)), 'operator', 0)
'''),
      parameters: {'s': w.id('s1')},
    );

    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    final queue = RecomputeQueue(store, epoch: epoch, coreVersion: 'rc-it');

    final handled = await queue.recomputeStep(
      const Duration(milliseconds: 500),
    );
    expect(handled, isTrue);

    final fresh = await admin.execute(
      Sql.named('select nysana_private.stage_fresh(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );
    expect(fresh.first.first, isTrue);
  });

  test('requeueRunningJobs (fix round 1, п.3) returns a running job to '
      'queued and reports the count, through a real PgStore', () async {
    final rows = await admin.execute('''
insert into public.recompute_job (scope, reason, priority, status)
values ('{"stages": []}'::jsonb, 'operator', 0, 'running')
returning id::text
''');
    final jobId = rows.first.first! as String;
    addTearDown(
      () => admin.execute(
        Sql.named('delete from public.recompute_job where id = @id::uuid'),
        parameters: {'id': jobId},
      ),
    );

    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);

    final count = await store.requeueRunningJobs();

    expect(count, greaterThanOrEqualTo(1));
    final status = await admin.execute(
      Sql.named('select status from public.recompute_job where id = @id::uuid'),
      parameters: {'id': jobId},
    );
    expect(status.first.first, 'queued');
  });

  test('a zombie with a stale epoch cannot claim a queued job (claim runs '
      'under proj_begin); the job stays queued for the leader', () async {
    final job = await admin.execute(
      "insert into public.recompute_job (scope, reason) "
      "values ('{\"stages\": []}', 'operator') returning id::text",
    );
    final id = job.first.first! as String;
    addTearDown(
      () => admin.execute(
        Sql.named('delete from public.recompute_job where id = @id::uuid'),
        parameters: {'id': id},
      ),
    );
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);

    await expectLater(
      store.claimRecomputeJob(epoch - 1),
      throwsA(isA<StaleEpoch>()),
    );
    final status = await admin.execute(
      Sql.named('select status from public.recompute_job where id = @id::uuid'),
      parameters: {'id': id},
    );
    expect(status.first.first, 'queued');
  });
}
