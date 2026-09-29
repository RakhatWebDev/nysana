import 'dart:convert';

import 'package:nysana_core/nysana_core.dart' show canonicalJson, coreVersion;
import 'package:nysana_worker/src/loop.dart';
import 'package:nysana_worker/src/model.dart';
import 'package:nysana_worker/src/pg_store.dart';
import 'package:nysana_worker/src/projection.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'db.dart';

/// Квалификация 2×1 стрела (ввод суммой, 0–3) и сетка на 4 с матчем за 3-е
/// место (1 раунд по 1 стреле): достаточно для равенства на границе посева,
/// жребия, сетки и итоговых мест при коротком сценарии.
Map<String, Object?> e2eDiscipline() => {
  'stages': [
    {
      'format': 'qualification.ends@1',
      'params': {
        'ends': 2,
        'arrows_per_end': 1,
        'arrow_values': [0, 1, 2, 3],
        'input': 'end_total',
        'entry_mode': 'single',
        'tiebreak': [
          {'kind': 'total'},
        ],
      },
      'advance': {'count_from': 'bracket_size', 'boundary_tie': 'resolve'},
    },
    {
      'format': 'bracket.single_elimination@1',
      'params': {
        'bracket_size': {'kind': 'fixed', 'size': 4},
        'third_place': true,
        'byes': 'top_seeds',
        'dsq_effect': 'annul_all',
        'protest_window': {'duration_s': 1800, 'anchor': 'match_completed'},
        'match': {
          'format': 'match.cumulative@1',
          'params': {
            'rounds': 1,
            'arrows_per_round': 1,
            'arrow_values': [0, 1, 2, 3],
            'input': 'end_total',
            'entry_mode': 'single',
            'shootoff': [
              {'kind': 'closest_to_center', 'measure': 'judged'},
            ],
          },
        },
      },
    },
  ],
};

/// Таблицы проекций (§7), которые сверяет [projectionSnapshot].
const _tables = [
  'proj_unit_score',
  'proj_standing',
  'proj_match',
  'proj_bracket_slot',
  'proj_final_ranking',
  'proj_team_standing',
  'proj_protest',
  'proj_stage_status',
];

/// Метаданные прохода, не содержимое (см. `projection.diffStage`), и курсор
/// турнира в `proj_stage_status` — зависит от того, когда писали.
const _volatile = {
  'computed_at_seq',
  'core_version',
  'cursor_tx',
  'cursor_seq',
};

/// Все строки проекций турнира [tournamentId] без метаданных прохода — для
/// сравнения двух независимых сборок (два воркера, пересборка с нуля).
Future<Map<String, Set<String>>> projectionSnapshot(
  Connection admin,
  String tournamentId,
) async {
  final out = <String, Set<String>>{};
  for (final t in _tables) {
    final r = await admin.execute(
      Sql.named(
        'select to_jsonb(p)::text from public.$t p '
        'where p.tournament_id = @t::uuid',
      ),
      parameters: {'t': tournamentId},
    );
    out[t] = {
      for (final row in r)
        canonicalJson({
          for (final e
              in (jsonDecode(row.first! as String) as Map<String, Object?>)
                  .entries)
            if (!_volatile.contains(e.key)) e.key: e.value,
        }),
    };
  }
  return out;
}

/// Сквозной сценарий на мире `tests.world` (задача 15): отправка событий от
/// ролей турнира через `submit_events`, воркер, сверка.
final class E2e {
  E2e._(this.admin, this.w, this._actors, this.judgeAll);

  final Connection admin;
  final World w;
  final Map<String, Connection> _actors;

  /// Судья обеих мишеней (`tests.world` даёт по одной на судью).
  final String judgeAll;

  static Future<E2e> create(Connection admin) async {
    final w = await newWorld(admin);
    await admin.execute(
      Sql.named(
        'update public.tournament_discipline set params = @p::jsonb '
        'where id = @id::uuid',
      ),
      parameters: {'p': jsonEncode(e2eDiscipline()), 'id': w.id('td')},
    );
    final judge = await admin.execute(
      Sql.named('''
select u::text from tests.new_user('u_jall') u,
  lateral tests.assign(@t::uuid, u, 'judge', '{"targets": [1, 2]}')
'''),
      parameters: {'t': w.id('t')},
    );
    return E2e._(admin, w, {}, judge.first.first! as String);
  }

