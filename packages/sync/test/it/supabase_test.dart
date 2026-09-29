import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:nysana_core/nysana_core.dart' as core;
import 'package:nysana_sync/nysana_sync.dart';
import 'package:postgres/postgres.dart';
import 'package:supabase/supabase.dart' show PostgrestException;
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'support/local.dart';

/// Полный препарат дисциплины (квалификация + сетка на выбывание) для
/// сценариев, которым нужен реальный `bracket.single_elimination@1`, не
/// только квалификация (I3).
final _puta = core.altynOrdaPresetDrafts
    .firstWhere((d) => d.key == 'puta')
    .params;

void main() {
  late LocalSupabase sb;
  late SyncWorld w;

  setUpAll(() async => sb = await LocalSupabase.open());
  tearDownAll(() => sb.close());
  setUp(() async => w = await SyncWorld.create(sb));

  Future<OutboxEntry> stopTimer(SyncEngine engine) => engine.record(
    stageId: w.id('s1'),
    type: 'timer.stopped',
    payload: const {},
  );

  test('register, start work, send and receive, duplicate', () async {
    await w.forceStart();
    final d = await deviceFor(sb, w, w.timer, scope: w.timerScope);
    final engine = d.engine;
    expect(await engine.stage(w.id('s1')), isNotNull);
    final e = await stopTimer(engine);
    final r = await engine.runOnce();
    expect(r.offline, isFalse);
    expect(
      r.acked.single.serverStatus,
      const ServerStatus(IngestStatus.accepted),
    );
    expect(r.clockOffset!.abs(), lessThan(const Duration(seconds: 5)));
    final got = await engine.stage(w.id('s1'));
    expect(got!.events.map((x) => x.eventId), contains(e.eventId));

    // повтор того же конверта — duplicate с исходным статусом
    final again = await d.transport.submit(w.timer.id, [e.envelope]);
    expect(again.single.status, 'duplicate');
    expect(
      again.single.finalStatus,
      const ServerStatus(IngestStatus.accepted, duplicate: true),
    );
    await d.close();
  });

  test(
    'a lease revoked by the head judge arrives through the channel',
    () async {
      await w.forceStart();
      final d = await deviceFor(sb, w, w.timer, scope: w.timerScope);
      final engine = d.engine;
      final reports = <CycleReport>[];
      final sub = engine.reports.listen(reports.add);
      await engine.start();
      await _until(() => reports.isNotEmpty);
      // канал успевает подписаться
      await Future<void>.delayed(const Duration(seconds: 2));
      final lease = (await engine.leases.lease(w.timer.id, w.tournamentId))!;
      final hj = await sb.signIn(w.headJudge);
      await hj.rpc<void>('revoke_lease', params: {'p_lease': lease.id});
      await _until(() => reports.any((r) => r.access?.leaseRevoked ?? false));
      final change = reports.lastWhere((r) => r.access?.leaseRevoked ?? false);
      expect(change.access!.revokedBy, w.headJudge.id);
      await expectLater(stopTimer(engine), throwsA(isA<InputClosed>()));
      await engine.stop();
      await sub.cancel();
      await hj.dispose();
      await d.close();
    },
  );

  test('a revoked device drains into quarantine while the JWT lives', () async {
    await w.forceStart();
    final d = await deviceFor(sb, w, w.timer, scope: w.timerScope);
    final (engine, store) = (d.engine, d.store);
    await stopTimer(engine);
    final device = (await engine.leases.device(w.timer.id))!.deviceId;
    final hj = await sb.signIn(w.headJudge);
    await hj.rpc<void>('revoke_device', params: {'p_device': device});
    final r = await engine.runOnce();
    expect(r.acked.single.serverStatus!.reason, 'device_revoked');
    expect(r.revocation[w.timer.id], RevocationStep.wiped);
    expect(await store.outbox(), isEmpty);
    await hj.dispose();
    await d.close();
  });

  test('after revocation only a fresh credential sign-in registers a new '
      'device (I4)', () async {
    await w.forceStart();
    final d = await deviceFor(sb, w, w.timer, scope: w.timerScope);
    final engine = d.engine;
    await stopTimer(engine);
    final device = (await engine.leases.device(w.timer.id))!.deviceId;
    final hj = await sb.signIn(w.headJudge);
    await hj.rpc<void>('revoke_device', params: {'p_device': device});
    final r = await engine.runOnce();
    expect(r.revocation[w.timer.id], RevocationStep.wiped);

    // Клиент держит ту же сессию (её JWT ещё жив): движок не пытается...
    Future<Lease> again() => engine.signIn(
      w.timer.id,
      scope: w.timerScope,
      deviceLabel: 'IT tablet',
      platform: 'android',
    );
    await expectLater(again(), throwsA(isA<FreshSignInRequired>()));
    // ...а сервер и не позволил бы: его отказ (42501) транспорт
    // переводит в тот же FreshSignInRequired.
    await expectLater(
      d.transport.registerDevice(
        w.timer.id,
        'bypass',
        'android',
        signingKey: (await generateSigningKey()).publicKey,
      ),
      throwsA(
        isA<FreshSignInRequired>().having(
          (e) => e.userId,
          'userId',
          w.timer.id,
        ),
      ),
    );
    final devices = await sb.rows(
      'select count(*)::int as n from public.device where user_id = @u::uuid',
      {'u': w.timer.id},
    );
    expect(devices.single['n'], 1, reason: 'no device from the old session');

    // Новый вход с учётными данными — новая сессия.
    await d.client.auth.signInWithPassword(
      email: w.timer.email,
      password: w.timer.password,
    );
    d.transport.attach(w.timer.id, d.client);
    final lease = await again();
    expect(lease.deviceId, isNot(device));
    await stopTimer(engine);
    final r2 = await engine.runOnce();
    expect(r2.acked.single.serverStatus!.status, IngestStatus.accepted);
    await hj.dispose();
    await d.close();
  });

  test('start_work on a revoked device is refused, not misread as offline '
      '(I2)', () async {
    await w.forceStart();
    final d = await deviceFor(sb, w, w.timer, scope: w.timerScope);
    final device = (await d.engine.leases.device(w.timer.id))!.deviceId;
    final hj = await sb.signIn(w.headJudge);
    await hj.rpc<void>('revoke_device', params: {'p_device': device});

    // start_work rejects a revoked device with a real Postgres error code
    // (42501, not_authorized) — not an HTTP status. That must surface as
    // a refusal so the engine can react to the revocation, not be
    // misclassified as the transport being offline (which would just
    // silently retry later and never explain the revocation).
    await expectLater(
      d.engine.leases.startWork(w.timer.id, w.tournamentId, w.timerScope),
      throwsA(isA<StartWorkRefused>()),
    );
    await hj.dispose();
    await d.close();
  });

  test(
    'export, head-judge import into quarantine, device resend duplicate',
    () async {
      await w.forceStart();
      final keys = await generateExportKeyPair();
      await sb.admin.execute(
        Sql.named(
          'update public.organization set export_public_key = @k where id = @o::uuid',
        ),
        parameters: {'k': keys.publicKey, 'o': w.id('org')},
      );
      final d = await deviceFor(sb, w, w.timer, scope: w.timerScope);
      final (engine, store) = (d.engine, d.store);
      final e = await stopTimer(engine);
      final file = await exportQueue(
        store,
        const SystemClock(),
        tournamentId: w.tournamentId,
        deviceId: (await engine.leases.device(w.timer.id))!.deviceId,
      );
      // Главный судья проверяет подписи по ключам устройств с сервера.
      final hj = await sb.signIn(w.headJudge);
      final opened = await openExport(
        file,
        keys.privateKey,
        keys: SupabaseDeviceKeys(hj),
      );
      expect(opened.rejected, isEmpty);
      expect(opened.events.single.envelope['event_id'], e.eventId);
      expect(opened.events.single.deviceRevoked, isFalse);

      final imported = await hj.rpc<List<dynamic>>(
        'submit_events',
        params: {'p_batch': opened.importEnvelopes()},
      );
      expect((imported.single as Map)['status'], 'quarantined');
      expect((imported.single as Map)['reason'], 'manual_import');

      final r = await engine.runOnce();
      expect(
        r.acked.single.serverStatus,
        const ServerStatus(
          IngestStatus.quarantined,
          reason: 'manual_import',
          duplicate: true,
        ),
      );
      await hj.dispose();
      await d.close();
    },
  );

  test('a forged author in an export file is rejected by the server-held '
      'device keys (I5)', () async {
    await w.forceStart();
    final keys = await generateExportKeyPair();
    // Ключ организации читает любой сотрудник — в том числе нападающий.
    await sb.admin.execute(
      Sql.named(
        'update public.organization set export_public_key = @k where id = @o::uuid',
      ),
      parameters: {'k': keys.publicKey, 'o': w.id('org')},
    );
    final victim = await deviceFor(sb, w, w.timer, scope: w.timerScope);
    final attacker = await deviceFor(
      sb,
      w,
      w.judge,
      scope: const {
        'targets': [1, 2],
      },
    );
    final genuine = await stopTimer(victim.engine);
    final own = await stopTimer(attacker.engine);
    final attackerDevice = (await attacker.engine.leases.device(
      w.judge.id,
    ))!.deviceId;
    final attackerSeed = (await attacker.engine.leases.signingSeed(
      w.judge.id,
      attackerDevice,
    ))!;
    // Своё событие нападающий выдаёт за событие жертвы, подписав своим
    // ключом — иначе подписать нечем.
    final claimed = {...own.envelope, 'author_user_id': w.timer.id}
      ..remove(signatureField);
    final forged = {
      ...claimed,
      signatureField: await signEnvelope(claimed, attackerSeed),
    };
    final file = await seal(
      utf8.encode(
        jsonEncode({
          'format': exportFormat,
          'device_id': attackerDevice,
          'tournament_id': w.tournamentId,
          'exported_at': DateTime.now().toUtc().toIso8601String(),
          'events': [genuine.envelope, forged],
        }),
      ),
      keys.publicKey,
    );

    // Проверять может только тот, кто разбирает карантин.
    final judgeClient = await sb.signIn(w.judge);
    await expectLater(
      openExport(file, keys.privateKey, keys: SupabaseDeviceKeys(judgeClient)),
      throwsA(isA<PostgrestException>()),
    );

    final hj = await sb.signIn(w.headJudge);
    // Устройство жертвы потом отозвано: её подпись остаётся верной.
    await hj.rpc<void>(
      'revoke_device',
      params: {
        'p_device': (await victim.engine.leases.device(w.timer.id))!.deviceId,
      },
    );
    final opened = await openExport(
      file,
      keys.privateKey,
      keys: SupabaseDeviceKeys(hj),
    );
    expect(opened.events.single.envelope['event_id'], genuine.eventId);
    expect(opened.events.single.deviceRevoked, isTrue);
    expect(opened.rejected.single.reason, 'author_mismatch');
    expect(opened.rejected.single.envelope['event_id'], own.eventId);
    expect(opened.importEnvelopes().map((e) => e['event_id']), [
      genuine.eventId,
    ]);

    await judgeClient.dispose();
    await hj.dispose();
    await victim.close();
    await attacker.close();
  });

  test('two devices of one judge see each other', () async {
    await w.forceStart();
    final da0 = await deviceFor(sb, w, w.timer, scope: w.timerScope);
    final db0 = await deviceFor(sb, w, w.timer, scope: w.timerScope);
    final (a, b) = (da0.engine, db0.engine);
    final da = (await a.leases.device(w.timer.id))!.deviceId;
    final db = (await b.leases.device(w.timer.id))!.deviceId;
    expect(da, isNot(db));
    final ea = await stopTimer(a);
    final eb = await stopTimer(b);
    // оба начинают с client_seq 1 — уникальность по (device_id, client_seq)
    expect([ea.clientSeq, eb.clientSeq], [1, 1]);
    await a.runOnce();
    await b.runOnce();
    await a.runOnce();
    for (final engine in [a, b]) {
      final ids = (await engine.stage(
        w.id('s1'),
      ))!.events.map((x) => x.eventId);
      expect(ids, containsAll([ea.eventId, eb.eventId]));
    }
    await da0.close();
    await db0.close();
  });

  test('stage data reloads once stage.started arrives, not only at sign-in '
      '(I3)', () async {
    // Дисциплина с реальной сеткой (не голая квалификация): нужен именно
    // случай "снимок дисциплины есть, но матчей раунда 1 ещё нет", а не
    // "у дисциплины вовсе нет сетки".
    await sb.admin.execute(
      Sql.named(
        'update public.tournament_discipline set params = @p::jsonb '
        'where id = @id::uuid',
      ),
      parameters: {'p': jsonEncode(_puta), 'id': w.id('td')},
    );
    // Продлевать аренду в этом тесте не должно быть повода: иначе
    // renewIfDue сам вызовет loadScope и замаскирует I3. lease_day_end_local
    // + lease_grace иначе могли бы подвести черту уже совсем скоро — время
    // прогона теста не должно на это влиять.
    await sb.admin.execute(
      Sql.named(
        "update public.tournament set settings = settings || "
        "'{\"lease_grace\": \"720 hours\"}'::jsonb where id = @t::uuid",
      ),
      parameters: {'t': w.tournamentId},
    );
    // Сертифицированная квалификация и её посев (как записал бы воркер) —
    // stage.started сетки требует их (previous_stage_not_certified,
    // seeds_mismatch).
    await sb.admin.execute(
      Sql.named(
        "update public.stage set lifecycle = 'certified' "
        'where id = @s::uuid',
      ),
      parameters: {'s': w.id('s1')},
    );
    await sb.admin.execute(
      Sql.named('''
insert into public.proj_standing
  (stage_id, entry_id, tournament_id, rank, qualified, seed, computed_at_seq, core_version)
values
  (@s::uuid, @e1::uuid, @t::uuid, 1, true, 1, 0, 'test'),
  (@s::uuid, @e2::uuid, @t::uuid, 2, true, 2, 0, 'test'),
  (@s::uuid, @e3::uuid, @t::uuid, 3, true, 3, 0, 'test'),
  (@s::uuid, @e4::uuid, @t::uuid, 4, true, 4, 0, 'test')'''),
      parameters: {
        's': w.id('s1'),
        't': w.tournamentId,
        'e1': w.id('e1'),
        'e2': w.id('e2'),
        'e3': w.id('e3'),
        'e4': w.id('e4'),
      },
    );

    // Судья входит и получает снимок области ДО того, как этап сетки
    // фактически начат.
    final d = await deviceFor(
      sb,
      w,
      w.judge,
      scope: const {
        'targets': [1, 2],
      },
    );
    final engine = d.engine;
    final before = await engine.stage(w.id('s2'));
    expect(before, isNotNull);
    expect(
      before!.error,
      isNotNull,
      reason:
          'sanity: an elimination stage cannot fold before it started '
          '(no round-1 matches yet) — this is the pre-existing, correct '
          'state the bug then never recovers from',
    );

    final hj = await sb.signIn(w.headJudge);
    final matches = [
      {'match_id': _uuid(), 'kind': 'main', 'round': 1, 'position': 1},
      {'match_id': _uuid(), 'kind': 'main', 'round': 1, 'position': 2},
      {'match_id': _uuid(), 'kind': 'main', 'round': 2, 'position': 1},
      {'match_id': _uuid(), 'kind': 'third', 'round': 2, 'position': 1},
    ];
    final started = await hj.rpc<List<dynamic>>(
      'submit_events',
      params: {
        'p_batch': [
          {
            'event_id': _uuid(),
            'tournament_id': w.tournamentId,
            'stage_id': w.id('s2'),
            'type': 'stage.started',
            'source': 'device',
            'payload': {
              'entries': [
                {'entry_id': w.id('e1'), 'target_no': 1, 'position': 'A'},
                {'entry_id': w.id('e4'), 'target_no': 1, 'position': 'B'},
                {'entry_id': w.id('e2'), 'target_no': 2, 'position': 'A'},
                {'entry_id': w.id('e3'), 'target_no': 2, 'position': 'B'},
              ],
              'seeds': [w.id('e1'), w.id('e2'), w.id('e3'), w.id('e4')],
              'matches': matches,
            },
          },
        ],
      },
    );
    expect((started.single as Map)['status'], 'accepted', reason: '$started');

    // Один обычный цикл движка — не новая аренда и не её продление:
    // локальные данные этапа должны обновиться сразу же, как только
    // пришёл stage.started.
    final r = await engine.runOnce();
    expect(r.offline, isFalse);
    final after = await engine.stage(w.id('s2'));
    expect(
      after!.error,
      isNull,
      reason:
          'stage data must reload once stage.started arrives, without '
          'waiting for a new lease: ${after.error}',
    );

    await hj.dispose();
    await d.close();
  });

  test('the worker catches up and the unit becomes server_confirmed', () async {
    await sb.admin.execute(
      Sql.named(
        'update public.tournament_discipline set params = @p::jsonb '
        'where id = @id::uuid',
      ),
      parameters: {'p': jsonEncode(_discipline), 'id': w.id('td')},
    );
    final hj = await sb.signIn(w.headJudge);
    final started = await hj.rpc<List<dynamic>>(
      'submit_events',
      params: {
        'p_batch': [
          {
            'event_id': _uuid(),
            'tournament_id': w.tournamentId,
            'stage_id': w.id('s1'),
            'type': 'stage.started',
            'source': 'device',
            'payload': {
              'entries': [
                for (final (e, t, p) in [
                  ('e1', 1, 'A'),
                  ('e2', 1, 'B'),
                  ('e3', 2, 'A'),
                  ('e4', 2, 'B'),
                ])
                  {'entry_id': w.id(e), 'target_no': t, 'position': p},
              ],
            },
          },
        ],
      },
    );
    expect((started.single as Map)['status'], 'accepted', reason: '$started');

    final d = await deviceFor(
      sb,
      w,
      w.judge,
      scope: const {
        'targets': [1, 2],
      },
    );
    final engine = d.engine;
    final e = await engine.record(
      stageId: w.id('s1'),
      type: 'score.entered',
      payload: {
        'subject': {'subject': 'end', 'entry_id': w.id('e1'), 'end': 1},
        'value': {'kind': 'total', 'total': 2},
      },
    );
    final r = await engine.runOnce();
    expect(
      r.acked.single.serverStatus!.status,
      IngestStatus.accepted,
      reason: '${r.acked.single.serverStatus}',
    );
    final key = 'end:${w.id('e1')}:1';
    var local = (await engine.stage(w.id('s1')))!;
    expect(local.error, isNull);
    expect(unitStatus(local, key), ScreenStatus.unofficial);

    final worker = await _startWorker();
    try {
      final unitId = local.unitIdByKey[key]!;
      List<ServerUnitScore> rows = const [];
      await _until(() async {
        rows = await d.transport.unitScores(w.judge.id, w.tournamentId, [
          unitId,
        ]);
        return rows.isNotEmpty;
      }, timeout: const Duration(seconds: 60));
      local = (await engine.stage(w.id('s1')))!;
      expect(
        unitStatus(local, key, server: rows.single),
        ScreenStatus.serverConfirmed,
      );
      final unit = unitStatus(local, key, server: rows.single);
      expect(
        eventStatus((await d.store.outboxEntry(e.eventId))!, unit: unit),
        ScreenStatus.serverConfirmed,
      );
    } finally {
      worker.kill();
      await worker.exitCode;
      await hj.dispose();
      await d.close();
    }
  });
}

const _discipline = {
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
    },
  ],
};

String _uuid() => const Uuid().v4();

Future<Process> _startWorker() => Process.start(
  'dart',
  ['run', 'bin/worker.dart'],
  workingDirectory: '../../server/worker',
  environment: {
    'NYSANA_DB_URL':
        'postgres://postgres:${Platform.environment['NYSANA_DB_PASSWORD'] ?? 'postgres'}'
        '@${Platform.environment['NYSANA_DB_HOST'] ?? '127.0.0.1'}:'
        '${Platform.environment['NYSANA_DB_PORT'] ?? '54322'}/postgres',
    'NYSANA_HTTP_PORT': '0',
    'NYSANA_POLL_MS': '50',
    'NYSANA_WORKER_HOLDER': 'sync-it',
  },
);

Future<void> _until(
  FutureOr<bool> Function() done, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (!await done()) {
    if (DateTime.now().isAfter(end)) fail('condition not reached');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}
