import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/harness.dart';

void main() {
  group('ErrorBanner', () {
    testWidgets('shows the message and fires onRetry', (tester) async {
      var retries = 0;
      await tester.pumpHarness(
        ErrorBanner(message: 'Could not load', onRetry: () => retries++),
        locale: const Locale('ru'),
      );
      expect(find.text('Could not load'), findsOneWidget);
      await tester.tap(find.text('Повторить'));
      expect(retries, 1);
    });

    testWidgets('the retry label and default message are localised', (
      tester,
    ) async {
      const expected = {
        'kk': ('Қайталау', 'Бірдеңе дұрыс болмады'),
        'ru': ('Повторить', 'Что-то пошло не так'),
        'en': ('Retry', 'Something went wrong'),
      };
      for (final MapEntry(key: lang, value: (retry, message))
          in expected.entries) {
        await tester.pumpHarness(
          ErrorBanner(onRetry: () {}),
          locale: Locale(lang),
        );
        expect(find.text(retry), findsOneWidget, reason: lang);
        expect(find.text(message), findsOneWidget, reason: lang);
      }
    });

    testWidgets('uses the error container colours', (tester) async {
      await tester.pumpHarness(ErrorBanner(onRetry: () {}));
      final s = NysanaTheme.light().colorScheme;
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(ErrorBanner),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, s.errorContainer);
    });
  });

  group('OfflineBanner', () {
    testWidgets('says «Нет связи» in every language', (tester) async {
      const expected = {
        'kk': 'Байланыс жоқ',
        'ru': 'Нет связи',
        'en': 'No connection',
      };
      for (final MapEntry(key: lang, value: text) in expected.entries) {
        await tester.pumpHarness(const OfflineBanner(), locale: Locale(lang));
        expect(find.text(text), findsOneWidget, reason: lang);
        expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
      }
    });

    testWidgets('is a live region so screen readers announce it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpHarness(const OfflineBanner());
      expect(
        tester.getSemantics(find.text('No connection')),
        containsSemantics(label: 'No connection', isLiveRegion: true),
      );
      handle.dispose();
    });
  });
}
