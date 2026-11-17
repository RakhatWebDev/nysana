// Every colour and size of Nysana Live lives in this file. Apps never write
// a colour literal (a test guards `apps/`); they read the theme, these
// tokens, or `NysanaColors.of(context)`.
//
// Contrast of each pair is checked by test/theme/contrast_test.dart
// (WCAG AA, 4.5:1 for text). Measured ratios are in the comments.

import 'package:flutter/material.dart';

/// The three brand colours (owner decision, platform spec §1). Exact.
abstract final class NysanaBrand {
  /// Brand purple: light-scheme primary, dark-scheme primary container and
  /// the hue every dark surface is derived from (≈263°).
  static const Color purple = Color(0xFF3A1B6B);

  /// Gold: an accent fill (secondary, selected tab, highlights). Never text
  /// on cream — 1.62:1.
  static const Color gold = Color(0xFFE7BE5A);

  /// Cream: the light page background and the dark-scheme text colour.
  static const Color cream = Color(0xFFFAF5EA);
}

// Shared by the colour scheme and [NysanaColors], so each lives once.
const _lightError = Color(0xFFB3261E); // white on it 6.54
const _lightOnError = Color(0xFFFFFFFF);
const _lightErrorContainer = Color(0xFFF9DEDC);
const _lightOnErrorContainer = Color(0xFF410E0B); // 12.77
const _darkError = Color(0xFFF2B8B5);
const _darkOnError = Color(0xFF601410); // 7.66
const _darkErrorContainer = Color(0xFF8C1D18);
const _darkOnErrorContainer = Color(0xFFF9DEDC); // 7.17
const _ink = Color(0xFF24123F); // deep purple ink for text on gold, 9.66

/// The two Material 3 colour schemes, written out role by role.
///
/// Not `ColorScheme.fromSeed`: tonal generation would shift the brand
/// purple, gold and cream.
abstract final class NysanaColorSchemes {
  /// Cream page, purple primary, gold secondary.
  static const ColorScheme light = ColorScheme(
    brightness: Brightness.light,
    primary: NysanaBrand.purple, // 12.47 on cream
    onPrimary: Color(0xFFFFFFFF), // 13.56
    primaryContainer: Color(0xFFEADFF7), // pale lavender
    onPrimaryContainer: Color(0xFF2A1250), // 12.60
    secondary: NysanaBrand.gold,
    onSecondary: _ink, // 9.66
    secondaryContainer: Color(0xFFF6E6BC), // pale gold
    onSecondaryContainer: Color(0xFF3D2C00), // 10.88
    error: _lightError,
    onError: _lightOnError,
    errorContainer: _lightErrorContainer,
    onErrorContainer: _lightOnErrorContainer,
    surface: NysanaBrand.cream,
    onSurface: Color(0xFF1F1830), // purple-black ink, 15.68 on cream
    onSurfaceVariant: Color(0xFF564C68), // muted ink, 5.92 on Highest
    // Containers step away from cream: Lowest/Low are warm whites for
    // fields and cards, the rest deepen towards sand.
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFFFFCF5),
    surfaceContainer: Color(0xFFF3ECDD),
    surfaceContainerHigh: Color(0xFFEDE5D4),
    surfaceContainerHighest: Color(0xFFE6DDCA),
    outline: Color(0xFF7A7088), // 4.29 on cream (≥ 3 for borders)
    outlineVariant: Color(0xFFD6CCBC), // dividers, card edges
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF2E2540), // snackbars
    onInverseSurface: NysanaBrand.cream, // 13.28
    inversePrimary: Color(0xFFCDB9F2),
    surfaceTint: Color(0x00000000), // no elevation tint: surfaces are explicit
  );

  /// Dark purple page derived from the brand purple (same hue, lightness
  /// 7–25 %), cream text, lavender primary.
  static const ColorScheme dark = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFCDB9F2), // lavender tint of the purple, 10.62 on surface
    onPrimary: Color(0xFF2A1250), // 9.08
    primaryContainer: NysanaBrand.purple,
    onPrimaryContainer: Color(0xFFEADFF7), // 10.59
    secondary: NysanaBrand.gold, // 10.71 on surface
    onSecondary: _ink, // 9.66
    secondaryContainer: Color(0xFF5A4310), // deep gold
    onSecondaryContainer: Color(0xFFF6E6BC), // 7.56
    error: _darkError,
    onError: _darkOnError,
    errorContainer: _darkErrorContainer,
    onErrorContainer: _darkOnErrorContainer,
    surface: Color(0xFF150C26), // hue 261°, lightness 10 %
    onSurface: NysanaBrand.cream, // 17.36
    onSurfaceVariant: Color(0xFFCBC1DA), // 7.57 on Highest
    surfaceContainerLowest: Color(0xFF100820), // inset fields
    surfaceContainerLow: Color(0xFF1E1433), // cards
    surfaceContainer: Color(0xFF241839), // bottom bar
    surfaceContainerHigh: Color(0xFF2C2045), // sheets
    surfaceContainerHighest: Color(0xFF362A52),
    outline: Color(0xFF978CA8), // 5.96 on surface
    outlineVariant: Color(0xFF493D5E),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: NysanaBrand.cream,
    onInverseSurface: Color(0xFF2E2540), // 13.28
    inversePrimary: NysanaBrand.purple,
    surfaceTint: Color(0x00000000),
  );
}

