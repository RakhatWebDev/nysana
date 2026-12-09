// The person's language and theme, kept on the device. Imports only
// flutter, flutter_riverpod and shared_preferences, so it can move into a
// package unchanged.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The device's preferences store. Throws until overridden: `main()` reads
/// the instance before `runApp`, so the first frame already has the saved
/// language and theme.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(
    'sharedPreferencesProvider is not set: override it in the ProviderScope.',
  ),
  name: 'sharedPreferencesProvider',
);

/// The UI language (kk, ru or en): the one source of the app's `Locale` for
/// every feature.
final appLocaleProvider = NotifierProvider<AppLocaleNotifier, Locale>(
  AppLocaleNotifier.new,
  name: 'appLocaleProvider',
);

/// The light/dark theme choice.
final appThemeModeProvider = NotifierProvider<AppThemeModeNotifier, ThemeMode>(
  AppThemeModeNotifier.new,
  name: 'appThemeModeProvider',
);

/// The saved language, under `nysana.language`.
class AppLocaleNotifier extends Notifier<Locale> {
  static const storageKey = 'nysana_admin.language';

  /// The UI languages (spec §1).
  static const languages = {'kk', 'ru', 'en'};

  @override
  Locale build() {
    final saved = ref.watch(sharedPreferencesProvider).getString(storageKey);
    if (saved != null && languages.contains(saved)) return Locale(saved);
    // First launch (nothing saved) or an unknown value: ru, the default
    // language (spec §11). The device locale is never consulted.
    return const Locale('ru');
  }

  /// Switches the UI to [languageCode] (kk, ru or en) and saves it.
  Future<void> select(String languageCode) async {
    assert(languages.contains(languageCode), 'not a UI language');
    if (!languages.contains(languageCode)) return;
    state = Locale(languageCode);
    await _save(ref, storageKey, languageCode);
  }
}

/// The saved theme, under `nysana.theme`.
class AppThemeModeNotifier extends Notifier<ThemeMode> {
  static const storageKey = 'nysana_admin.theme';

  @override
  ThemeMode build() =>
      switch (ref.watch(sharedPreferencesProvider).getString(storageKey)) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        // Nothing saved, `system` or an unknown value.
        _ => ThemeMode.system,
      };

  /// Applies [mode] and saves it (`system`, `light` or `dark`).
  Future<void> select(ThemeMode mode) async {
    state = mode;
    await _save(ref, storageKey, mode.name);
  }
}

/// A failed write is ignored: the choice still applies for this session.
Future<void> _save(Ref ref, String key, String value) async {
  try {
    await ref.read(sharedPreferencesProvider).setString(key, value);
  } catch (_) {
    // Kept for this session only.
  }
}
