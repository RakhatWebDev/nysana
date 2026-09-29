import 'dart:convert';

import 'package:nysana_worker/src/loop.dart';
import 'package:nysana_worker/src/pg_store.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

/// Дисциплина только с квалификацией (без сетки) — см. `loop_test.dart`'s
/// `_qualOnlyDiscipline`: `tests.world` по умолчанию ставит `params = '{}'`,
/// которую `parseDisciplineParams` отвергает — без валидных параметров
/// `computeProjectionSet` возвращает `ProjectionSet.error` для этапа, и
/// `proj_protest` (§7, задача 13) на такой ошибочный проход намеренно не
/// пишется (см. `loop.dart`'s doc — «эта её часть тоже остаётся нетронутой»),
/// так что этому файлу, как и другим IT-тестам живого цикла, нужны реально
/// валидные параметры, а не просто любой стартовавший этап.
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

/// Коллегия из двух ролей (а не трёх по умолчанию `tests.world`, см.
/// helpers.psql), кворум `all` — та же упрощённая коллегия, что
/// `supabase/tests/protests.test.sql` использует для своего сценария
/// disagreement/re-sign, чтобы решение о протесте требовало ровно двух
/// подписей, а не трёх.
Future<void> _twoRoleBoard(Connection admin, World w) => admin.execute(
  Sql.named('''
update public.tournament
set settings = jsonb_set(
  settings, '{protest_board,roles}', '["credentials_chair", "head_judge"]')
where id = @t::uuid
'''),
  parameters: {'t': w.id('t')},
);

Map<String, Object?> _protestFiled(
  World w,
  String protestId,
  String entry,
  int end,
) => ev(w, 'protest.filed', 's1', {
  'protest_id': protestId,
  'subject': {'subject': 'end', 'entry_id': entry, 'end': end},
});

Map<String, Object?> _sign(World w, String protestId, String outcome) => ev(
  w,
  'protest.decision_signed',
  's1',
  {'protest_id': protestId, 'outcome': outcome},
);

Future<String> _personOf(Connection admin, String user) async {
  final r = await admin.execute(
    Sql.named('select tests.person_of(@u::uuid)::text'),
    parameters: {'u': user},
  );
  return r.first.first! as String;
}

