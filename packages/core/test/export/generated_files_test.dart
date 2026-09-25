@TestOn('vm')
library;

import 'dart:io';

import 'package:nysana_core/src/export/catalog_sql.dart';
import 'package:nysana_core/src/export/conformance_sql.dart';
import 'package:test/test.dart';

String _read(String rel) =>
    File('../../$rel').readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  test('catalog migration is up to date (dart run tool/export_sql.dart)', () {
    expect(_read(catalogMigrationFile), catalogMigrationSql());
  });

  test('catalog pgTAP test is up to date (dart run tool/export_sql.dart)', () {
    expect(_read(catalogTestFile), catalogTestSql());
  });

  test(
    'conformance pgTAP test is up to date (dart run tool/export_sql.dart)',
    () {
      expect(_read(conformanceTestFile), conformanceTestSql());
    },
  );

  test('catalog migration carries the expand label and every type', () {
    final sql = catalogMigrationSql();
    expect(sql.split('\n').first, '-- nysana:migration expand');
    for (final t in [
      'score.entered',
      'tie.resolved',
      'quarantine.resolved',
      'stage.legacy_certified',
    ]) {
      expect(sql, contains("'$t'"));
    }
  });

  test('sql literals escape quotes', () {
    expect(sqlText("it's"), "'it''s'");
    expect(sqlJsonb({'b': 1, 'a': "x'y"}), '\'{"a":"x\'\'y","b":1}\'::jsonb');
  });
}
