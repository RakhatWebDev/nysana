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
/// для одиночного события в тестах берём первый элемент.
Future<Map<String, Object?>> submit(
  Connection c,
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