  Future<void> close() async {
    for (final c in _actors.values) {
      await c.close();
    }
  }

  Future<Connection> _as(String userId) async {
    final existing = _actors[userId];
    if (existing != null) return existing;
    final c = await open();
    await actAs(c, userId);
    return _actors[userId] = c;
  }

  /// `submit_events` от [user] (ключ мира или uuid); ответ триггера приёма.
  Future<Map<String, Object?>> send(
    String user,
    String type,
    Map<String, Object?> payload, {
    String? stage,
    Map<String, Object?> extra = const {},
  }) async {
    final userId = w.ids.containsKey(user) ? w.id(user) : user;
    return submit(await _as(userId), {
      'event_id': uuid(),
      'tournament_id': w.id('t'),
      'stage_id': ?(stage == null ? null : w.id(stage)),
      'type': type,
      'source': 'device',
      'payload': payload,
      ...extra,
    });
  }

  /// [send], ожидая `accepted`; возвращает `event_id`.
  Future<String> ok(
    String user,
    String type,
    Map<String, Object?> payload, {
    String? stage,
    Map<String, Object?> extra = const {},
  }) async {
    final r = await send(user, type, payload, stage: stage, extra: extra);
    expect(r['status'], 'accepted', reason: '$type: $r');
    return r['event_id']! as String;
  }

  Future<List<Map<String, Object?>>> rows(
    String sql, [
    Map<String, Object?> params = const {},
  ]) async {
    final r = await admin.execute(Sql.named(sql), parameters: params);
    return [for (final row in r) row.toColumnMap()];
  }

  /// Один воркер на эпохе [epoch] догоняет журнал турнира.
  Future<void> catchUp(PgStore store, int epoch) async {
    final loop = WorkerLoop(store, epoch: epoch, coreVersion: coreVersion);
    await loop.iterate();
    // Второй проход — нечего делать: всё уже ниже горизонта и записано.
    await loop.iterate();
  }

  /// Проекции каждого начатого этапа турнира = свёртка с нуля по
  /// `admittedEventsOfStage` (Review Focus 3): пустой диф и те же флаги и
  /// ошибка в `proj_stage_status`.
  Future<void> expectParity(PgStore store, String phase) async {
    final stages = await store.stagesOfTournament(w.id('t'));
    var checked = 0;
    for (final s in stages) {
      final inputs = await store.stageInputs(s.stageId);
      if (inputs == null) continue;
      checked++;
      final fresh = await computeProjectionSet(
        store,
        inputs,
        stages,
        coreVersion: coreVersion,
      );
      final current = await store.currentProjections(s.stageId);
      final diff = diffStage(
        fresh,
        current,
        tournamentId: w.id('t'),
        cursor: const Cursor('0', 0),
      );
      expect(diff.upserts, isEmpty, reason: '$phase ${s.kind}: upserts');
      expect(diff.deletes, isEmpty, reason: '$phase ${s.kind}: deletes');
      final status = current['proj_stage_status'];
      expect(status, hasLength(1), reason: '$phase ${s.kind}: status row');
      expect(
        canonicalJson(status.single['flags']),
        canonicalJson(diff.flags),
        reason: '$phase ${s.kind}: flags',
      );
      expect(status.single['error'], diff.error, reason: '$phase: error');
    }
    expect(checked, greaterThan(0), reason: '$phase: no started stage');
  }

  // --- сценарий

  Map<String, Object?> _end(String entry, int end) => {
    'subject': 'end',
    'entry_id': w.id(entry),
    'end': end,
  };

  /// Подход [entry]/[end] = [total] судьёй [judgeAll]; возвращает `event_id`.
  Future<String> enter(String entry, int end, int total) =>
      ok(judgeAll, 'score.entered', {
        'subject': _end(entry, end),
        'value': {'kind': 'total', 'total': total},
      }, stage: 's1');

  Future<String> submitEnd(String entry, int end) => ok(
    judgeAll,
    'score.submitted',
    {'subject': _end(entry, end)},
    stage: 's1',
  );

