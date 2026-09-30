import 'dart:convert';
import 'dart:io';

import 'package:nysana_sync/nysana_sync.dart';
import 'package:postgres/postgres.dart';
import 'package:supabase/supabase.dart';
import 'package:uuid/uuid.dart';

/// Локальный Supabase (`npx supabase start`): адрес и ключи — из окружения
/// (`NYSANA_API_URL`, `NYSANA_ANON_KEY`, `NYSANA_SERVICE_ROLE_KEY`) или из
/// `npx supabase status -o env` в корне репозитория.
final class LocalSupabase {
  LocalSupabase._(this.url, this.anonKey, this.serviceKey, this.admin);

  final String url;
  final String anonKey;
  final String serviceKey;

  /// Соединение postgres для подготовки мира (`tests.*`).
  final Connection admin;
  final _http = HttpClient();

  static Future<LocalSupabase> open() async {
    var env = Platform.environment;
    if (env['NYSANA_API_URL'] == null) {
      final r = await Process.run('npx', [
        'supabase',
        'status',
        '-o',
        'env',
      ], workingDirectory: '../..');
      env = {
        for (final line in LineSplitter.split(r.stdout as String))
          if (line.contains('='))
            'NYSANA_${line.substring(0, line.indexOf('='))}': line
                .substring(line.indexOf('=') + 1)
                .replaceAll('"', ''),
      };
    }
    final admin = await Connection.open(
      Endpoint(
        host: Platform.environment['NYSANA_DB_HOST'] ?? '127.0.0.1',
        port: int.parse(Platform.environment['NYSANA_DB_PORT'] ?? '54322'),
        database: 'postgres',
        username: 'postgres',
        password: Platform.environment['NYSANA_DB_PASSWORD'] ?? 'postgres',
      ),
      settings: const ConnectionSettings(sslMode: SslMode.disable),
    );
    await admin.execute(
      File('../../supabase/tests/_support/helpers.psql').readAsStringSync(),
      queryMode: QueryMode.simple,
    );
    // helpers.psql grants the service roles USAGE on `extensions` for pgTAP
    // (rolled back with a pgTAP transaction). Here it runs outside a
    // transaction: take it back so the ITs run with production's privileges.
    await admin.execute(
      'revoke usage on schema extensions from nysana_import, nysana_worker',
    );
    return LocalSupabase._(
      env['NYSANA_API_URL']!,
      env['NYSANA_ANON_KEY']!,
      env['NYSANA_SERVICE_ROLE_KEY']!,
      admin,
    );
  }

  Future<void> close() async {
    _http.close();
    await admin.execute('drop schema if exists tests cascade');
    await admin.close();
  }

  /// Настоящий пользователь Auth с паролем, персоной и `app_user`.
  Future<AuthUser> newUser(String label) async {
    final email = '$label-${const Uuid().v4()}@sync.test';
    const password = 'sync-it-password';
    final req = await _http.postUrl(Uri.parse('$url/auth/v1/admin/users'));
    req.headers
      ..set('apikey', serviceKey)
      ..set('authorization', 'Bearer $serviceKey')
      ..contentType = ContentType.json;
    req.write(
      jsonEncode({'email': email, 'password': password, 'email_confirm': true}),
    );
    final res = await req.close();
    final body = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
    if (res.statusCode >= 300) throw StateError('create user: $body');
    final id = body['id'] as String;
    await admin.execute(
      Sql.named('''
with p as (insert into public.person (family_name, given_name)
           values (@l, @l) returning id)
insert into public.app_user (id, person_id) select @id::uuid, id from p'''),
      parameters: {'l': label, 'id': id},
    );
    return AuthUser(id, email, password);
  }

  /// Вход пользователя: клиент с живой сессией.
  Future<SupabaseClient> signIn(AuthUser u) async {
    final c = SupabaseClient(
      url,
      anonKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await c.auth.signInWithPassword(email: u.email, password: u.password);
    return c;
  }

  Future<List<Map<String, dynamic>>> rows(
    String sql, [
    Map<String, Object?> params = const {},
  ]) async {
    final r = await admin.execute(Sql.named(sql), parameters: params);
    return [for (final row in r) row.toColumnMap()];
  }
}

final class AuthUser {
  const AuthUser(this.id, this.email, this.password);
  final String id;
  final String email;
  final String password;
}

/// Мир `tests.world` с настоящими пользователями: судья-хронометрист
/// (timer.* на этапе квалификации), судья обеих мишеней и главный судья.
final class SyncWorld {
  SyncWorld._(this.sb, this.ids, this.timer, this.judge, this.headJudge);

  final LocalSupabase sb;
  final Map<String, Object?> ids;
  final AuthUser timer;
  final AuthUser judge;
  final AuthUser headJudge;

  String id(String key) => ids[key]! as String;
  String get tournamentId => id('t');

  static Future<SyncWorld> create(LocalSupabase sb, {String? name}) async {
    final w = await sb.rows("select tests.world(@n)::text as w", {
      'n': name ?? 'sync${DateTime.now().microsecondsSinceEpoch}',
    });
    final ids = jsonDecode(w.single['w'] as String) as Map<String, Object?>;
    final timer = await sb.newUser('timer');
    final judge = await sb.newUser('judge');
    final hj = await sb.newUser('hj');
    Future<void> assign(AuthUser u, String role, Map<String, Object?> scope) =>
        sb.admin.execute(
          Sql.named('select tests.assign(@t::uuid, @u::uuid, @r, @s::jsonb)'),
          parameters: {
            't': ids['t'],
            'u': u.id,
            'r': role,
            's': jsonEncode(scope),
          },
        );
    await assign(timer, 'timekeeper', {
      'disciplines': [ids['td']],
    });
    await assign(judge, 'judge', {
      'targets': [1, 2],
    });
    await assign(hj, 'head_judge', {});
    return SyncWorld._(sb, ids, timer, judge, hj);
  }

  Map<String, Object?> get timerScope => {
    'disciplines': [id('td')],
  };

  /// Этап квалификации начат в обход журнала (`tests.force_start`).
  Future<void> forceStart() => sb.admin.execute(
    Sql.named('select tests.force_start(@s::uuid)'),
    parameters: {'s': id('s1')},
  );
}

/// Планшет: движок на памяти и настоящем транспорте для пользователя.
final class Device {
  Device(this.engine, this.transport, this.client, this.store);
  final SyncEngine engine;
  final SupabaseTransport transport;
  final SupabaseClient client;
  final MemoryStore store;

  Future<void> close() async {
    await transport.close();
    await client.dispose();
  }
}

Future<Device> deviceFor(
  LocalSupabase sb,
  SyncWorld w,
  AuthUser u, {
  Map<String, Object?>? scope,
}) async {
  final vault = MemoryVault();
  final store = MemoryStore();
  final client = await sb.signIn(u);
  final transport = SupabaseTransport(
    url: sb.url,
    anonKey: sb.anonKey,
    vault: vault,
  )..attach(u.id, client);
  final engine = SyncEngine(
    tournamentId: w.tournamentId,
    store: store,
    transport: transport,
    vault: vault,
    pollInterval: const Duration(hours: 1),
  );
  await engine.signIn(
    u.id,
    scope: scope ?? const {},
    deviceLabel: 'IT tablet',
    platform: 'android',
  );
  return Device(engine, transport, client, store);
}
