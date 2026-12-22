// Every colour and size of Nysana Live lives in this file. Apps never write
// a colour literal (a test guards `apps/`); they read the theme, these
// tokens, or `NysanaColors.of(context)`.
//
// Contrast of each pair is checked by test/theme/contrast_test.dart
// (WCAG AA, 4.5:1 for text). Measured ratios are in the comments.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The brand colours: blue + graphite (owner's design pack «Nysana Live —
/// 80 экранов», Dec 2026; replaces the purple/gold/cream of spec §1).
abstract final class NysanaBrand {
  /// Brand blue: light-scheme primary (white on it 5.59).
  static const Color blue = Color(0xFF245BEA);

  /// Light blue: dark-scheme primary; titles on graphite.
  static const Color sky = Color(0xFF79A1FF);

  /// Graphite: the light-scheme ink; QR codes and share images.
  static const Color graphite = Color(0xFF111B2B);

  /// Premium hero backgrounds are intentionally dark in both app themes.
  /// These are presentation tokens, never score or status colours.
  static const Color heroStart = Color(0xFF172E58);
  static const Color heroEnd = Color(0xFF101722);
  static const Color heroInk = Color(0xFFF2F5FC);
  static const Color heroMuted = Color(0xFFC7D6F1);

  /// Mist: the light page background; text on graphite images.
  static const Color mist = Color(0xFFF3F6FA);

  /// Medal gold: records, winners, first place. A fill only, never text on
  /// a light page (1.7:1 on mist).
  static const Color gold = Color(0xFFE7BE5A);
}

// Shared by the colour scheme and [NysanaColors], so each lives once.
const _lightError = Color(0xFFBD3142); // white on it 5.62
const _lightOnError = Color(0xFFFFFFFF);
const _lightErrorContainer = Color(0xFFFDE9EC);
const _lightOnErrorContainer = Color(0xFF5C0F1A); // 11.73
const _darkError = Color(0xFFFF9BA6);
const _darkOnError = Color(0xFF4A0E18); // 7.67
const _darkErrorContainer = Color(0xFF432A39);
const _darkOnErrorContainer = Color(0xFFFFD9DE); // 9.96
const _ink = Color(0xFF24123F); // dark ink for text on gold, 9.66
const _tint = Color(0xFFE8EFFF); // selected chip / tab under blue
const _onTint = Color(0xFF0E2A6B); // 11.66
const _darkTint = Color(0xFF203960);
const _darkOnTint = Color(0xFFDCE6FF); // 9.26

/// The two Material 3 colour schemes, written out role by role.
///
/// Not `ColorScheme.fromSeed`: tonal generation would shift the brand
/// colours.
abstract final class NysanaColorSchemes {
  /// Mist page, white cards, blue primary, graphite ink.
  static const ColorScheme light = ColorScheme(
    brightness: Brightness.light,
    primary: NysanaBrand.blue, // 4.96 on surface2, 5.59 on white
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: _tint,
    onPrimaryContainer: _onTint,
    secondary: Color(0xFF3D5170), // slate, white on it 8.05
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: _tint, // nav indicator: tint under blue
    onSecondaryContainer: _onTint,
    error: _lightError,
    onError: _lightOnError,
    errorContainer: _lightErrorContainer,
    onErrorContainer: _lightOnErrorContainer,
    surface: NysanaBrand.mist,
    onSurface: NysanaBrand.graphite,
    onSurfaceVariant: Color(0xFF58677D), // muted, 5.11 on Highest
    // Cards, fields, the bottom bar and sheets are white on the mist page;
    // Highest is the nested surface (surface2).
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFFFFFFF),
    surfaceContainer: Color(0xFFFFFFFF),
    surfaceContainerHigh: Color(0xFFFFFFFF),
    surfaceContainerHighest: Color(0xFFEDF2F8),
    outline: Color(0xFF7A8799), // 3.37 on mist (≥ 3 for borders)
    outlineVariant: Color(0xFFDFE6EF), // dividers, card edges
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF1C2738), // snackbars
    onInverseSurface: Color(0xFFF2F5FC), // 13.78
    inversePrimary: NysanaBrand.sky,
    surfaceTint: Color(0x00000000), // no elevation tint: surfaces are explicit
  );

  /// Graphite-blue page, light text, light-blue primary.
  static const ColorScheme dark = ColorScheme(
    brightness: Brightness.dark,
    primary: NysanaBrand.sky, // 4.89 on Highest, 7.16 on surface
    onPrimary: Color(0xFF0B1A3A), // 6.83
    primaryContainer: _darkTint,
    onPrimaryContainer: _darkOnTint,
    secondary: Color(0xFFA9B7CD),
    onSecondary: Color(0xFF101722), // 8.86
    secondaryContainer: _darkTint,
    onSecondaryContainer: _darkOnTint,
    error: _darkError,
    onError: _darkOnError,
    errorContainer: _darkErrorContainer,
    onErrorContainer: _darkOnErrorContainer,
    surface: Color(0xFF101722),
    onSurface: Color(0xFFF2F5FC),
    onSurfaceVariant: Color(0xFFA9B7CD), // 6.05 on Highest
    surfaceContainerLowest: Color(0xFF0B111A), // inset fields
    surfaceContainerLow: Color(0xFF192331), // cards
    surfaceContainer: Color(0xFF192331), // bottom bar
    surfaceContainerHigh: Color(0xFF202E40), // sheets
    surfaceContainerHighest: Color(0xFF26364A),
    outline: Color(0xFF7D8CA3), // 5.27 on surface
    outlineVariant: Color(0xFF304054),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFF2F5FC),
    onInverseSurface: Color(0xFF1C2738),
    inversePrimary: NysanaBrand.blue,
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

