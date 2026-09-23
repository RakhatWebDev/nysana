@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

/// §4.5: в lib/ нет double, List.sort, времени, случайности, ввода-вывода
/// и hashCode. Строковые литералы и комментарии не проверяются.
void main() {
  final forbidden = {
    r'\bdouble\b': 'double',
    r'\.sort\(': 'List.sort (use stableSorted)',
    r'DateTime\.now': 'DateTime.now',
    r'\bRandom\b': 'Random',
    r'dart:io': 'dart:io',
    r'dart:html': 'dart:html',
    r'\bhashCode\b': 'hashCode',
  };

  test('lib/ follows determinism rules', () {
    final violations = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i]
            .replaceAll(RegExp(r"'[^']*'"), "''")
            .replaceAll(RegExp(r'"[^"]*"'), '""')
            .replaceFirst(RegExp(r'//.*$'), '');
        for (final p in forbidden.entries) {
          if (RegExp(p.key).hasMatch(code)) {
            violations.add('${f.path}:${i + 1}: ${p.value}');
          }
        }
      }
    }
    expect(violations, isEmpty);
  });
}
