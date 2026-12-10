import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

void main() {
  test('the package supports kk, ru and en, Kazakh first', () {
    expect(NysanaUiLocalizations.supportedLocales, const [
      Locale('kk'),
      Locale('ru'),
      Locale('en'),
    ]);
    expect(
      NysanaUiLocalizations.localizationsDelegates,
      contains(NysanaUiLocalizations.delegate),
    );
  });

  test('every supported locale loads', () async {
    for (final locale in NysanaUiLocalizations.supportedLocales) {
      final l10n = await NysanaUiLocalizations.delegate.load(locale);
      expect(l10n.localeName, locale.languageCode);
      expect(l10n.retry, isNotEmpty);
    }
  });
}