  /// Исправление подхода до сдачи — тем же судьёй, поверх [target].
  Future<String> correct(String target, int total) => ok(
    judgeAll,
    'score.corrected',
    {
      'value': {'kind': 'total', 'total': total},
      'reason_code': 'typo',
    },
    stage: 's1',
    extra: {'supersedes_event_id': target},
  );

  /// Подход, загруженный главным судьёй из очереди судьи (§6.8) — в
  /// карантин `manual_import`; возвращает `event_id`.
  Future<String> importToQuarantine(String entry, int end, int total) async {
    final r = await send(
      'u_hj',
      'score.entered',
      {
        'subject': _end(entry, end),
        'value': {'kind': 'total', 'total': total},
      },
      stage: 's1',
      extra: {'source': 'manual_import', 'author_user_id': judgeAll},
    );
    expect(r['status'], 'quarantined', reason: 'manual import: $r');
    return r['event_id']! as String;
  }

  /// `public.draw_lots` главного судьи по всем группам равных этапа [stage],
  /// которые записал воркер (`proj_standing.tie_group`).
  Future<List<String>> drawLots(String stage) async {
    final groups = await rows(
      'select distinct tie_group from public.proj_standing '
      'where stage_id = @s::uuid and tie_group is not null order by 1',
      {'s': w.id(stage)},
    );
    final keys = [for (final g in groups) g['tie_group']! as String];
    if (keys.isEmpty) return keys;
    final c = await _as(w.id('u_hj'));
    final r = await c.execute(
      Sql.named('select public.draw_lots(@s::uuid, @k::text[])::text'),
      parameters: {'s': w.id(stage), 'k': keys},
    );
    final res = jsonDecode(r.first.first! as String) as Map<String, Object?>;
    expect(res['status'], 'accepted', reason: 'draw_lots: $res');
    return keys;
  }

  /// Окна протестов этапа уже закрыты (§2.5): сдвиг дедлайнов в прошлое
  /// вместо ожидания 30 минут.
  Future<void> closeProtestWindows(String stage) => admin.execute(
    Sql.named(
      'update public.result_unit_side s '
      "set protest_deadline = now() - interval '1 minute' "
      'from public.result_unit u where u.id = s.unit_id '
      'and u.stage_id = @s::uuid and s.protest_deadline is not null',
    ),
    parameters: {'s': w.id(stage)},
  );

  /// Матчи этапа [stage], как их записал воркер.
  Future<List<Map<String, Object?>>> matches(String stage) => rows(
    'select m.id::text as match_id, m.kind, m.round, m.position, '
    'pm.entry1::text as entry1, pm.entry2::text as entry2, '
    'pm.winner_entry::text as winner, pm.status '
    'from public.match m left join public.proj_match pm on pm.match_id = m.id '
    'where m.stage_id = @s::uuid order by m.round, m.kind, m.position',
    {'s': w.id(stage)},
  );

  /// Матч [m]: по раунду на сторону (сторона 1 — [side1], 2 — [side2]),
  /// сдача и `match.completed`.
  Future<void> playMatch(Map<String, Object?> m, int side1, int side2) async {
    for (final (side, entry, total) in [
      (1, m['entry1'], side1),
      (2, m['entry2'], side2),
    ]) {
      final subject = {
        'subject': 'round',
        'match_id': m['match_id'],
        'round': 1,
        'side': side,
        'entry_id': entry,
      };
      await ok(judgeAll, 'score.entered', {
        'subject': subject,
        'value': {'kind': 'total', 'total': total},
      }, stage: 's2');
      await ok(judgeAll, 'score.submitted', {'subject': subject}, stage: 's2');
    }
    await ok(judgeAll, 'match.completed', {
      'match_id': m['match_id'],
    }, stage: 's2');
  }

  /// `proj_standing.total` этапа, по `'<этап>:<ключ заявки>'`.
  Future<Map<String, int?>> standing(String stage) async {
    final keyOf = {
      for (final e in w.ids.entries)
        if (e.key.startsWith('e')) e.value: e.key,
    };
    return {
      for (final r in await rows(
        'select entry_id::text as e, total from public.proj_standing '
        'where stage_id = @s::uuid',
        {'s': w.id(stage)},
      ))
        '$stage:${keyOf[r['e']]}': r['total'] as int?,
    };
  }