/// Строка `proj_protest` протеста, поданного событием [filedEventId] —
/// после `WorkerLoop.iterate()`.
Future<Map<String, Object?>?> _protestRow(
  Connection admin,
  String filedEventId,
) async {
  final r = await admin.execute(
    Sql.named('''
select protest_event_id::text, unit_id::text, status, deadline, signatures,
       appeal_status
from public.proj_protest
where protest_event_id = @e::uuid
'''),
    parameters: {'e': filedEventId},
  );
  if (r.isEmpty) return null;
  return r.first.toColumnMap();
}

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
      parameters: {'e': epoch, 'h': 'protests-test'},
    ),
  );

  /// Мир, готовый к подаче протеста: валидная квалификация, коллегия из
  /// двух ролей, конец 1 заявки `e1` отправлен (создаёт `result_unit`/
  /// `result_unit_side` с окном протеста — 30 минут от `unit_submitted`,
  /// `tests.world`'s дефолт), сам протест подан командным менеджером `u_tm1`
  /// (та же роль, что подаёт протесты в `supabase/tests/protests.test.sql`).
  /// Возвращает мир и `event_id` поданного `protest.filed` — первичный ключ
  /// `proj_protest` (§7: «событие подачи»).
  Future<(World, String)> fileProtest() async {
    final w = await newWorld(admin);
    await _setDiscipline(admin, w.id('td'), _qualOnlyDiscipline());
    await _twoRoleBoard(admin, w);
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );

    final judge = await open();
    addTearDown(judge.close);
    await actAs(judge, w.id('u_j1'));
    await submit(judge, ev(w, 'score.entered', 's1', endScore(w.id('e1'), 1)));
    await submit(
      judge,
      ev(w, 'score.submitted', 's1', endSubject(w.id('e1'), 1)),
    );

    final protestId = uuid();
    final tm = await open();
    addTearDown(tm.close);
    await actAs(tm, w.id('u_tm1'));
    final filed = await submit(tm, _protestFiled(w, protestId, w.id('e1'), 1));
    expect(filed['status'], 'accepted');

    return (w, filed['event_id']! as String);
  }

  test('a filed protest gets an open row with a deadline and no signatures '
      'yet', () async {
    final (w, filedEventId) = await fileProtest();

    final worker = await openAsWorker();
    addTearDown(worker.close);
    await WorkerLoop(
      PgStore(worker),
      epoch: epoch,
      coreVersion: 'core-protests-it',
    ).iterate();

    final row = await _protestRow(admin, filedEventId);
    expect(row, isNotNull);
    expect(row!['status'], 'open');
    expect(row['deadline'], isNotNull);
    expect(row['signatures'], isEmpty);
    expect(row['appeal_status'], isNull);

    final sideDeadline = await admin.execute(
      Sql.named('''
select sd.protest_deadline
from public.result_unit_side sd
join public.result_unit u on u.id = sd.unit_id
where u.entry_id = @e::uuid and u.kind = 'end' and u.seq = 1 and sd.side = 1
'''),
      parameters: {'e': w.id('e1')},
    );
    expect(
      (row['deadline'] as DateTime).isAtSameMomentAs(
        sideDeadline.first.first! as DateTime,
      ),
      isTrue,
      reason: 'proj_protest.deadline mirrors result_unit_side.protest_deadline',
    );
  });

  test('two signatures with different outcomes: disagreement, both signatures '
      'listed, canonically sorted by person_id', () async {
    final (w, filedEventId) = await fileProtest();
    final protestId = await admin
        .execute(
          Sql.named(
            'select id::text from public.protest_case '
            'where filed_event_id = @e::uuid',
          ),
          parameters: {'e': filedEventId},
        )
        .then((r) => r.first.first! as String);

    final cred = await open();
    addTearDown(cred.close);
    await actAs(cred, w.id('u_cred'));
    final s1 = await submit(cred, _sign(w, protestId, 'upheld'));
    expect(s1['status'], 'accepted');

    final hj = await open();
    addTearDown(hj.close);
    await actAs(hj, w.id('u_hj'));
    final s2 = await submit(hj, _sign(w, protestId, 'rejected'));
    expect(s2['status'], 'accepted');

    final worker = await openAsWorker();
    addTearDown(worker.close);
    await WorkerLoop(
      PgStore(worker),
      epoch: epoch,
      coreVersion: 'core-protests-it',
    ).iterate();

    final row = await _protestRow(admin, filedEventId);
    expect(row, isNotNull);
    expect(row!['status'], 'disagreement');

    final personCred = await _personOf(admin, w.id('u_cred'));
    final personHj = await _personOf(admin, w.id('u_hj'));
    final expected =
        [
          {
            'person_id': personCred,
            'outcome': 'upheld',
            'event_id': s1['event_id'],
          },
          {
            'person_id': personHj,
            'outcome': 'rejected',
            'event_id': s2['event_id'],
          },
        ]..sort(
          (a, b) =>
              (a['person_id']! as String).compareTo(b['person_id']! as String),
        );
    expect(row['signatures'], expected);
  });

  test(
    're-signing with the outcome the other board member already gave '
    'decides the protest, keeping only the latest signature per person',
    () async {
      final (w, filedEventId) = await fileProtest();
      final protestId = await admin
          .execute(
            Sql.named(
              'select id::text from public.protest_case '
              'where filed_event_id = @e::uuid',
            ),
            parameters: {'e': filedEventId},
          )
          .then((r) => r.first.first! as String);

      final cred = await open();
      addTearDown(cred.close);
      await actAs(cred, w.id('u_cred'));
      await submit(cred, _sign(w, protestId, 'upheld'));

      final hj = await open();
      addTearDown(hj.close);
      await actAs(hj, w.id('u_hj'));
      final hjSignature = await submit(hj, _sign(w, protestId, 'rejected'));

      // Переподпись: тот же credentials_chair соглашается с исходом
      // head_judge — обе роли коллегии теперь за 'rejected', кворум all
      // решает.
      final resign = await submit(cred, _sign(w, protestId, 'rejected'));
      expect(resign['status'], 'accepted');

      final worker = await openAsWorker();
      addTearDown(worker.close);
      await WorkerLoop(
        PgStore(worker),
        epoch: epoch,
        coreVersion: 'core-protests-it',
      ).iterate();

      final row = await _protestRow(admin, filedEventId);
      expect(row, isNotNull);
      expect(row!['status'], 'decided');

      final personCred = await _personOf(admin, w.id('u_cred'));
      final personHj = await _personOf(admin, w.id('u_hj'));
      final expected =
          [
            {
              'person_id': personCred,
              'outcome': 'rejected',
              'event_id': resign['event_id'],
            },
            {
              'person_id': personHj,
              'outcome': 'rejected',
              'event_id': hjSignature['event_id'],
            },
          ]..sort(
            (a, b) => (a['person_id']! as String).compareTo(
              b['person_id']! as String,
            ),
          );
      // Ровно одна подпись на человека (последняя) — не три сырых события:
      // credentials_chair подписывал дважды ('upheld', затем 'rejected'),
      // только вторая должна попасть в список (§7 доп. подпроекта 3, задача
      // 13: «последние подписи по людям»).
      expect(row['signatures'], hasLength(2));
      expect(row['signatures'], expected);
    },
  );
}
