// Guard: colours come only from packages/ui. Any colour literal in apps/
// fails CI (a trick carried over from archers_league_kz).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/hex_color_detector.dart';
import 'support/repo_root.dart';

void main() {
  group('findHexColors', () {
    test('finds every banned form', () {
      const offenders = {
        'const c = Color(0xFF3A1B6B);': 1,
        'color: Color( 0xff3a1b6b ),': 1,
        "final c = Color.fromARGB(255, 58, 27, 107);": 1,
        'final c = Color.fromRGBO(58, 27, 107, 1);': 1,
        "const brand = '#3A1B6B';": 1,
        'const brand = "#FF3A1B6B";': 1,
        "a = Color(0x11223344); b = '#abcdef';": 2,
      };
      for (final MapEntry(key: line, value: count) in offenders.entries) {
        expect(findHexColors(line), hasLength(count), reason: line);
      }
    });

    test('reports one-based line numbers and the trimmed line', () {
      final hits = findHexColors('a;\n  b = Color(0xFF000000);\nc;');
      expect(hits.single.line, 2);
      expect(hits.single.text, 'b = Color(0xFF000000);');
    });

    test('leaves tokens, theme reads and look-alikes alone', () {
      const clean = [
        'color: Theme.of(context).colorScheme.primary,',
        'color: NysanaColors.of(context).success.fill,',
        'color: NysanaBrand.gold,',
        'final mask = 0xFF;',
        'Color(value)',
        "const tag = '#tournament';",
        "const short = '#12345';",
        "const long = '#123456789';",
        "const notHex = '#GGGGGG';",
        '// const old = Color(0xFF000000);',
        "  /// Brand purple '#3A1B6B'.",
      ];
      for (final line in clean) {
        expect(findHexColors(line), isEmpty, reason: line);
      }
    });
  });

  group('scanForHexColors', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('hex_guard_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('a missing apps/ directory passes', () {
      expect(scanForHexColors(Directory('${tmp.path}/apps')), isEmpty);
    });

    test('walks nested Dart files, skips build output and non-Dart', () {
      File('${tmp.path}/apps/a/lib/src/bad.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('ok;\nconst c = Color(0xFF3A1B6B);\n');
      File('${tmp.path}/apps/a/lib/good.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('const c = NysanaBrand.gold;\n');
      File('${tmp.path}/apps/a/build/web/gen.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('const c = Color(0xFF000000);\n');
      File('${tmp.path}/apps/a/.dart_tool/gen.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('const c = Color(0xFF000000);\n');
      File('${tmp.path}/apps/a/web/manifest.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"theme_color": "#3A1B6B"}');
      expect(scanForHexColors(Directory('${tmp.path}/apps')), [
        'a/lib/src/bad.dart:2: const c = Color(0xFF3A1B6B);',
      ]);
    });
  });

  test('apps/ has no colour literals', () {
    final apps = Directory('${findRepoRoot().path}/apps');
    final offenders = scanForHexColors(apps);
    expect(
      offenders,
      isEmpty,
      reason:
          'Use the theme, NysanaColors.of(context) or tokens from '
          'package:nysana_ui:\n${offenders.join('\n')}',
    );
  });
}
