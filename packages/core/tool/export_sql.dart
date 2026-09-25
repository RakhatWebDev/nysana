import 'dart:io';

import 'package:nysana_core/src/export/catalog_sql.dart';
import 'package:nysana_core/src/export/conformance_sql.dart';

/// Пишет сгенерированные ядром SQL-файлы подпроекта 2.
/// dart run tool/export_sql.dart [repoRoot]   (по умолчанию ../..)
void main(List<String> args) {
  final root = args.isNotEmpty ? args.first : '../..';
  void write(String rel, String content) {
    final f = File('$root/$rel');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(content);
    stdout.writeln('wrote $rel');
  }

  write(catalogMigrationFile, catalogMigrationSql());
  write(catalogTestFile, catalogTestSql());
  write(conformanceTestFile, conformanceTestSql());
}