/// A semantic colour: a strong [fill] with [onFill] text, and a soft
/// [container] with [onContainer] text (chips, banners).
@immutable
final class NysanaSemanticColor {
  const NysanaSemanticColor({
    required this.fill,
    required this.onFill,
    required this.container,
    required this.onContainer,
  });

  final Color fill;
  final Color onFill;
  final Color container;
  final Color onContainer;

  static NysanaSemanticColor lerp(
    NysanaSemanticColor a,
    NysanaSemanticColor b,
    double t,
  ) => NysanaSemanticColor(
    fill: Color.lerp(a.fill, b.fill, t)!,
    onFill: Color.lerp(a.onFill, b.onFill, t)!,
    container: Color.lerp(a.container, b.container, t)!,
    onContainer: Color.lerp(a.onContainer, b.onContainer, t)!,
  );

  @override
  bool operator ==(Object other) =>
      other is NysanaSemanticColor &&
      other.fill == fill &&
      other.onFill == onFill &&
      other.container == container &&
      other.onContainer == onContainer;

  @override
  int get hashCode => Object.hash(fill, onFill, container, onContainer);
}

/// Colours outside the Material scheme: the gold accent and the semantic
/// set (success, warning, error, info). Installed by `NysanaTheme` as a
/// theme extension; read with [NysanaColors.of].
@immutable
final class NysanaColors extends ThemeExtension<NysanaColors> {
  const NysanaColors({
    required this.accent,
    required this.onAccent,
    required this.success,
    required this.warning,
    required this.error,
    required this.info,
  });

  final Color accent;
  final Color onAccent;
  final NysanaSemanticColor success;
  final NysanaSemanticColor warning;

  /// The same four colours as the scheme's error roles.
  final NysanaSemanticColor error;
  final NysanaSemanticColor info;

  static const NysanaColors light = NysanaColors(
    accent: NysanaBrand.gold,
    onAccent: _ink, // 9.66
    success: NysanaSemanticColor(
      fill: Color(0xFF1E7A3C), // white on it 5.38
      onFill: Color(0xFFFFFFFF),
      container: Color(0xFFD3F0D9),
      onContainer: Color(0xFF0B3B1B), // 10.41
    ),
    warning: NysanaSemanticColor(
      fill: Color(0xFF8A5A00), // white on it 5.93
      onFill: Color(0xFFFFFFFF),
      container: Color(0xFFFCE8C2),
      onContainer: Color(0xFF3F2A00), // 11.32
    ),
    error: NysanaSemanticColor(
      fill: _lightError,
      onFill: _lightOnError,
      container: _lightErrorContainer,
      onContainer: _lightOnErrorContainer,
    ),
    info: NysanaSemanticColor(
      fill: Color(0xFF1F5FA8), // white on it 6.44
      onFill: Color(0xFFFFFFFF),
      container: Color(0xFFDCE8F8),
      onContainer: Color(0xFF0B2A52), // 11.55
    ),
  );

  static const NysanaColors dark = NysanaColors(
    accent: NysanaBrand.gold,
    onAccent: _ink, // 9.66
    success: NysanaSemanticColor(
      fill: Color(0xFF8FD6A0),
      onFill: Color(0xFF0B3B1B), // 7.43
      container: Color(0xFF1D5631),
      onContainer: Color(0xFFD3F0D9), // 7.10
    ),
    warning: NysanaSemanticColor(
      fill: Color(0xFFF0C26A),
      onFill: Color(0xFF3F2A00), // 8.19
      container: Color(0xFF5E4200),
      onContainer: Color(0xFFFCE8C2), // 7.74
    ),
    error: NysanaSemanticColor(
      fill: _darkError,
      onFill: _darkOnError,
      container: _darkErrorContainer,
      onContainer: _darkOnErrorContainer,
    ),
    info: NysanaSemanticColor(
      fill: Color(0xFFA8C8F5),
      onFill: Color(0xFF0B2A52), // 8.35
      container: Color(0xFF1B4479),
      onContainer: Color(0xFFDCE8F8), // 7.88
    ),
  );

  /// The extension of the ambient theme; falls back to the token set of the
  /// theme's brightness when the app did not install `NysanaTheme`.
  static NysanaColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<NysanaColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  NysanaColors copyWith({
    Color? accent,
    Color? onAccent,
    NysanaSemanticColor? success,
    NysanaSemanticColor? warning,
    NysanaSemanticColor? error,
    NysanaSemanticColor? info,
  }) => NysanaColors(
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    success: success ?? this.success,
    warning: warning ?? this.warning,
    error: error ?? this.error,
    info: info ?? this.info,
  );