  Future<List<String>> flags(String stage) async {
    final r = await rows(
      'select flags from public.proj_stage_status where stage_id = @s::uuid',
      {'s': w.id(stage)},
    );
    return [for (final f in r.single['flags']! as List<Object?>) f! as String];
  }

  /// Посев сертифицированной квалификации — `entry_id` по порядку `seed`.
  Future<List<String>> seeds(String stage) async => [
    for (final r in await rows(
      'select entry_id::text as e from public.proj_standing '
      'where stage_id = @s::uuid and seed is not null order by seed',
      {'s': w.id(stage)},
    ))
      r['e']! as String,
  ];

  Future<List<Map<String, Object?>>> finalRanking() => rows(
    'select entry_id::text as e, place from public.proj_final_ranking '
    'where competition_id = @c::uuid order by place, entry_id',
    {'c': w.id('comp')},
  );

  /// Ждёт, пока фоновый воркер догонит журнал турнира: `worker_cursor` на
  /// последнем непротиворечивом событии (курсор двигается только после
  /// записи всех грязных этапов, §5.2 шаг 6).
  Future<void> waitCaughtUp({
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      final r = await rows(
        '''
select coalesce((c.cursor_tx, c.cursor_seq) >= (l.tx_id, l.seq), false) as done
from (select tx_id, seq from public.event_log
      where tournament_id = @t::uuid and ingest_status <> 'rejected'
      order by tx_id desc, seq desc limit 1) l
left join public.worker_cursor c on c.tournament_id = @t::uuid
''',
        {'t': w.id('t')},
      );
      if (r.single['done'] == true) return;
      if (DateTime.now().isAfter(deadline)) {
        fail('the worker did not catch up with tournament ${w.id('t')}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Всё, что воркер записал для турнира, — удаляется мимо `proj_guard`
  /// (`session_replication_role = replica`), вместе с `worker_cursor`:
  /// следующий главный воркер пересобирает турнир с нуля.
  Future<void> wipeProjections() => admin.runTx((tx) async {
    await tx.execute('set local session_replication_role = replica');
    for (final t in [
      'proj_unit_score',
      'proj_standing',
      'proj_match',
      'proj_bracket_slot',
      'proj_final_ranking',
      'proj_team_standing',
      'proj_protest',
      'proj_stage_status',
      'worker_cursor',
    ]) {
      await tx.execute(
        Sql.named('delete from public.$t where tournament_id = @t::uuid'),
        parameters: {'t': w.id('t')},
      );
    }
  });
}

/// Сквозной сценарий задачи 15 на мире [s]: квалификация с исправлениями,
/// карантином и выпуском, равенство и жребий, закрытие ввода, валидация,
/// сертификация, старт сетки со сверкой посева, матчи, `bracket.override`,
/// итоговые места. После каждой фазы — [phase] (воркер догоняет, сверка).
Future<void> runScenario(
  E2e s,
  Future<void> Function(String name) phase,
) async {
  // Квалификация стартует со снимком мест.
  await s.ok('u_hj', 'stage.started', {
    'entries': [
      for (final (e, t, p) in [
        ('e1', 1, 'A'),
        ('e2', 1, 'B'),
        ('e3', 2, 'A'),
        ('e4', 2, 'B'),
      ])
        {'entry_id': s.w.id(e), 'target_no': t, 'position': p},
    ],
  }, stage: 's1');
  await phase('qualification started');

  // Подходы с исправлениями; e1/2 — из очереди судьи, в карантине.
  await s.enter('e1', 1, 3);
  final quarantined = await s.importToQuarantine('e1', 2, 3);
  await s.enter('e2', 1, 2);
  await s.enter('e2', 2, 2);
  final typo = await s.enter('e3', 1, 3);
  await s.correct(typo, 2);
  await s.enter('e3', 2, 2);
  await s.enter('e4', 1, 1);
  final wrong = await s.enter('e4', 2, 3);
  await s.correct(wrong, 0);
  for (final (e, end) in [
    ('e1', 1),
    ('e2', 1),
    ('e2', 2),
    ('e3', 1),
    ('e3', 2),
    ('e4', 1),
    ('e4', 2),
  ]) {
    await s.submitEnd(e, end);
  }
  await phase('qualification scored, one end in quarantine');
  expect(await s.standing('s1'), {
    's1:e1': 3,
    's1:e2': 4,
    's1:e3': 4,
    's1:e4': 1,
  });

  // Выпуск из карантина: подход занимает своё исходное место.
  final resolution = await s.ok('u_hj', 'quarantine.resolved', {
    'outcome': 'accept',
    'event_ids': [quarantined],
  });
  await s.submitEnd('e1', 2);
  await phase('quarantine released');
  expect((await s.standing('s1'))['s1:e1'], 6);

  // e2 и e3 равны (4) на посеве 2/3 — флаг, жребий.
  expect(await s.flags('s1'), contains(startsWith('tie_unresolved')));
  expect(await s.drawLots('s1'), hasLength(1));
  await phase('lots drawn');
  expect(await s.flags('s1'), isNot(contains(startsWith('tie_unresolved'))));

  // Закрытие ввода, валидация, сертификация.
  await s.ok('u_hj', 'stage.scoring_closed', {}, stage: 's1');
  await s.closeProtestWindows('s1');
  await phase('scoring closed');
  await s.ok('u_hj', 'stage.validated', {}, stage: 's1');
  // Подпись тоже проверяет актуальность: воркер должен увидеть валидацию.
  await phase('qualification validated');
  await s.ok('u_td', 'stage.certified', {}, stage: 's1');
  await phase('qualification certified');

  // Сетка: посев сверяется с сертифицированной квалификацией.
  final seeds = await s.seeds('s1');
  expect(seeds, hasLength(4));
  await s.ok('u_hj', 'stage.started', {
    'entries': [
      for (final (i, t, p) in [
        (0, 1, 'A'),
        (3, 1, 'B'),
        (1, 2, 'A'),
        (2, 2, 'B'),
      ])
        {'entry_id': seeds[i], 'target_no': t, 'position': p},
    ],
    'seeds': seeds,
    'matches': [
      for (final (k, r, p) in [
        ('main', 1, 1),
        ('main', 1, 2),
        ('main', 2, 1),
        ('third', 2, 1),
      ])
        {'match_id': uuid(), 'kind': k, 'round': r, 'position': p},
    ],
  }, stage: 's2');
  await phase('bracket started');

  // Полуфиналы: побеждает сторона 1.
  for (final m in (await s.matches('s2')).where((m) => m['round'] == 1)) {
    await s.playMatch(m, 3, 1);
  }
  await phase('semifinals');

  // Решение жюри: во втором полуфинале прошла сторона 2.
  final semi2 = (await s.matches(
    's2',
  )).firstWhere((m) => m['round'] == 1 && m['position'] == 2);
  final finalMatch = (await s.matches(
    's2',
  )).firstWhere((m) => m['kind'] == 'main' && m['round'] == 2);
  final third = (await s.matches('s2')).firstWhere((m) => m['kind'] == 'third');
  // Проигравший переходит в финал, прежний победитель — в матч за 3-е.
  for (final (m, entry) in [
    (finalMatch, semi2['entry2']),
    (third, semi2['entry1']),
  ]) {
    await s.ok(
      'u_hj',
      'bracket.override',
      {
        'match_id': m['match_id'],
        'side': 2,
        'entry_id': entry,
        'reason_code': 'jury_decision',
      },
      stage: 's2',
      extra: {'authority_ref': resolution},
    );
  }
  await phase('bracket override');
  expect(await s.flags('s2'), isEmpty);

  for (final m in (await s.matches('s2')).where((m) => m['round'] == 2)) {
    await s.playMatch(m, 3, 1);
  }
  await phase('finals');
  final ranking = await s.finalRanking();
  expect([for (final r in ranking) r['place']], [1, 2, 3, 4]);
  // В финалах побеждает сторона 1: второе место — тот, кого провело жюри.
  expect(ranking[1]['e'], semi2['entry2']);
}