/// Colours outside the Material scheme: the medal-gold accent and the semantic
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
      fill: Color(0xFF06794D), // white on it 5.45
      onFill: Color(0xFFFFFFFF),
      container: Color(0xFFE2F6EC),
      onContainer: Color(0xFF053D27), // 10.94
    ),
    warning: NysanaSemanticColor(
      fill: Color(0xFF8B5608), // white on it 6.12
      onFill: Color(0xFFFFFFFF),
      container: Color(0xFFFFF0D2),
      onContainer: Color(0xFF3F2700), // 12.42
    ),
    error: NysanaSemanticColor(
      fill: _lightError,
      onFill: _lightOnError,
      container: _lightErrorContainer,
      onContainer: _lightOnErrorContainer,
    ),
    info: NysanaSemanticColor(
      fill: NysanaBrand.blue, // white on it 5.59
      onFill: Color(0xFFFFFFFF),
      container: _tint,
      onContainer: _onTint, // 11.66
    ),
  );

  static const NysanaColors dark = NysanaColors(
    accent: NysanaBrand.gold,
    onAccent: _ink, // 9.66
    success: NysanaSemanticColor(
      fill: Color(0xFF6AE4B1),
      onFill: Color(0xFF0A2E22), // 9.35
      container: Color(0xFF193B35),
      onContainer: Color(0xFFC8F5E1), // 10.24
    ),
    warning: NysanaSemanticColor(
      fill: Color(0xFFFFD080),
      onFill: Color(0xFF3A2600), // 10.01
      container: Color(0xFF403523),
      onContainer: Color(0xFFFFE9BF), // 10.08
    ),
    error: NysanaSemanticColor(
      fill: _darkError,
      onFill: _darkOnError,
      container: _darkErrorContainer,
      onContainer: _darkOnErrorContainer,
    ),
    info: NysanaSemanticColor(
      fill: NysanaBrand.sky,
      onFill: Color(0xFF0B1A3A), // 6.83
      container: _darkTint,
      onContainer: _darkOnTint, // 9.26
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

  /// Height of the glass capsule of the bottom bar, its gap to the
  /// screen's sides, and to the bottom edge when the system leaves none:
  /// capsule and gap take [bottomBarHeight] together.
  static const double glassBarHeight = 64;
  static const double glassBarMargin = 12;
  static const double glassBarGap = bottomBarHeight - glassBarHeight;

  /// Side of an [NysanaIconTile] in a card row, and in an empty state.
  static const double iconTile = 44;
  static const double iconTileLarge = 72;

  /// Diameter of the round button of the bar's central (prominent) tab.
  static const double prominentTab = 44;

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

/// The look of [NysanaGlass] panes (the Liquid Glass layer: bottom bar and
/// other controls that float above content), one set per brightness.
///
/// [fill] is opaque enough that labels on it keep 4.5:1 over any surface
/// or primary colour of the theme scrolling under it (see contrast_test).
@immutable
final class NysanaGlassStyle extends ThemeExtension<NysanaGlassStyle> {
  const NysanaGlassStyle({
    required this.enabled,
    required this.fill,
    required this.rim,
    required this.highlight,
    required this.blur,
    required this.saturation,
  });

  /// Off: every glass pane is drawn as a solid surface instead (for a
  /// «reduce transparency» setting, or a slow device).
  final bool enabled;

  /// The tint over the blurred backdrop.
  final Color fill;

  /// The hairline edge.
  final Color rim;

  /// The light that falls on the top half of the pane.
  final Color highlight;

  /// Blur sigma of the backdrop, logical pixels.
  final double blur;

  /// Saturation factor of the backdrop (1 keeps it as is).
  final double saturation;

  static const NysanaGlassStyle light = NysanaGlassStyle(
    enabled: true,
    fill: Color(0xDBFFFFFF), // white, 86 %
    rim: Color(0xB3FFFFFF),
    highlight: Color(0x80FFFFFF),
    blur: 20,
    saturation: 1.6,
  );

  static const NysanaGlassStyle dark = NysanaGlassStyle(
    enabled: true,
    fill: Color(0xD9192331), // dark surface container, 85 %
    rim: Color(0x26FFFFFF),
    highlight: Color(0x14FFFFFF),
    blur: 20,
    saturation: 1.6,
  );

  @override
  NysanaGlassStyle copyWith({
    bool? enabled,
    Color? fill,
    Color? rim,
    Color? highlight,
    double? blur,
    double? saturation,
  }) => NysanaGlassStyle(
    enabled: enabled ?? this.enabled,
    fill: fill ?? this.fill,
    rim: rim ?? this.rim,
    highlight: highlight ?? this.highlight,
    blur: blur ?? this.blur,
    saturation: saturation ?? this.saturation,
  );

  @override
  NysanaGlassStyle lerp(NysanaGlassStyle? other, double t) {
    if (other == null) return this;
    return NysanaGlassStyle(
      enabled: t < 0.5 ? enabled : other.enabled,
      fill: Color.lerp(fill, other.fill, t)!,
      rim: Color.lerp(rim, other.rim, t)!,
      highlight: Color.lerp(highlight, other.highlight, t)!,
      blur: ui.lerpDouble(blur, other.blur, t)!,
      saturation: ui.lerpDouble(saturation, other.saturation, t)!,
    );
  }
}
