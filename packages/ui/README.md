# nysana_ui

The Nysana Live design system (platform spec §1, §4.4). Every app builds on it.

## What is inside

- `lib/src/tokens.dart`: every colour and size. Brand blue `#245BEA`,
  graphite `#111B2B`, mist `#F3F6FA` and medal gold `#E7BE5A` (design pack
  «Nysana Live — 80 экранов», `design-system/nysana-live/MASTER.md`); the light and dark Material 3 schemes;
  the semantic colours (success, warning, error, info); spacing, radii, sizes
  and the type scale.
- `NysanaTheme.light()` / `NysanaTheme.dark()`: the themes.
  `NysanaColors.of(context)` returns the accent and semantic colours.
- Inter 4.1, static faces 400/500/600/700 (`fonts/inter`, SIL OFL). The font
  is bundled so the app works offline.
- Components: `NysanaButton`, `NysanaTextField`, `NysanaCard`, `StatusChip`,
  `EmptyState`, `ErrorBanner`, `OfflineBanner`, `showConfirmSheet`,
  `NysanaBottomBar`.
- Strings in kk, ru and en: `lib/l10n/ui_*.arb`, generated into
  `lib/l10n/generated` as `NysanaUiLocalizations`.

```dart
import 'package:nysana_ui/nysana_ui.dart';

MaterialApp(
  theme: NysanaTheme.light(),
  darkTheme: NysanaTheme.dark(),
  localizationsDelegates: [
    AppLocalizations.delegate, // the app's own strings
    ...NysanaUiLocalizations.localizationsDelegates,
  ],
  supportedLocales: NysanaUiLocalizations.supportedLocales, // kk, ru, en
);
```

## Rules the tests enforce

- WCAG AA contrast (4.5:1) for text in both schemes. Gold is a medal fill,
  never text on the light page.
- Each Inter face is real TrueType and covers all 18 Kazakh letters.
- Repo-wide translation gate: every directory with `*.arb` files has exactly
  kk, ru and en, with the same keys and no blank values
  (`test/l10n_completeness_test.dart`).
- No colour literals in `apps/` (`test/no_hex_colors_in_apps_test.dart`).
  Apps take colours from the theme, `NysanaColors.of(context)` or the tokens.

## Commands

From `packages/ui`:

```sh
flutter pub get                 # also resolves example/ and runs gen-l10n
flutter gen-l10n                # after editing lib/l10n/*.arb
dart format .
flutter analyze --fatal-infos
flutter test
```

Goldens (`test/goldens/png`) are made on Windows only. Font rasterisation
differs between operating systems, and CI compares them on `windows-latest`.
After you change a component on purpose, regenerate them and review the PNGs.
Without Windows: push, let the `ui` workflow fail, download its
`golden-failures` artifact and commit each `*_testImage.png` as the golden
(or save the job log and run `python3 tools/golden_from_log.py <log>`).

```sh
flutter test --update-goldens test/goldens
```

## Showcase

`example/` shows every component, with a light/dark switch and kk/ru/en
buttons.

```sh
cd example
flutter run -d chrome           # live
flutter build web               # static build in example/build/web
```
