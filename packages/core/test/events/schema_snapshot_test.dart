@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  final golden =
      jsonDecode(
            File('test/golden/event_payload_schemas.json').readAsStringSync(),
          )
          as Map<String, Object?>;
  final current = exportPayloadSchemas();

  test('changed payload schema must bump its type version', () {
    for (final type in current.keys) {
      final g = golden[type] as Map<String, Object?>?;
      if (g == null) continue; // новый тип
      final c = current[type]! as Map<String, Object?>;
      if (canonicalJson(g['schema']) != canonicalJson(c['schema'])) {
        expect(
          c['version'] as int,
          greaterThan(g['version'] as int),
          reason: '$type schema changed without a version bump',
        );
      }
    }
  });

  test(
    'golden snapshot is up to date (regenerate with tool/export_schemas.dart test/golden)',
    () {
      expect(canonicalJson(current), canonicalJson(golden));
    },
  );

  test('param schema snapshot is up to date', () {
    final goldenParams = File(
      'test/golden/param_schemas.json',
    ).readAsStringSync();
    expect(canonicalJson(exportParamSchemas()), goldenParams);
  });
}
