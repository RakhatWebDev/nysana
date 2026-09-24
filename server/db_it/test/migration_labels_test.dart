import 'dart:io';

import 'package:test/test.dart';

/// §9 дополнения: первая строка каждой миграции — метка класса.
void main() {
  test('every migration starts with a nysana:migration label', () {
    final files =
        Directory('../../supabase/migrations')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.sql'))
            .toList();
    expect(files, isNotEmpty);
    final label = RegExp(
      r'^-- nysana:migration (expand|contract)( \+ strong_lock)?$',
    );
    for (final f in files) {
      final first = f.readAsLinesSync().first.trimRight();
      expect(label.hasMatch(first), isTrue, reason: f.path);
    }
  });
}
