import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs before every test in this directory. Loads the real fonts, otherwise
/// widget tests and goldens draw every glyph with the Ahem test font.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await _loadFonts();
  await testMain();
}

/// Registers every family of the test asset bundle (Inter and Material
/// Icons) with [FontLoader]. In this package's own tests nysana_ui is the
/// root package, so Inter is listed as `Inter`; the theme asks for
/// `packages/nysana_ui/Inter` (what apps see), so Inter is registered under
/// both names.
Future<void> _loadFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json'))
          as List<Object?>;
  final families = manifest.cast<Map<String, Object?>>();
  if (!families.any((e) => e['family'] == 'Inter')) {
    throw StateError('Inter is missing from FontManifest.json');
  }
  for (final entry in families) {
    final family = entry['family']! as String;
    final names = {family, if (family == 'Inter') 'packages/nysana_ui/Inter'};
    final assets = [
      for (final font
          in (entry['fonts']! as List<Object?>).cast<Map<String, Object?>>())
        font['asset']! as String,
    ];
    for (final name in names) {
      final loader = FontLoader(name);
      for (final asset in assets) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }
  }
}
