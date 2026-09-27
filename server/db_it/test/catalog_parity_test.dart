import 'dart:convert';

import 'package:nysana_core/nysana_core.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

void main() {
  late Connection c;
  setUpAll(() async => c = await open());
  tearDownAll(() async => c.close());

  test('event_payload_schema in the database equals the core export', () async {
    final rows = await c.execute(
      'select type, version, schema::text, enabled_in_v1, legacy_only '
      'from public.event_payload_schema',
    );
    final db = {
      for (final r in rows)
        r[0]! as String: {
          'version': r[1],
          'schema': jsonDecode(r[2]! as String),
          'enabled_in_v1': r[3],
          'legacy_only': r[4],
        },
    };
    expect(canonicalJson(db), canonicalJson(exportPayloadSchemas()));
  });

  test('event_type_rule in the database equals the core rules', () async {
    final rows = await c.execute(
      'select type, permission::text, alt_permission::text, lock_class, level '
      'from public.event_type_rule',
    );
    final db = {
      for (final r in rows) r[0]! as String: [r[1], r[2], r[3], r[4]],
    };
    final core = {
      for (final e in eventTypeRules.entries)
        e.key: [
          e.value.permission?.wire,
          e.value.altPermission?.wire,
          e.value.lock.wire,
          e.value.level.wire,
        ],
    };
    expect(canonicalJson(db), canonicalJson(core));
  });

  test('permission enum equals the core Permission', () async {
    final r = await c.execute(
      'select enum_range(null::public.permission)::text[]',
    );
    expect(r.first.first, Permission.values.map((p) => p.wire).toList());
  });
}
