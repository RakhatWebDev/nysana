@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

/// §4.5: в lib/ нет double (и деления `/`, `toDouble`, `dart:math`), List.sort,
/// времени, случайности, ввода-вывода, hashCode и хеш-коллекций с порядком по
/// хешу. Строковые литералы и комментарии не проверяются. Строка с пометкой
/// `// determinism: <причина>` (в конце или отдельной строкой прямо над ней)
/// — осознанное исключение (граница декодирования JSON, где `double` как раз
/// превращается в `int`).
const _forbidden = {
  r'\bdouble\b': 'double',
  r'\.sort\(': 'List.sort (use stableSorted)',
  r'DateTime\.now': 'DateTime.now',
  r'\bRandom\b': 'Random',
  r'dart:io': 'dart:io',
  r'dart:html': 'dart:html',
  r'\bhashCode\b': 'hashCode',
  r'\.toDouble\(': 'toDouble',
  r'dart:math': 'dart:math',
  r'\bHash(Map|Set)\b': 'HashMap/HashSet',
  r'(?<![~/*])/(?![/*=])|(?<![~/])/=': 'division (use ~/)',
};

/// Нарушения правил в одной строке исходника.
List<String> violationsIn(String line) {
  if (line.contains('// determinism:')) return const [];
  // Импорт — строковый литерал: проверяется сырая строка, иначе запрет
  // библиотек `dart:` никогда бы не сработал.
  final trimmed = line.trimLeft();
  if (trimmed.startsWith('import ') || trimmed.startsWith('export ')) {
    return [
      for (final lib in ['dart:io', 'dart:html', 'dart:math'])
        if (line.contains("'$lib'") || line.contains('"$lib"')) lib,
    ];
  }
  final code = line
      .replaceAll(RegExp(r"r?'[^']*'"), "''")
      .replaceAll(RegExp(r'"[^"]*"'), '""')
      .replaceFirst(RegExp(r'//.*$'), '');
  return [
    for (final p in _forbidden.entries)
      if (RegExp(p.key).hasMatch(code)) p.value,
  ];
}

void main() {
  test('lib/ follows determinism rules', () {
    final violations = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (i > 0 && lines[i - 1].trim().startsWith('// determinism:')) {
          continue;
        }
        for (final v in violationsIn(lines[i])) {
          violations.add('${f.path}:${i + 1}: $v');
        }
      }
    }
    expect(violations, isEmpty);
  });

  test('the rules catch what they name, and skip strings, comments and '
      'integer division', () {
    expect(violationsIn('final x = a / b;'), ['division (use ~/)']);
    expect(violationsIn('x /= 2;'), ['division (use ~/)']);
    expect(violationsIn('final x = a ~/ b;'), isEmpty);
    expect(violationsIn('x ~/= 2;'), isEmpty);
    expect(violationsIn('final r = RegExp(r"^a/b");'), isEmpty);
    expect(violationsIn("final p = 'a/b';"), isEmpty);
    expect(violationsIn('/// a / b in a doc comment'), isEmpty);
    expect(violationsIn('final y = n.toDouble();'), contains('toDouble'));
    expect(violationsIn("import 'dart:math';"), ['dart:math']);
    expect(violationsIn("import 'dart:io' show File;"), ['dart:io']);
    expect(violationsIn("final s = 'dart:math';"), isEmpty);
    expect(violationsIn('final m = HashMap<String, int>();'), [
      'HashMap/HashSet',
    ]);
    expect(violationsIn('final s = HashSet<int>();'), ['HashMap/HashSet']);
    expect(violationsIn('double d = 1;'), ['double']);
    expect(violationsIn('double d = 1; // determinism: decoder'), isEmpty);
  });
}
