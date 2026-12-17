import 'dart:io';

import 'package:nysana_worker/src/signals.dart';
import 'package:test/test.dart';

void main() {
  group('stopSignals', () {
    test('Linux (container): SIGTERM and SIGINT', () {
      expect(stopSignals(isWindows: false), [
        ProcessSignal.sigterm,
        ProcessSignal.sigint,
      ]);
    });

    test('Windows: only SIGINT, SIGTERM cannot be watched there', () {
      expect(stopSignals(isWindows: true), [ProcessSignal.sigint]);
    });

    test('every signal of this platform can be watched', () async {
      final subs = [
        for (final s in stopSignals(isWindows: Platform.isWindows))
          s.watch().listen((_) {}),
      ];
      for (final s in subs) {
        await s.cancel();
      }
    });
  });
}
