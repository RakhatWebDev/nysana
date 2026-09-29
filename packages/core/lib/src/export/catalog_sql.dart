import '../access/permissions.dart';
import '../events/catalog.dart';
import '../util/stable_sort.dart';
import '../validate_event.dart';
import 'sql_literal.dart';
export 'sql_literal.dart';

/// Пути от корня репозитория (дополнение §3).
///
/// Каталог v2 (подпроект 5): `match.completed` разрешён импорту. Миграция v1
/// (`20260924000600_core_catalog_v1.sql`) уже применена и не меняется;
/// v2 — полная новая копия каталога (`on conflict do update`).
///
/// Каталог v3 (подпроект 5, 5c): `entry.status_changed` разрешён импорту.
/// v1 и v2 применены и не меняются; v3 — та же полная копия, от v2 она
/// отличается одной строкой (`entry.status_changed`,
/// `legacy_import_allowed = true`).
const catalogMigrationFile =
    'supabase/migrations/20260929000900_core_catalog_v3.sql';
const catalogTestFile = 'supabase/tests/generated/catalog.test.sql';

List<String> _types() =>
    stableSorted(eventCatalog.keys, (a, b) => a.compareTo(b));

Map<String, Object?> _schemaRow(String type) {
  final s = eventCatalog[type]!;
  return {
    'version': s.version,
    'schema': s.payload.toJsonSchema(),
    'enabled_in_v1': s.enabledInV1,
    'legacy_only': s.legacyOnly,
    'legacy_import_allowed': legacyImportTypes.contains(type),
  };
}

Map<String, Object?> _ruleRow(String type) {
  final r = eventTypeRules[type]!;
  return {
    'permission': r.permission?.wire,
    'alt_permission': r.altPermission?.wire,
    'lock_class': r.lock.wire,
    'level': r.level.wire,
  };
}

String _nullableText(Object? v) => v == null ? 'null' : sqlText(v as String);

String catalogMigrationSql() {
  final out = StringBuffer()
    ..write('-- nysana:migration expand\n')
    ..write(generatedHeader)
    ..write('\ninsert into public.event_payload_schema\n')
    ..write(
      '  (type, version, schema, enabled_in_v1, legacy_only, '
      'legacy_import_allowed)\nvalues\n',
    );
  final types = _types();
  for (var i = 0; i < types.length; i++) {
    final row = _schemaRow(types[i]);
    out.write(
      '  (${sqlText(types[i])}, ${row['version']}, '
      '${sqlJsonb(row['schema'])}, ${row['enabled_in_v1']}, '
      '${row['legacy_only']}, ${row['legacy_import_allowed']})'
      '${i == types.length - 1 ? '' : ','}\n',
    );
  }
  out
    ..write('on conflict (type) do update set\n')
    ..write('  version = excluded.version,\n')
    ..write('  schema = excluded.schema,\n')
    ..write('  enabled_in_v1 = excluded.enabled_in_v1,\n')
    ..write('  legacy_only = excluded.legacy_only,\n')
    ..write('  legacy_import_allowed = excluded.legacy_import_allowed;\n')
    ..write('\ninsert into public.event_type_rule\n')
    ..write(
      '  (type, permission, alt_permission, lock_class, level)\nvalues\n',
    );
  for (var i = 0; i < types.length; i++) {
    final row = _ruleRow(types[i]);
    out.write(
      '  (${sqlText(types[i])}, ${_nullableText(row['permission'])}, '
      '${_nullableText(row['alt_permission'])}, '
      '${sqlText(row['lock_class']! as String)}, '
      '${sqlText(row['level']! as String)})'
      '${i == types.length - 1 ? '' : ','}\n',
    );
  }
  out
    ..write('on conflict (type) do update set\n')
    ..write('  permission = excluded.permission,\n')
    ..write('  alt_permission = excluded.alt_permission,\n')
    ..write('  lock_class = excluded.lock_class,\n')
    ..write('  level = excluded.level;\n');
  return out.toString();
}

String catalogTestSql() {
  final types = _types();
  final schemas = {for (final t in types) t: _schemaRow(t)};
  final rules = {for (final t in types) t: _ruleRow(t)};
  return '$generatedHeader'
      'begin;\n'
      r'\ir ../_support/helpers.psql'
      '\n'
      'select plan(3);\n'
      'select is(\n'
      '  (select jsonb_object_agg(type, jsonb_build_object(\n'
      "     'version', version, 'schema', schema,\n"
      "     'enabled_in_v1', enabled_in_v1, 'legacy_only', legacy_only,\n"
      "     'legacy_import_allowed', legacy_import_allowed))\n"
      '   from public.event_payload_schema),\n'
      '  ${sqlJsonb(schemas)},\n'
      "  'event_payload_schema matches nysana_core');\n"
      'select is(\n'
      '  (select jsonb_object_agg(type, jsonb_build_object(\n'
      "     'permission', permission, 'alt_permission', alt_permission,\n"
      "     'lock_class', lock_class, 'level', level))\n"
      '   from public.event_type_rule),\n'
      '  ${sqlJsonb(rules)},\n'
      "  'event_type_rule matches nysana_core');\n"
      'select is(enum_range(null::public.permission)::text[],\n'
      '  ${sqlTextArray(Permission.values.map((p) => p.wire))},\n'
      "  'permission enum matches nysana_core');\n"
      'select * from finish();\n'
      'rollback;\n';
}
