import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';

void main() {
  test('kk, ru and en, Kazakh first', () {
    expect(NysanaIdLocalizations.supportedLocales, const [
      Locale('kk'),
      Locale('ru'),
      Locale('en'),
    ]);
  });

  test('every IdError has its own text in every language', () async {
    for (final locale in NysanaIdLocalizations.supportedLocales) {
      final l10n = await NysanaIdLocalizations.delegate.load(locale);
      final texts = {for (final e in IdError.values) e: l10n.message(e)};
      expect(texts.values.every((t) => t.trim().isNotEmpty), isTrue);
      expect(texts.values.toSet(), hasLength(IdError.values.length));
    }
  });

  test('every RegistryError has its own text in every language', () async {
    for (final locale in NysanaIdLocalizations.supportedLocales) {
      final l10n = await NysanaIdLocalizations.delegate.load(locale);
      final texts = {
        for (final e in RegistryError.values) e: l10n.registryMessage(e),
      };
      expect(
        texts.values.every((t) => t.trim().isNotEmpty),
        isTrue,
        reason: '$locale',
      );
      expect(
        texts.values.toSet(),
        hasLength(RegistryError.values.length),
        reason: '$locale',
      );
    }
  });

  test('the registry texts differ between languages', () async {
    final kk = await NysanaIdLocalizations.delegate.load(const Locale('kk'));
    final ru = await NysanaIdLocalizations.delegate.load(const Locale('ru'));
    final en = await NysanaIdLocalizations.delegate.load(const Locale('en'));
    for (final e in RegistryError.values) {
      expect(
        {kk.registryMessage(e), ru.registryMessage(e), en.registryMessage(e)},
        hasLength(3),
        reason: '$e',
      );
    }
  });

  test('the languages differ', () async {
    final kk = await NysanaIdLocalizations.delegate.load(const Locale('kk'));
    final ru = await NysanaIdLocalizations.delegate.load(const Locale('ru'));
    final en = await NysanaIdLocalizations.delegate.load(const Locale('en'));
    for (final e in IdError.values) {
      expect({kk.message(e), ru.message(e), en.message(e)}, hasLength(3));
    }
  });
}
