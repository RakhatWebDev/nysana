// The repo-wide translation gate (plan: «строка без перевода не проходит
// CI»). Every directory holding *.arb files must carry exactly kk, ru and
// en, with the same message keys and no blank values.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'support/arb_completeness.dart';
import 'support/repo_root.dart';

String _arb(String locale, Map<String, Object?> messages) =>
    jsonEncode({'@@locale': locale, ...messages});

Map<String, String> _complete() => {
  'ui_en.arb': _arb('en', {
    'retry': 'Retry',
    '@retry': {'description': 'Button that repeats a failed action.'},
    'cancel': 'Cancel',
  }),
  'ui_kk.arb': _arb('kk', {'retry': 'Қайталау', 'cancel': 'Бас тарту'}),
  'ui_ru.arb': _arb('ru', {'retry': 'Повторить', 'cancel': 'Отмена'}),
};

void main() {
  group('checkArbGroup', () {
    test('a complete group passes; @-metadata is not a message', () {
      expect(checkArbGroup(_complete()), isEmpty);
    });

    test('a missing key fails and names the key and locale', () {
      final files = _complete()
        ..['ui_kk.arb'] = _arb('kk', {'retry': 'Қайталау'});
      final problems = checkArbGroup(files);
      expect(problems, hasLength(1));
      expect(problems.single, allOf(contains('kk'), contains('cancel')));
    });

    test('a key only one translation has fails too', () {
      final files = _complete()
        ..['ui_ru.arb'] = _arb('ru', {
          'retry': 'Повторить',
          'cancel': 'Отмена',
          'extra': 'Лишний',
        });
      final problems = checkArbGroup(files);
      expect(problems, isNotEmpty);
      expect(problems.join('\n'), allOf(contains('extra'), contains('en')));
    });

    test('a missing locale fails', () {
      final files = _complete()..remove('ui_kk.arb');
      expect(checkArbGroup(files).join('\n'), contains('kk'));
    });

    test('an unexpected locale fails', () {
      final files = _complete()
        ..['ui_de.arb'] = _arb('de', {'retry': 'Wiederholen', 'cancel': 'X'});
      expect(checkArbGroup(files).join('\n'), contains('de'));
    });

    test('a blank value fails', () {
      final files = _complete()
        ..['ui_ru.arb'] = _arb('ru', {'retry': '  ', 'cancel': 'Отмена'});
      final problems = checkArbGroup(files);
      expect(problems, hasLength(1));
      expect(problems.single, allOf(contains('ru'), contains('retry')));
    });

    test('a non-string message fails', () {
      final files = _complete()
        ..['ui_ru.arb'] = _arb('ru', {'retry': 1, 'cancel': 'Отмена'});
      expect(checkArbGroup(files).join('\n'), contains('retry'));
    });

    test('broken JSON fails instead of throwing', () {
      final files = _complete()..['ui_ru.arb'] = '{"retry": ';
      expect(checkArbGroup(files).join('\n'), contains('ui_ru.arb'));
    });

    test('the locale falls back to the file name without @@locale', () {
      final files = _complete()
        ..['ui_kk.arb'] = jsonEncode({'retry': 'Қайталау', 'cancel': 'Бас'});
      expect(checkArbGroup(files), isEmpty);
    });

    test('two files claiming one locale fail', () {
      final files = _complete()
        ..['other_kk.arb'] = _arb('kk', {'retry': 'Қ', 'cancel': 'Б'});
      expect(checkArbGroup(files).join('\n'), contains('kk'));
    });
  });

  test('every ARB directory in the repo is fully translated', () {
    final root = findRepoRoot();
    final groups = collectArbGroups(root);
    // Never vacuous: this package's own strings must be found.
    expect(groups.keys, contains('packages/ui/lib/l10n'));
    final problems = [
      for (final MapEntry(key: dir, value: files) in groups.entries)
        for (final problem in checkArbGroup(files)) '$dir: $problem',
    ];
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
