import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

/// Запускает запрос и сообщает, завершился ли он к моменту проверки.
final class Pending<T> {
  Pending(this.future) {
    future.then((_) => done = true, onError: (Object _) => done = true);
  }
  final Future<T> future;
  bool done = false;
}

Future<void> pause() => Future<void>.delayed(const Duration(milliseconds: 400));

void main() {
  late Connection admin;
  late Connection a;
  late Connection b;

  setUpAll(() async {
    admin = await open();
    await installHelpers(admin);
  });
  tearDownAll(() async {
    await dropHelpers(admin);
    await admin.close();
  });
  setUp(() async {
    a = await open();
    b = await open();
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  /// Мир с начатой квалификацией, отправленным подходом e1, закрытым учётом
  /// очков (иначе stage.validated отвечает scoring_not_closed), закрытыми
  /// окнами протеста и свежей проекцией этапа (как после прохода воркера).
  Future<(World, String)> freshStage() async {
    final w = await newWorld(admin);
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );
    await actAs(a, w.id('u_j1'));
    final entered = ev(w, 'score.entered', 's1', endScore(w.id('e1'), 1));
    await submit(a, entered);
    await submit(a, ev(w, 'score.submitted', 's1', endSubject(w.id('e1'), 1)));
    // Ревью: stage.validated требует закрытого учёта очков — иначе
    // scoring_not_closed.
    await actAs(a, w.id('u_hj'));
    expect(
      (await submit(a, ev(w, 'stage.scoring_closed', 's1', {})))['status'],
      'accepted',
    );
    await admin.execute(
      Sql.named(
        '''
        update public.result_unit_side s set protest_deadline = now() - interval '1 minute'
        from public.result_unit u where u.id = s.unit_id and u.stage_id = @s::uuid''',
      ),
      parameters: {'s': w.id('s1')},
    );
    await admin.execute(
      Sql.named('''
        insert into public.proj_stage_status (stage_id, tournament_id, cursor_tx, cursor_seq,
          computed_at_stage_event_no, flags, computed_at_seq, core_version)
        select @s::uuid, @t::uuid, l.tx_id, l.seq, 0, '{}', l.seq, 'it'
        from public.event_log l where l.stage_id = @s::uuid
        order by l.tx_id desc, l.seq desc limit 1'''),
      parameters: {'s': w.id('s1'), 't': w.id('t')},
    );
    return (w, entered['event_id']! as String);
  }

  Map<String, Object?> correction(World w, String target) => {
    ...ev(w, 'score.corrected', 's1', {
      'value': {'kind': 'total', 'total': 4},
      'reason_code': 'typo',
    }),
    'supersedes_event_id': target,
  };

  test(
    'validation first: the concurrent correction waits and is rejected',
    () async {
      final (w, target) = await freshStage();
      await actAs(a, w.id('u_hj'));
      await actAs(b, w.id('u_hj'));
      await a.execute('begin');
      expect(
        (await submit(a, ev(w, 'stage.validated', 's1', {})))['status'],
        'accepted',
      );
      final corr = Pending(submit(b, correction(w, target)));
      await pause();
      expect(corr.done, isFalse, reason: 'correction waits for the stage lock');
      await a.execute('commit');
      final r = await corr.future;
      expect('${r['status']}:${r['reason']}', 'rejected:stage_not_open');
    },
  );

  test(
    'correction first: the concurrent validation waits and is not fresh',
    () async {
      final (w, target) = await freshStage();
      await actAs(a, w.id('u_hj'));
      await actAs(b, w.id('u_hj'));
      await b.execute('begin');
      expect((await submit(b, correction(w, target)))['status'], 'accepted');
      final val = Pending(submit(a, ev(w, 'stage.validated', 's1', {})));
      await pause();
      expect(
        val.done,
        isFalse,
        reason: 'validation waits for the correction to commit',
      );
      await b.execute('commit');
      final r = await val.future;
      expect('${r['status']}:${r['reason']}', 'rejected:not_fresh');
    },
  );

  test('scoring different units does not block', () async {
    final w = await newWorld(admin);
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );
    await actAs(a, w.id('u_j1'));
    await actAs(b, w.id('u_j2'));
    await b.execute("set lock_timeout = '500ms'");
    await a.execute('begin');
    await submit(a, ev(w, 'score.entered', 's1', endScore(w.id('e1'), 1)));
    final r = await submit(
      b,
      ev(w, 'score.entered', 's1', endScore(w.id('e3'), 1)),
    );
    expect(r['status'], 'accepted');
    await a.execute('commit');
  });

  test(
    'lock timeout answers retry and stores nothing; the retry passes',
    () async {
      final w = await newWorld(admin);
      await admin.execute(
        Sql.named('select tests.force_start(@s::uuid)'),
        parameters: {'s': w.id('s1')},
      );
      await actAs(b, w.id('u_j1'));
      await b.execute("set lock_timeout = '200ms'");
      await admin.execute('begin');
      await admin.execute(
        Sql.named('select 1 from public.stage where id = @s::uuid for update'),
        parameters: {'s': w.id('s1')},
      );
      final event = ev(w, 'score.entered', 's1', endScore(w.id('e1'), 1));
      final r = await submit(b, event);
      expect('${r['status']}:${r['reason']}', 'retry:lock_timeout');
      await admin.execute('rollback');
      final stored = await admin.execute(
        Sql.named(
          'select count(*) from public.event_log where event_id = @e::uuid',
        ),
        parameters: {'e': event['event_id']},
      );
      expect(stored.first.first, 0);
      expect((await submit(b, event))['status'], 'accepted');
    },
  );

  test(
    'unit_event_no has no holes after a rollback and no duplicates under contention',
    () async {
      final w = await newWorld(admin);
      await admin.execute(
        Sql.named('select tests.force_start(@s::uuid)'),
        parameters: {'s': w.id('s1')},
      );
      await actAs(a, w.id('u_j1'));
      await actAs(b, w.id('u_j1'));
      await a.execute('begin');
      await submit(a, ev(w, 'score.entered', 's1', endScore(w.id('e2'), 3)));
      await a.execute('rollback');
      await submit(b, ev(w, 'score.entered', 's1', endScore(w.id('e2'), 3)));
      await a.execute('begin');
      await submit(a, ev(w, 'score.entered', 's1', endScore(w.id('e2'), 3)));
      final second = Pending(
        submit(b, ev(w, 'score.entered', 's1', endScore(w.id('e2'), 3))),
      );
      await pause();
      expect(second.done, isFalse);
      await a.execute('commit');
      expect((await second.future)['status'], 'accepted');
      final nos = await admin.execute(
        Sql.named('''
        select array_agg(l.unit_event_no order by l.unit_event_no)::text
        from public.event_log l join public.result_unit u on u.id = l.unit_id
        where u.stage_id = @s::uuid and u.entry_id = @e::uuid and u.seq = 3'''),
        parameters: {'s': w.id('s1'), 'e': w.id('e2')},
      );
      expect(nos.first.first, '{1,2,3}');
    },
  );

  // Review Focus 5: два судьи на двух сторонах одного раунда
  test(
    'two judges on two sides of one round serialize without losing counters',
    () async {
      final w = await newWorld(admin);
      await admin.execute(
        Sql.named('''
        update public.target_assignment set target_no = 2, position = 'C'
        where entry_id = @e::uuid and stage_id = @s::uuid'''),
        parameters: {'e': w.id('e4'), 's': w.id('s2')},
      );
      await admin.execute(
        Sql.named('select tests.force_start(@s::uuid)'),
        parameters: {'s': w.id('s2')},
      );
      final m =
          (await admin.execute(
                Sql.named(
                  "select tests.match_id(@s::uuid, 'main', 1, 1)::text",
                ),
                parameters: {'s': w.id('s2')},
              )).first.first!
              as String;
      Map<String, Object?> side(int s, String entry) =>
          ev(w, 'score.entered', 's2', {
            'subject': {
              'subject': 'round',
              'match_id': m,
              'round': 1,
              'side': s,
              'entry_id': entry,
            },
            'value': {'kind': 'total', 'total': 9},
          });
      await actAs(a, w.id('u_j1'));
      await actAs(b, w.id('u_j2'));
      await a.execute('begin');
      expect((await submit(a, side(1, w.id('e1'))))['status'], 'accepted');
      final other = Pending(submit(b, side(2, w.id('e4'))));
      await pause();
      expect(
        other.done,
        isFalse,
        reason: 'both sides share one round unit, so the second judge waits',
      );
      await a.execute('commit');
      expect((await other.future)['status'], 'accepted');
      final nos = await admin.execute(
        Sql.named('''
        select array_agg(l.side || ':' || l.unit_event_no order by l.unit_event_no)::text
        from public.event_log l join public.result_unit u on u.id = l.unit_id
        where u.match_id = @m::uuid and u.kind = 'round' '''),
        parameters: {'m': m},
      );
      expect(nos.first.first, '{1:1,2:2}');
    },
  );

  // Ревью: два конкурентных timer.started на одном этапе (две сессии, первая
  // держит транзакцию открытой) — сериализация блокировкой этапа (lock_class
  // timer), без взаимной блокировки, с последовательными stage_event_no.
  test(
    'two concurrent timer.started on the same stage serialize without deadlock',
    () async {
      final w = await newWorld(admin);
      await admin.execute(
        Sql.named('select tests.force_start(@s::uuid)'),
        parameters: {'s': w.id('s1')},
      );
      await actAs(a, w.id('u_time'));
      await actAs(b, w.id('u_time'));
      Map<String, Object?> timer() =>
          ev(w, 'timer.started', 's1', {'duration_s': 60, 'phase': 'end'});
      await a.execute('begin');
      expect((await submit(a, timer()))['status'], 'accepted');
      final other = Pending(submit(b, timer()));
      await pause();
      expect(
        other.done,
        isFalse,
        reason: 'the second timer.started waits for the stage lock',
      );
      await a.execute('commit');
      final r = await other.future;
      expect(r['status'], 'accepted', reason: 'no deadlock: $r');
      final nos = await admin.execute(
        Sql.named(
          '''
        select array_agg(stage_event_no order by stage_event_no)::text
        from public.event_log where stage_id = @s::uuid and type = 'timer.started' ''',
        ),
        parameters: {'s': w.id('s1')},
      );
      expect(nos.first.first, '{1,2}');
    },
  );

  /// Устройство хронометриста с истёкшей арендой: его события — в карантин.
  Future<(String, String)> expiredLease(World w) async {
    final d =
        (await admin.execute(
              Sql.named('select tests.device(@u::uuid)::text'),
              parameters: {'u': w.id('u_time')},
            )).first.first!
            as String;
    final l =
        (await admin.execute(
              Sql.named('''
        select tests.lease(@u::uuid, @d::uuid,
          jsonb_build_object('disciplines', jsonb_build_array(@td::text)),
          '30 seconds', 'it')::text'''),
              parameters: {'u': w.id('u_time'), 'd': d, 'td': w.id('td')},
            )).first.first!
            as String;
    return (d, l);
  }

  Future<String> quarantinedTimer(
    Connection c,
    World w,
    (String, String) dl,
    String stage,
    int seq,
  ) async {
    final e = {
      ...ev(w, 'timer.stopped', stage, {}),
      'device_id': dl.$1,
      'lease_id': dl.$2,
      'client_seq': seq,
    };
    final r = await submit(c, e);
    expect('${r['status']}:${r['reason']}', 'quarantined:lease_expired');
    return e['event_id']! as String;
  }

  Map<String, Object?> resolve(World w, List<String> ids) => {
    'event_id': uuid(),
    'tournament_id': w.id('t'),
    'type': 'quarantine.resolved',
    'source': 'device',
    'payload': {'outcome': 'accept', 'event_ids': ids},
  };

  Future<int> outcomes(List<String> ids) async {
    final r = await admin.execute(
      Sql.named('''
        select count(*)::int from public.quarantine_outcome
        where event_id = any (@ids::uuid[])'''),
      parameters: {'ids': ids},
    );
    return r.first.first! as int;
  }

  test(
    'two overlapping bulk resolutions lock stages in stage_id order and resolve each event once',
    () async {
      final w = await newWorld(admin);
      final dl = await expiredLease(w);
      await actAs(a, w.id('u_time'));
      final q1 = await quarantinedTimer(a, w, dl, 's1', 1);
      final q2 = await quarantinedTimer(a, w, dl, 's2', 2);
      final q3 = await quarantinedTimer(a, w, dl, 's1', 3);
      final q4 = await quarantinedTimer(a, w, dl, 's2', 4);
      await actAs(a, w.id('u_hj'));
      await actAs(b, w.id('u_hj'));
      await a.execute('begin');
      // Порядок в запросе обратный порядку этапов: блокировки всё равно по stage_id.
      expect((await submit(a, resolve(w, [q2, q1])))['status'], 'accepted');
      final other = Pending(submit(b, resolve(w, [q4, q1, q3])));
      await pause();
      expect(
        other.done,
        isFalse,
        reason: 'the second resolution waits for the stage locks',
      );
      await a.execute('commit');
      final r = await other.future;
      expect(r['status'], 'accepted', reason: 'no deadlock: $r');
      expect(
        await outcomes([q1, q2, q3, q4]),
        4,
        reason: 'every event resolved exactly once',
      );
    },
  );

  Future<(World, String)> validatedWithQuarantine() async {
    final (w, _) = await freshStage();
    await actAs(a, w.id('u_hj'));
    expect(
      (await submit(a, ev(w, 'stage.validated', 's1', {})))['status'],
      'accepted',
    );
    final dl = await expiredLease(w);
    await actAs(a, w.id('u_time'));
    final q = await quarantinedTimer(a, w, dl, 's1', 1);
    return (w, q);
  }

  Future<String> lifecycle(World w) async =>
      (await admin.execute(
            Sql.named(
              'select lifecycle::text from public.stage where id = @s::uuid',
            ),
            parameters: {'s': w.id('s1')},
          )).first.first!
          as String;

  test(
    'resolution first: certification waits and does not pass over the quarantined event',
    () async {
      final (w, q) = await validatedWithQuarantine();
      await actAs(a, w.id('u_hj'));
      await actAs(b, w.id('u_td'));
      await a.execute('begin');
      expect((await submit(a, resolve(w, [q])))['status'], 'accepted');
      final cert = Pending(submit(b, ev(w, 'stage.certified', 's1', {})));
      await pause();
      expect(
        cert.done,
        isFalse,
        reason: 'certification waits for the resolution',
      );
      await a.execute('commit');
      final r = await cert.future;
      expect('${r['status']}:${r['reason']}', 'rejected:not_fresh');
      expect(await lifecycle(w), 'validated');
    },
  );

  test(
    'certification first: it is refused, the resolution waits and then passes',
    () async {
      final (w, q) = await validatedWithQuarantine();
      await actAs(a, w.id('u_hj'));
      await actAs(b, w.id('u_td'));
      await b.execute('begin');
      final cert = await submit(b, ev(w, 'stage.certified', 's1', {}));
      expect('${cert['status']}:${cert['reason']}', 'rejected:not_fresh');
      final res = Pending(submit(a, resolve(w, [q])));
      await pause();
      expect(
        res.done,
        isFalse,
        reason: 'the resolution waits for the stage lock',
      );
      await b.execute('commit');
      expect((await res.future)['status'], 'accepted');
      expect(await outcomes([q]), 1);
      expect(await lifecycle(w), 'validated');
    },
  );
}
