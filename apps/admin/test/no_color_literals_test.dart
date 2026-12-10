// Guard: colours come only from packages/ui (the theme's colour scheme and
// NysanaColors.of). The app's own sources and tests name no colour.
//
// The same patterns as the reviewer grep in the task brief. Each token is
// written with a bracket class so that this file never matches itself.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _banned = <RegExp>[
  RegExp(r'(^|[^A-Za-z_])(Colors|CupertinoColors)[.]'),
  RegExp(r'(^|[^A-Za-z_])Color[(]'),
  RegExp(r'Color[.]from'),
  RegExp(r'Material[C]olor'),
  RegExp(r'with[O]pacity'),
  RegExp(r'withValues[(]alpha'),
  RegExp(r'''(['"])[#](?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6})\1'''),
];

/// `line: text` for every line of [source] that names a colour.
List<String> findColorLiterals(String source) {
  final lines = source.split('\n');
  return [
    for (var i = 0; i < lines.length; i++)
      if (_banned.any((p) => p.hasMatch(lines[i])))
        '${i + 1}: ${lines[i].trim()}',
  ];
}

void main() {
  group('findColorLiterals', () {
    // Assembled from pieces, so this file holds no offender itself.
    final offenders = [
      'final a = '
          'Col'
          'ors.red;',
      'final a = CupertinoCol'
          'ors.white;',
      'const a = '
          'Color'
          '(0xFF000000);',
      'final a = Color.'
          'fromARGB(1, 2, 3, 4);',
      'final a = Color.'
          'fromRGBO(1, 2, 3, 1);',
      'const a = MaterialCol'
          'or(1, {});',
      'final a = c.with'
          'Opacity(0.5);',
      'final a = c.withValues'
          '(alpha: 0.5);',
      "const a = '"
          '#'
          "3A1B6B';",
      'const a = "'
          '#'
          'FF3A1B6B";',
    ];
    const clean = [
      'color: Theme.of(context).colorScheme.primary,',
      'color: NysanaColors.of(context).accent,',
      'final scheme = theme.colorScheme;',
      'final c = scheme.surface.withValues(red: 1);',
      "const tag = '#tournament';",
    ];

    test('finds every banned form', () {
      for (final line in offenders) {
        expect(findColorLiterals(line), hasLength(1), reason: line);
      }
    });

    test('leaves theme reads alone', () {
      for (final line in clean) {
        expect(findColorLiterals(line), isEmpty, reason: line);
      }
    });
  });

  test('lib/ and test/ name no colour', () {
    final problems = <String>[];
    var files = 0;
    for (final root in ['lib', 'test']) {
      for (final entity in Directory(
        root,
      ).listSync(recursive: true, followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        files++;
        final path = entity.path.replaceAll(r'\', '/');
        for (final hit in findColorLiterals(entity.readAsStringSync())) {
          problems.add('$path:$hit');
        }
      }
    }
    expect(files, greaterThan(0), reason: 'no Dart file was scanned');
    expect(
      problems,
      isEmpty,
      reason:
          'Use Theme.of(context).colorScheme or NysanaColors.of(context) '
          '(package:nysana_ui):\n${problems.join('\n')}',
    );
  });
}
