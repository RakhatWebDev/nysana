import 'package:flutter_test/flutter_test.dart';

import 'support/import_scanner.dart';

List<String> _uris(String source) => [
  for (final d in scanDirectives(source)) d.uri,
];

void main() {
  group('scanDirectives', () {
    test('reads import, export, part and part of', () {
      const source = '''
library;

import 'dart:async';
import 'package:flutter/material.dart' show Widget, StatelessWidget;
export 'src/a.dart' hide B;
part 'b.dart';
part of 'c.dart';
''';
      expect(_uris(source), [
        'dart:async',
        'package:flutter/material.dart',
        'src/a.dart',
        'b.dart',
        'c.dart',
      ]);
      expect(
        [for (final d in scanDirectives(source)) d.keyword],
        ['import', 'import', 'export', 'part', 'part of'],
      );
    });

    test('reads a multi-line conditional import with every alternative', () {
      const source = '''
import 'stub.dart'
    if (dart.library.io) 'io.dart'
    if (dart.library.js_interop) "web.dart"
    as impl;
export 'x_stub.dart' if (dart.library.io) 'x_io.dart';
''';
      final found = scanDirectives(source);
      expect(_uris(source), [
        'stub.dart',
        'io.dart',
        'web.dart',
        'x_stub.dart',
        'x_io.dart',
      ]);
      expect([for (final d in found) d.line], [1, 2, 3, 5, 5]);
    });

    test('skips commented-out directives', () {
      const source = '''
// import 'package:nysana/features/league/a.dart';
/// import 'package:nysana/app/app.dart';
/* import 'package:nysana/app/router.dart'; */
/* outer /* nested */ import 'package:nysana/main.dart'; */
/*
import 'package:nysana/features/training/t.dart';
*/
import 'kept.dart'; // import 'trailing.dart';
''';
      expect(_uris(source), ['kept.dart']);
    });

    test('a comment marker inside a string is not a comment', () {
      const source = r'''
import 'a.dart';
const glob = '/*';
const url = "http://example.com";
const raw = r'\';
const interpolated = 'x ${'}'} y';
import 'b.dart';
''';
      expect(_uris(source), ['a.dart', 'b.dart']);
    });

    test('a library name after part of is not a URI', () {
      expect(_uris('part of my.library;\nimport "x.dart";'), ['x.dart']);
    });

    test('identifiers named like keywords are not directives', () {
      const source = '''
final part = 'not a uri';
void f() {
  final import = 'also not';
}
''';
      expect(_uris(source), isEmpty);
    });
  });

  group('checkModuleBoundaries', () {
    List<String> check(String libPath, String directive) =>
        checkModuleBoundaries(libPath, directive);

    test('a feature may import dart:, other packages, l10n and shared', () {
      for (final directive in [
        "import 'dart:async';",
        "import 'package:flutter/material.dart';",
        "import 'package:go_router/go_router.dart';",
        "import 'package:nysana_ui/nysana_ui.dart';",
        "import 'package:nysana_id/nysana_id.dart';",
        "import 'package:nysana/l10n/generated/nysana_app_localizations.dart';",
        "import 'package:nysana/shared/preferences.dart';",
        "import '../../shared/config.dart';",
        "import '../../l10n/generated/nysana_app_localizations.dart';",
      ]) {
        expect(
          check('features/home/home_screen.dart', directive),
          isEmpty,
          reason: directive,
        );
      }
    });

    test('a feature may import itself', () {
      for (final directive in [
        "import 'package:nysana/features/profile/nysana_no.dart';",
        "import 'nysana_no.dart';",
        "import 'widgets/card.dart';",
        "import '../profile/nysana_no.dart';",
        "part 'me_screen.g.dart';",
      ]) {
        expect(
          check('features/profile/me_screen.dart', directive),
          isEmpty,
          reason: directive,
        );
      }
      expect(
        check(
          'features/profile/widgets/card.dart',
          "import '../me_screen.dart';",
        ),
        isEmpty,
      );
    });

    test('a feature may not import another feature', () {
      expect(
        check(
          'features/home/home_screen.dart',
          "import 'package:nysana/features/league/league_screen.dart';",
        ),
        [
          'features/home/home_screen.dart:1: '
              'package:nysana/features/league/league_screen.dart',
        ],
      );
      expect(
        check('features/home/home_screen.dart', "import '../league/x.dart';"),
        ['features/home/home_screen.dart:1: ../league/x.dart'],
      );
      expect(
        check(
          'features/home/home_screen.dart',
          "export 'package:nysana/features/homework/x.dart';",
        ),
        hasLength(1),
      );
    });

    test('a feature may not import the app, main or other app paths', () {
      for (final directive in [
        "import 'package:nysana/app/router.dart';",
        "import 'package:nysana/main.dart';",
        "import 'package:nysana/other/thing.dart';",
        "import '../../app/app.dart';",
        "import '../../main.dart';",
        "import '../../../outside_lib.dart';",
      ]) {
        expect(
          check('features/training/training_screen.dart', directive),
          hasLength(1),
          reason: directive,
        );
      }
    });

    test('shared and l10n import neither features nor the app', () {
      expect(
        check(
          'shared/preferences.dart',
          "import 'package:nysana/features/profile/nysana_no.dart';",
        ),
        hasLength(1),
      );
      expect(
        check('shared/config.dart', "import '../app/router.dart';"),
        hasLength(1),
      );
      expect(
        check('l10n/generated/x.dart', "import 'package:nysana/app/app.dart';"),
        hasLength(1),
      );
      expect(
        check('shared/config.dart', "import 'preferences.dart';"),
        isEmpty,
      );
    });

    test('nothing in lib imports the nysana_id test helpers', () {
      for (final path in [
        'main.dart',
        'app/app.dart',
        'shared/config.dart',
        'features/profile/me_screen.dart',
      ]) {
        expect(
          check(path, "import 'package:nysana_id/testing.dart';"),
          hasLength(1),
          reason: path,
        );
      }
    });

    test('the app may import features', () {
      expect(
        check(
          'app/router.dart',
          "import 'package:nysana/features/league/league_screen.dart';",
        ),
        isEmpty,
      );
    });
  });
}
