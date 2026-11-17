// Guard (platform spec §2): a section of the app is a module under
// lib/features/<name>; a module never imports another module, the app shell
// or main.dart. Shared code lives in packages/ or lib/shared.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/import_scanner.dart';

const _modules = {
  'home',
  'tournaments',
  'league',
  'training',
  'judge',
  'profile',
};

/// Every Dart file under [dir], by its path relative to `lib/` with
/// forward slashes.
Map<String, File> _dartFiles(Directory dir, Directory lib) {
  final libPath = lib.absolute.path;
  return {
    for (final entity in dir.listSync(recursive: true, followLinks: false))
      if (entity is File && entity.path.endsWith('.dart'))
        entity.absolute.path
                .substring(libPath.length + 1)
                .replaceAll(r'\', '/'):
            entity,
  };
}

void main() {
  // `flutter test` runs with the package root as the current directory.
  final lib = Directory('lib');
  final features = Directory('lib/features');

  test('the modules are exactly the six sections', () {
    final found = {
      for (final entity in features.listSync())
        if (entity is Directory)
          entity.uri.pathSegments.lastWhere((s) => s != ''),
    };
    expect(found, _modules);
  });

  test('each module has Dart code and nothing sits outside a module', () {
    for (final module in _modules) {
      expect(
        _dartFiles(Directory('lib/features/$module'), lib),
        isNotEmpty,
        reason: 'lib/features/$module has no .dart file',
      );
    }
    final loose = [
      for (final entity in features.listSync())
        if (entity is File) entity.path,
    ];
    expect(loose, isEmpty, reason: 'files outside a module: $loose');
  });

  test('no module imports another module, the app or main.dart', () {
    final files = _dartFiles(lib, lib);
    var scanned = 0;
    final problems = <String>[];
    for (final MapEntry(key: path, value: file) in files.entries) {
      final source = file.readAsStringSync();
      scanned += scanDirectives(source).length;
      problems.addAll(checkModuleBoundaries(path, source));
    }
    // Never vacuous: the scanner must have read real directives.
    expect(scanned, greaterThan(0), reason: 'no directive was scanned');
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
