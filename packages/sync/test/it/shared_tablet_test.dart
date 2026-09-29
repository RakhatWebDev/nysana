import 'package:http/http.dart' as http;
import 'package:nysana_sync/nysana_sync.dart';
import 'package:supabase/supabase.dart';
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

  /// Планшет с одним общим клиентом: A (хронометрист) вошёл и поставил
  /// событие в очередь, секрет его сессии — в хранилище (как при настоящей
  /// смене пользователя, до входа B).
  Future<
    ({
      SupabaseClient client,
      SupabaseTransport transport,
      SyncEngine engine,
      MemoryStore store,
      OutboxEntry queued,
    })
  >
  tablet({http.Client? httpClient}) async {
    await w.forceStart();
    final vault = MemoryVault();
    final store = MemoryStore();
    final client = SupabaseClient(
      sb.url,
      sb.anonKey,
      httpClient: httpClient,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await client.auth.signInWithPassword(
      email: w.timer.email,
      password: w.timer.password,
    );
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
    await engine.signIn(
      w.timer.id,
      scope: w.timerScope,
      deviceLabel: 'shared tablet',
      platform: 'android',
    );
    final queued = await engine.record(
      stageId: w.id('s1'),
      type: 'timer.stopped',
      payload: const {},
    );
    // Как и должно быть при настоящей смене пользователя на общем
    // планшете (§5): секрет сессии A сохраняется в SessionVault для
    // фоновой досылки — ДО того, как этот же объект client входит под B.
    await vault.save(w.timer.id, SupabaseTransport.secretOf(client));
    return (
      client: client,
      transport: transport,
      engine: engine,
      store: store,
      queued: queued,
    );
  }

  Future<void> signInB(SupabaseClient client) => client.auth.signInWithPassword(
    email: w.judge.email,
    password: w.judge.password,
  );

  Future<void> expectAcceptedAsA(FlushReport report, OutboxEntry e) async {
    expect(
      report.acked.map((x) => x.eventId),
      contains(e.eventId),
      reason: "A's event must get a real server status, not be dropped",
    );
    final acked = report.acked.singleWhere((x) => x.eventId == e.eventId);
    expect(
      acked.serverStatus!.status,
      IngestStatus.accepted,
      reason:
          "A's event must be accepted under A's own identity, not "
          "rejected as not_authorized because it went out under B's "
          'session: ${acked.serverStatus}',
    );
    final rows = await sb.rows(
      'select author_user_id from public.event_log where event_id = @id::uuid',
      {'id': e.eventId},
    );
    expect(rows.single['author_user_id'], w.timer.id);
  }

  test(
    'user A queued events survive user B signing into the same shared client',
    () async {
      final t = await tablet();
      await signInB(t.client);
      t.transport.attach(w.judge.id, t.client);

      // Заход отправки для очереди A (как в репро ревьюера): не полный
      // цикл движка (это увело бы в перечитывание прав, свой отдельный
      // путь той же ошибки), а именно отправка — C1 в чистом виде.
      final report = await t.engine.sender.flush(authors: {w.timer.id});
      await expectAcceptedAsA(report, t.queued);

      await t.transport.close();
      await t.client.dispose();
    },
  );

  test('B signed in on the shared client without attach(B): the session '
      'check in the transport alone keeps A on A', () async {
    final t = await tablet();
    // Приложение вошло под B в тот же клиент, но transport.attach(B) не
    // вызвало: запись A в транспорте всё ещё указывает на этот объект.
    await signInB(t.client);

    final report = await t.engine.sender.flush(authors: {w.timer.id});
    await expectAcceptedAsA(report, t.queued);

    await t.transport.close();
    await t.client.dispose();
  });

  test("B signs in while A's batch is in flight: the answer is discarded "
      'and the batch is resent under A', () async {
    final hook = _SwitchDuring();
    final t = await tablet(httpClient: hook);
    // Вход B завершается уже после проверки клиента транспортом, но до
    // чтения токена при отправке (supabase-dart читает токен в момент
    // отправки): запрос `submit_events` уходит с токеном B.
    hook.arm('/rpc/submit_events', () async {
      await signInB(t.client);
      return t.client.auth.currentSession!.accessToken;
    });

    final first = await t.engine.sender.flush(authors: {w.timer.id});
    expect(hook.fired, isTrue, reason: 'sanity: the race was exercised');
    expect(
      first.acked,
      isEmpty,
      reason:
          'an answer to a batch sent under a session that is no longer '
          "the author's must not be recorded: "
          '${[for (final a in first.acked) a.serverStatus]}',
    );
    expect(first.failed, isTrue);
    expect(
      (await t.store.outboxEntry(t.queued.eventId))!.sendState,
      SendState.pending,
    );

    // Следующий проход (после задержки повтора) поднимает собственную
    // сессию A из хранилища.
    await Future<void>.delayed(Sender.minDelay * 2);
    final second = await t.engine.sender.flush(authors: {w.timer.id});
    await expectAcceptedAsA(second, t.queued);

    await t.transport.close();
    await t.client.dispose();
  });

  test("B signs in while A's pull is in flight: the page is dropped, A's "
      'cursor stays, and A receives everything next time', () async {
    final hook = _SwitchDuring();
    final t = await tablet(httpClient: hook);
    // Событие A принято сервером — в журнале есть что получать.
    await expectAcceptedAsA(
      await t.engine.sender.flush(authors: {w.timer.id}),
      t.queued,
    );
    final before = await t.store.cursor(w.tournamentId, w.timer.id);
    hook.arm('/rpc/events_since', () async {
      await signInB(t.client);
      return t.client.auth.currentSession!.accessToken;
    });

    final first = await t.engine.receiver.pull(w.timer.id, w.tournamentId);
    expect(hook.fired, isTrue, reason: 'sanity: the race was exercised');
    expect(first.failed, isTrue);
    expect(first.events, isEmpty);
    expect(
      await t.store.cursor(w.tournamentId, w.timer.id),
      before,
      reason: "a page read under B's session must not move A's cursor",
    );

    // Следующий заход — под собственной сессией A из хранилища.
    final second = await t.engine.receiver.pull(w.timer.id, w.tournamentId);
    expect(second.failed, isFalse);
    expect(second.events.map((e) => e.eventId), contains(t.queued.eventId));
    expect(await t.store.event(t.queued.eventId), isNotNull);

    await t.transport.close();
    await t.client.dispose();
  });

  test("B signs in while A's rights are re-read: never read as a revoked "
      'device', () async {
    final hook = _SwitchDuring();
    final t = await tablet(httpClient: hook);
    final device = (await t.engine.leases.device(w.timer.id))!.deviceId;
    // Устройство A под сессией B не видно (RLS: только свои устройства).
    hook.arm('/rest/v1/device', () async {
      await signInB(t.client);
      return t.client.auth.currentSession!.accessToken;
    });
    Object? outcome;
    try {
      outcome = await t.transport.readAccess(
        w.timer.id,
        w.tournamentId,
        device,
      );
    } on Object catch (e) {
      outcome = e;
    }
    expect(hook.fired, isTrue, reason: 'sanity: the race was exercised');
    expect(
      outcome,
      isA<TransportUnavailable>(),
      reason:
          'rights read partly under B must not be reported: '
          '${outcome is AccessSnapshot ? 'deviceRevoked=${outcome.deviceRevoked}' : outcome}',
    );
    // Следующее чтение — под сессией A: устройство не отозвано.
    final again = await t.transport.readAccess(
      w.timer.id,
      w.tournamentId,
      device,
    );
    expect(again.deviceRevoked, isFalse);

    await t.transport.close();
    await t.client.dispose();
  });
}

/// HTTP-клиент под `SupabaseClient`: один раз, на первом запросе, чей путь
/// кончается на взведённый суффикс, выполняет взведённое действие (вход B
/// в тот же клиент) и отправляет запрос с токеном, который оно вернуло, —
/// как если бы supabase-dart прочитал токен уже после входа B.
final class _SwitchDuring extends http.BaseClient {
  final _inner = http.Client();
  Future<String> Function()? _action;
  String _path = '';
  bool fired = false;

  void arm(String pathSuffix, Future<String> Function() action) {
    _path = pathSuffix;
    _action = action;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final action = _action;
    if (action != null && request.url.path.endsWith(_path)) {
      _action = null;
      fired = true;
      final token = await action();
      request.headers['Authorization'] = 'Bearer $token';
    }
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}
