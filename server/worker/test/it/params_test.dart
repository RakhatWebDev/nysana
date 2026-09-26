import 'dart:convert';

import 'package:nysana_worker/src/params.dart';
import 'package:nysana_worker/src/pg_store.dart';
import 'package:nysana_worker/src/store.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

/// Валидные параметры дисциплины (§10 доп. подпроекта 3): `tests.world` по
/// умолчанию ставит `tournament_discipline.params = '{}'`, которую
/// `parseDisciplineParams` отвергает (см. `loop_test.dart`'s
/// `_qualOnlyDiscipline` — та же форма).
Map<String, Object?> _validParams() => {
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

Future<void> _setParams(
  Connection admin,
  String tdId,
  Map<String, Object?> params,
) => admin.execute(
  Sql.named(
    'update public.tournament_discipline set params = @p::jsonb '
    'where id = @id::uuid',
  ),
  parameters: {'p': jsonEncode(params), 'id': tdId},
);

Future<Map<String, Object?>> _readRow(Connection admin, String tdId) async {
  final r = await admin.execute(
    Sql.named(
      'select params_validated_hash, params_errors '
      'from public.tournament_discipline where id = @id::uuid',
    ),
    parameters: {'id': tdId},
  );
  return r.first.toColumnMap();
}

/// Событие уровня турнира (§2.8: `rules.approve` не несёт `stage_id`), в
/// отличие от `db.dart`'s `ev()`, которая всегда его ставит.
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
      parameters: {'e': epoch, 'h': 'params-test'},
    ),
  );

  /// `nextUnvalidatedDiscipline` picks "the next" unvalidated row globally,
  /// not per tournament (§10 — the check isn't scoped to one tournament at
  /// all): other IT test files share this same Postgres instance and keep
  /// creating their own `tests.world()`-default (`params = '{}'`, also
  /// unvalidated) tournament_discipline rows concurrently, with no `db
  /// reset` between test files (same shared-state caveat the Task 9/11
  /// reports already noted for `worker_lease`/`recompute_job`). So [tdId]'s
  /// own row is not guaranteed to be the very next one `checkOne` picks —
  /// keep calling it (each call safely processes whichever row is next,
  /// theirs or ours) until [tdId] itself is done, rather than assume a
  /// single call reaches it.
  Future<void> checkUntilProcessed(WorkerStore store, String tdId) async {
    final check = ParamsCheck(store);
    for (var i = 0; i < 500; i++) {
      final row = await _readRow(admin, tdId);
      if (row['params_validated_hash'] != null ||
          row['params_errors'] != null) {
        return;
      }
      final processedSomething = await check.checkOne(epoch);
      if (!processedSomething) {
        fail(
          'ParamsCheck.checkOne: the queue is empty but $tdId is still '
          'unvalidated',
        );
      }
    }
    fail(
      'ParamsCheck.checkOne: $tdId was not reached after 500 calls — '
      'shared-queue starvation from other concurrently running IT tests?',
    );
  }

  test('valid parameters get params_validated_hash, and rules.approve with '
      'that hash is accepted', () async {
    final w = await newWorld(admin);
    await _setParams(admin, w.id('td'), _validParams());

    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);

    await checkUntilProcessed(store, w.id('td'));

    final row = await _readRow(admin, w.id('td'));
    expect(row['params_errors'], isNull);
    final hash = row['params_validated_hash'] as String?;
    expect(hash, matches(RegExp(r'^[0-9a-f]{64}$')));

    final td = await open();
    addTearDown(td.close);
    await actAs(td, w.id('u_td'));
    final approved = await submit(
      td,
      _tournamentEvent(w, 'rules.approve', {
        'rules_hash': hash,
        'tournament_discipline_id': w.id('td'),
      }),
    );
    expect(approved['status'], 'accepted');
  });

  test(
    'invalid parameters get params_errors, not params_validated_hash',
    () async {
      final w = await newWorld(admin);
      // tests.world's default params ('{}') is already invalid — no
      // _setParams call needed to reach the invalid branch.

      final worker = await openAsWorker();
      addTearDown(worker.close);
      final store = PgStore(worker);

      await checkUntilProcessed(store, w.id('td'));

      final row = await _readRow(admin, w.id('td'));
      expect(row['params_validated_hash'], isNull);
      final errors = row['params_errors'];
      expect(errors, isA<List<Object?>>());
      expect(errors as List<Object?>, isNotEmpty);
    },
  );

  test('parameters changed between read and write: the conditional update '
      'writes nothing', () async {
    final w = await newWorld(admin);
    await _setParams(admin, w.id('td'), _validParams());

    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);

    // "read": what a check would have seen before the concurrent change
    // below — a plain snapshot of the params at that moment, same shape
    // WorkerStore.nextUnvalidatedDiscipline would have handed back.
    final paramsAsRead = _validParams();

    // A concurrent actor changes the real params for real, after the
    // (simulated) read above and before the write below — same window the
    // brief's own contract exists for ("если параметры успели измениться,
    // запись ничего не меняет").
    await _setParams(admin, w.id('td'), {...paramsAsRead, 'changed': true});

    await store.setParamsValidated(epoch, w.id('td'), paramsAsRead, 'a' * 64);

    final row = await _readRow(admin, w.id('td'));
    expect(
      row['params_validated_hash'],
      isNull,
      reason: 'a write against stale params must not apply',
    );

    // Same conditional guard for the error-writing branch (setParamsErrors
    // shares the same "where params = …" contract).
    await store.setParamsErrors(epoch, w.id('td'), paramsAsRead, [
      {'path': r'$', 'code': 'schema', 'message': 'stale'},
    ]);
    final row2 = await _readRow(admin, w.id('td'));
    expect(
      row2['params_errors'],
      isNull,
      reason: 'a write against stale params must not apply',
    );
  });
}
