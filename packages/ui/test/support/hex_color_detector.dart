import 'dart:io';

import 'repo_root.dart';

/// A colour literal found in Dart source.
class HexColorHit {
  const HexColorHit(this.line, this.text);

  /// One-based line number.
  final int line;

  /// The offending line, trimmed.
  final String text;
}

/// `Color(0x…)`, `Color.fromARGB(`, `Color.fromRGBO(`, and string literals
/// `'#RRGGBB'` / `'#AARRGGBB'` (either quote).
final _banned = RegExp(
  r'''\bColor\(\s*0x[0-9a-fA-F]+|\bColor\.fromARGB\(|\bColor\.fromRGBO\(|(['"])#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6})\1''',
);

/// Colour literals in [source], one hit per match. Whole-line `//` and
/// `///` comments are skipped: they render nothing.
List<HexColorHit> findHexColors(String source) {
  final hits = <HexColorHit>[];
  final lines = source.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final text = lines[i].trim();
    if (text.startsWith('//')) continue;
    for (final _ in _banned.allMatches(text)) {
      hits.add(HexColorHit(i + 1, text));
    }
  }
  return hits;
}

/// `path:line: text` for every colour literal in Dart files under [dir],
/// paths relative to [dir] with forward slashes. Skips
/// [skippedDirectories]. A missing [dir] yields nothing.
List<String> scanForHexColors(Directory dir) {
  if (!dir.existsSync()) return const [];
  final rootPath = dir.absolute.path;
  final out = <String>[];

  void walk(Directory d) {
    final entities = d.listSync(followLinks: false)
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final entity in entities) {
      final name = entity.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (entity is Directory) {
        if (!skippedDirectories.contains(name)) walk(entity);
      } else if (entity is File && name.endsWith('.dart')) {
        final relative = entity.absolute.path
            .substring(rootPath.length)
            .replaceAll(r'\', '/')
            .replaceFirst(RegExp('^/'), '');
        for (final hit in findHexColors(entity.readAsStringSync())) {
          out.add('$relative:${hit.line}: ${hit.text}');
        }
      }
    }
  }

  walk(dir.absolute);
  return out;
}
