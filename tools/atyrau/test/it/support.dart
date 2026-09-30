import 'dart:io';
import 'dart:math';

import 'package:atyrau/src/cli.dart' show defaultDbUrl;
import 'package:atyrau/src/import/session.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

/// Database URL of the integration tests (local Supabase stack).
final itDbUrl = Platform.environment['NYSANA_DB_URL'] ?? defaultDbUrl;

/// Admin connection (`postgres`): test fixtures and assertions only; the
/// import itself never writes through it.
Future<Connection> openAdmin() async {
  final c = await openDb(itDbUrl);
  addTearDown(c.close);
  return c;
}

final _rnd = Random.secure();

/// A tournament slug unique to this test run, so repeated local runs do not
/// meet the previous run's (deterministic) ids.
String uniqueSlug(String tag) =>
    'it-$tag-${List.generate(8, (_) => _rnd.nextInt(16).toRadixString(16)).join()}';

/// The importing operator: an `auth.users` row, a `person` (a code, no name)
/// and an `app_user` linked to it — what an operator account has.
Future<String> createOperator(Connection admin) async {
  final r = await admin.execute('''
with u as (
  insert into auth.users (id, email, aud, role)
  values (gen_random_uuid(), 'importer-' || gen_random_uuid() || '@test.local',
          'authenticated', 'authenticated')
  returning id),
p as (
  insert into public.person (family_name, given_name)
  select 'OP-' || left(u.id::text, 8), 'importer' from u returning id)
insert into public.app_user (id, person_id)
select u.id, p.id from u, p
returning id::text''');
  return r.first.first! as String;
}

Directory tempDir(String prefix) {
  final d = Directory.systemTemp.createTempSync(prefix);
  addTearDown(() => d.deleteSync(recursive: true));
  return d;
}

Future<int> count(
  Connection admin,
  String sql, [
  Map<String, Object?> params = const {},
]) async {
  final r = await admin.execute(Sql.named(sql), parameters: params);
  return r.first.first! as int;
}
