import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:postgres/postgres.dart';

final _rnd = Random.secure();

/// Случайный uuid v4 для event_id.
String uuid() {
  final b = List<int>.generate(16, (_) => _rnd.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

/// Подключение от имени `postgres` (админ): создание мира, помощники pgTAP,
/// `submit_events` от имени пользователей турнира (`actAs`).
Future<Connection> open() => Connection.open(
  Endpoint(
    host: Platform.environment['NYSANA_DB_HOST'] ?? '127.0.0.1',
    port: int.parse(Platform.environment['NYSANA_DB_PORT'] ?? '54322'),
    database: 'postgres',
    username: 'postgres',
    password: Platform.environment['NYSANA_DB_PASSWORD'] ?? 'postgres',
  ),
  settings: const ConnectionSettings(sslMode: SslMode.disable),
);

/// Отдельная сессия от имени воркера (§5.1): `nysana_worker_login` без
/// пароля локально — здесь просто `set role nysana_worker` поверх
/// `postgres`, как указано в задании (в проде — отдельная роль `LOGIN`).
Future<Connection> openAsWorker() async {
  final c = await open();
  await c.execute('set role nysana_worker');
  return c;
}

Future<void> installHelpers(Connection c) async {
  final sql = File(
    '../../supabase/tests/_support/helpers.psql',
  ).readAsStringSync();
  await c.execute(sql, queryMode: QueryMode.simple);
  // helpers.psql grants the service roles USAGE on `extensions` for pgTAP
  // (rolled back with a pgTAP transaction). Here it runs outside a
  // transaction: take it back so the ITs run with production's privileges.
  await c.execute(
    'revoke usage on schema extensions from nysana_import, nysana_worker',
  );
}

Future<void> dropHelpers(Connection c) async {
  await c.execute('drop schema if exists tests cascade');
}

final class World {
  World(this.ids);
  final Map<String, Object?> ids;
  String id(String key) => ids[key]! as String;
}

Future<World> newWorld(Connection admin) async {
  final r = await admin.execute("select tests.world('it')::text");
  return World(jsonDecode(r.first.first! as String) as Map<String, Object?>);
}

/// Сессия от имени пользователя: claims на уровне сессии и роль authenticated.
Future<void> actAs(Connection c, String user) async {
  await c.execute('reset role');
  await c.execute(
    Sql.named("select set_config('request.jwt.claims', @c, false)"),
    parameters: {
      'c': jsonEncode({
        'sub': user,
        'role': 'authenticated',
        'session_id': user,
      }),
    },
  );
  await c.execute('set role authenticated');
}

/// submit_events возвращает jsonb-массив ответов (по одному на событие);
/// для одиночного события в тестах берём первый элемент. [c] — `Session`
/// (не только `Connection`), чтобы submit работал и внутри `runTx`.
Future<Map<String, Object?>> submit(
  Session c,
  Map<String, Object?> event,
) async {
  final r = await c.execute(
    Sql.named('select public.submit_events(@b::jsonb)::text'),
    parameters: {
      'b': jsonEncode([event]),
    },
  );
  final list = jsonDecode(r.first.first! as String) as List<Object?>;
  return list.first! as Map<String, Object?>;
}

Map<String, Object?> ev(
  World w,
  String type,
  String stage,
  Map<String, Object?> payload,
) => {
  'event_id': uuid(),
  'tournament_id': w.id('t'),
  'stage_id': w.id(stage),
  'type': type,
  'source': 'device',
  'payload': payload,
};

Map<String, Object?> endScore(String entry, int end) => {
  'subject': {'subject': 'end', 'entry_id': entry, 'end': end},
  'value': {'kind': 'total', 'total': 5},
};

Map<String, Object?> endSubject(String entry, int end) => {
  'subject': {'subject': 'end', 'entry_id': entry, 'end': end},
};

/// `tests.raw_event` (helpers.psql): строка журнала мимо триггера приёма —
/// прямой контроль над `ingest_status` для тестов store. Автор всегда
/// `u_hj` мира `a` (см. helpers.psql); `tests.world('a')` должен быть вызван
/// один раз в сессии [c] раньше.
Future<String> rawEvent(
  Connection c,
  String stageId,
  String type, {
  Map<String, Object?> extra = const {},
}) async {
  final r = await c.execute(
    Sql.named('select tests.raw_event(@type, @s::uuid, @extra::jsonb)::text'),
    parameters: {'type': type, 's': stageId, 'extra': jsonEncode(extra)},
  );
  return r.first.first! as String;
}

/// Строка журнала мимо триггера приёма, для держателя открытой транзакции
/// (§14 «падение посреди записи» — сценарий с горизонтом): в отличие от
/// [rawEvent] (`tests.raw_event`, который `alter table ... disable trigger`
/// — берёт ACCESS EXCLUSIVE на `event_log` до конца транзакции и блокирует
/// все остальные сессии), здесь — `set local session_replication_role`
/// (действует только на текущую транзакцию/сессию, без блокировки таблицы).
/// Автор — `u_hj` мира [w] (не завязано на мир `a`). Только для
/// суперпользователя (`open()`).
Future<String> insertEventBypassingTrigger(
  Session c,
  World w,
  String stageId, {
  String ingestStatus = 'accepted',
}) async {
  final id = uuid();
  await c.execute('''
    set local session_replication_role = replica;
    insert into public.event_log (
      event_id, tournament_id, org_id, stage_id, author_user_id, author_person_id,
      source, type, payload, payload_hash, effective_at, server_received_at,
      ingest_status, level, seq, tx_id)
    select '$id'::uuid, t.id, t.org_id, '$stageId'::uuid, u.id, u.person_id,
           'device', 'score.entered', '{}'::jsonb, '\\x00'::bytea, now(), now(),
           '$ingestStatus'::public.ingest_status, 'unit',
           nextval('public.event_log_seq_seq'), pg_current_xact_id()
    from public.tournament t, public.app_user u
    where t.id = '${w.id('t')}'::uuid and u.id = '${w.id('u_hj')}'::uuid;
  ''', queryMode: QueryMode.simple);
  return id;
}
