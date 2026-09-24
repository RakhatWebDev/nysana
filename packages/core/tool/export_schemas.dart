import 'dart:io';

import 'package:nysana_core/nysana_core.dart';

/// Выгружает JSON Schema для миграций (подпроект 2) и golden-снимков.
/// dart run tool/export_schemas.dart [outDir]   (по умолчанию build/schemas)
void main(List<String> args) {
  final outDir = args.isNotEmpty ? args.first : 'build/schemas';
  Directory(outDir).createSync(recursive: true);
  File(
    '$outDir/event_payload_schemas.json',
  ).writeAsStringSync(canonicalJson(exportPayloadSchemas()));
  File(
    '$outDir/param_schemas.json',
  ).writeAsStringSync(canonicalJson(exportParamSchemas()));
  stdout.writeln('schemas written to $outDir');
}
