import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/shared/preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _container(Map<String, Object> saved) async {
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sharedPreferencesProvider throws until overridden', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      () => container.read(sharedPreferencesProvider),
      throwsA(
        isA<ProviderException>().having(
          (e) => e.exception,
          'exception',
          isA<UnimplementedError>(),
        ),
      ),
    );
  });

  group('appLocaleProvider', () {
    test('the first launch is ru', () async {
      final container = await _container({});
      expect(container.read(appLocaleProvider), const Locale('ru'));
    });

    test('an unknown saved value is ru', () async {
      final container = await _container({'nysana.language': 'de'});
      expect(container.read(appLocaleProvider), const Locale('ru'));
    });

    test('reads a saved language', () async {
      for (final code in ['kk', 'ru', 'en']) {
        final container = await _container({'nysana.language': code});
        expect(container.read(appLocaleProvider), Locale(code));
      }
    });

    test('a choice applies and is saved', () async {
      final container = await _container({});
      await container.read(appLocaleProvider.notifier).select('kk');
      expect(container.read(appLocaleProvider), const Locale('kk'));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('nysana.language'), 'kk');
    });
  });

  group('appThemeModeProvider', () {
    test('the first launch follows the system', () async {
      final container = await _container({});
      expect(container.read(appThemeModeProvider), ThemeMode.system);
    });

    test('an unknown saved value follows the system', () async {
      final container = await _container({'nysana.theme': 'sepia'});
      expect(container.read(appThemeModeProvider), ThemeMode.system);
    });

    test('reads a saved theme', () async {
      for (final mode in ThemeMode.values) {
        final container = await _container({'nysana.theme': mode.name});
        expect(container.read(appThemeModeProvider), mode);
      }
    });

    test('a choice applies and is saved', () async {
      final container = await _container({});
      await container
          .read(appThemeModeProvider.notifier)
          .select(ThemeMode.dark);
      expect(container.read(appThemeModeProvider), ThemeMode.dark);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('nysana.theme'), 'dark');
    });
  });
}