  @override
  NysanaColors lerp(covariant NysanaColors? other, double t) {
    if (other == null) return this;
    return NysanaColors(
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      success: NysanaSemanticColor.lerp(success, other.success, t),
      warning: NysanaSemanticColor.lerp(warning, other.warning, t),
      error: NysanaSemanticColor.lerp(error, other.error, t),
      info: NysanaSemanticColor.lerp(info, other.info, t),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NysanaColors &&
      other.accent == accent &&
      other.onAccent == onAccent &&
      other.success == success &&
      other.warning == warning &&
      other.error == error &&
      other.info == info;

  @override
  int get hashCode =>
      Object.hash(accent, onAccent, success, warning, error, info);
}

/// Opacities applied to theme colours to show a state (Material 3 values).
abstract final class NysanaOpacity {
  /// Disabled text, labels and icons: onSurface at 38 %. WCAG exempts
  /// inactive components from contrast minimums.
  static const double disabledContent = 0.38;

  /// Disabled field fill: onSurface at 4 % over the page, in place of the
  /// enabled field's white (light) or inset (dark) fill.
  static const double disabledFill = 0.04;
}

/// Spacing scale (logical pixels), a 4-pt grid.
abstract final class NysanaSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

/// Corner radii.
abstract final class NysanaRadii {
  /// Chips' inner parts, small badges.
  static const double sm = 8;

  /// Buttons, fields, banners.
  static const double md = 12;

  /// Cards.
  static const double lg = 16;

  /// Top corners of bottom sheets.
  static const double xl = 24;

  /// Fully rounded ends (status chips).
  static const double pill = 999;
}

/// Component sizes.
abstract final class NysanaSizes {
  /// Height of every button; also the minimum touch target.
  static const double buttonHeight = 48;
  static const double minTouchTarget = 48;

  /// Minimum height of a status chip.
  static const double chipHeight = 28;

  /// Height of the bottom navigation bar.
  static const double bottomBarHeight = 72;

  static const double iconSm = 16;
  static const double iconMd = 20;
  static const double iconLg = 24;

  /// The illustration icon of an empty state.
  static const double iconXl = 48;

  /// Diameter and stroke of the loading spinner inside a button.
  static const double spinner = 18;
  static const double spinnerStroke = 2;

  static const double borderWidth = 1;
  static const double focusBorderWidth = 2;

  /// Width cap of text blocks (empty state message) on wide screens.
  static const double readableWidth = 360;

  /// Width cap of a screen's content column on wide (web) screens.
  static const double contentMaxWidth = 640;
}

/// The type scale. Inter only, in the four bundled weights (400–700).
/// Line heights are ratios of the font size.
abstract final class NysanaTypeScale {
  static const String fontFamily = 'Inter';
  static const String package = 'nysana_ui';

  static const TextStyle displayLarge = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 57,
    height: 64 / 57,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.25,
  );
  static const TextStyle displayMedium = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 45,
    height: 52 / 45,
    fontWeight: FontWeight.w400,
  );
  static const TextStyle displaySmall = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 36,
    height: 44 / 36,
    fontWeight: FontWeight.w400,
  );
  static const TextStyle headlineLarge = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 32,
    height: 40 / 32,
    fontWeight: FontWeight.w700,
  );
  static const TextStyle headlineMedium = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 28,
    height: 36 / 28,
    fontWeight: FontWeight.w700,
  );
  static const TextStyle headlineSmall = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 24,
    height: 32 / 24,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle titleLarge = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 22,
    height: 28 / 22,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle titleMedium = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 16,
    height: 24 / 16,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.15,
  );
  static const TextStyle titleSmall = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.1,
  );
  static const TextStyle bodyLarge = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 16,
    height: 24 / 16,
    fontWeight: FontWeight.w400,
  );
  static const TextStyle bodyMedium = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w400,
  );
  static const TextStyle bodySmall = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w400,
  );
  static const TextStyle labelLarge = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.1,
  );
  static const TextStyle labelMedium = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.5,
  );
  static const TextStyle labelSmall = TextStyle(
    fontFamily: fontFamily,
    package: package,
    fontSize: 11,
    height: 16 / 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.5,
  );

  static const TextTheme textTheme = TextTheme(
    displayLarge: displayLarge,
    displayMedium: displayMedium,
    displaySmall: displaySmall,
    headlineLarge: headlineLarge,
    headlineMedium: headlineMedium,
    headlineSmall: headlineSmall,
    titleLarge: titleLarge,
    titleMedium: titleMedium,
    titleSmall: titleSmall,
    bodyLarge: bodyLarge,
    bodyMedium: bodyMedium,
    bodySmall: bodySmall,
    labelLarge: labelLarge,
    labelMedium: labelMedium,
    labelSmall: labelSmall,
  );
}
