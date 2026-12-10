// Guard: nothing in this package starts Google One Tap. google_sign_in
// feeds One Tap dismissals into authenticationEvents, which
// WebGoogleAuthAdapter turns into GoogleRedirect: a dismissed card would
// navigate to Google without a click. Comment lines may name the method.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'packages/id/lib never calls attemptLightweightAuthentication (One Tap)',
    () {
      final files = [
        for (final entity in Directory('lib').listSync(recursive: true))
          if (entity is File && entity.path.endsWith('.dart')) entity,
      ];
      final calls = [
        for (final file in files)
          for (final (index, line) in file.readAsLinesSync().indexed)
            if (!line.trim().startsWith('//') &&
                line.contains('attemptLightweightAuthentication'))
              '${file.path}:${index + 1}: ${line.trim()}',
      ];
      expect(files, isNotEmpty, reason: 'no .dart file under lib/ scanned');
      expect(calls, isEmpty, reason: calls.join('\n'));
    },
  );
}
