import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import 'support/local.dart';

/// C1 (Critical, final-review-findings.md): на общем планшете, когда пользователь
/// B входит в тот же объект `SupabaseClient`, что уже держит сессию A, очередь A
/// не должна уйти на сервер под чужой личностью и быть отклонена `not_authorized`
/// навсегда — она должна досылаться под собственной сессией A из `SessionVault`.
void main() {
  late LocalSupabase sb;
  late SyncWorld w;

  setUpAll(() async => sb = await LocalSupabase.open());
  tearDownAll(() => sb.close());
  setUp(() async => w = await SyncWorld.create(sb));

  test(
    'user A queued events survive user B signing into the same shared client',
    () async {
      await w.forceStart();

      final vault = MemoryVault();
      final store = MemoryStore();
      final client = await sb.signIn(w.timer);
      final transport = SupabaseTransport(
        url: sb.url,
        anonKey: sb.anonKey,
        vault: vault,
      )..attach(w.timer.id, client);
      final engine = SyncEngine(
        tournamentId: w.tournamentId,
        store: store,
        transport: transport,
        vault: vault,
        pollInterval: const Duration(hours: 1),
      );

      // A входит и ставит событие в очередь, но ещё не успевает его отправить.
      await engine.signIn(
        w.timer.id,
        scope: w.timerScope,
        deviceLabel: 'shared tablet',
        platform: 'android',
      );
      final e = await engine.record(
        stageId: w.id('s1'),
        type: 'timer.stopped',
        payload: const {},
      );

      // Как и должно быть при настоящей смене пользователя на общем
      // планшете (§5): секрет сессии A сохраняется в SessionVault для
      // фоновой досылки — ДО того, как этот же объект client входит под B.
      await vault.save(w.timer.id, SupabaseTransport.secretOf(client));
      await client.auth.signInWithPassword(
        email: w.judge.email,
        password: w.judge.password,
      );
      transport.attach(w.judge.id, client);

      // Заход отправки для очереди A (как в репро ревьюера): не полный
      // цикл движка (это увело бы в перечитывание прав, свой отдельный
      // путь той же ошибки), а именно отправка — C1 в чистом виде.
      final report = await engine.sender.flush(authors: {w.timer.id});

      expect(
        report.acked.map((x) => x.eventId),
        contains(e.eventId),
        reason:
            'A\'s event must get a real server status, not be silently '
            'dropped',
      );
      final acked = report.acked.singleWhere((x) => x.eventId == e.eventId);
      expect(
        acked.serverStatus,
        const ServerStatus(IngestStatus.accepted),
        reason:
            'A\'s event must be accepted under A\'s own identity, not '
            'rejected as not_authorized because it went out under B\'s '
            'session',
      );

      final rows = await sb.rows(
        'select author_user_id from public.event_log where event_id = @id::uuid',
        {'id': e.eventId},
      );
      expect(rows.single['author_user_id'], w.timer.id);

      await transport.close();
      await client.dispose();
    },
  );
}
