import 'package:flutter/material.dart';

import 'tokens.dart';

/// The Nysana Live Material 3 themes. Every value comes from `tokens.dart`.
///
/// ```dart
/// MaterialApp(theme: NysanaTheme.light(), darkTheme: NysanaTheme.dark());
/// ```
abstract final class NysanaTheme {
  static final ThemeData _light = _build(
    NysanaColorSchemes.light,
    NysanaColors.light,
    NysanaGlassStyle.light,
  );
  static final ThemeData _dark = _build(
    NysanaColorSchemes.dark,
    NysanaColors.dark,
    NysanaGlassStyle.dark,
  );

  /// Mist page, white cards, blue primary, medal-gold accent.
  static ThemeData light() => _light;

  /// Graphite page, light text, light-blue primary, medal-gold accent.
  static ThemeData dark() => _dark;

  static ThemeData of(Brightness brightness) =>
      brightness == Brightness.dark ? _dark : _light;

  static ThemeData _build(
    ColorScheme scheme,
    NysanaColors colors,
    NysanaGlassStyle glass,
  ) {
    final text = NysanaTypeScale.textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    final buttonShape = WidgetStatePropertyAll<OutlinedBorder>(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NysanaRadii.md),
      ),
    );
    const buttonPadding = WidgetStatePropertyAll<EdgeInsetsGeometry>(
      EdgeInsets.symmetric(horizontal: NysanaSpacing.xl),
    );
    const buttonMinSize = WidgetStatePropertyAll<Size>(
      Size(NysanaSizes.minTouchTarget, NysanaSizes.buttonHeight),
    );
    const buttonText = WidgetStatePropertyAll<TextStyle>(
      NysanaTypeScale.labelLarge,
    );
    const buttonIconSize = WidgetStatePropertyAll<double>(NysanaSizes.iconMd);
    OutlineInputBorder fieldBorder(Color color, double width) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(NysanaRadii.md),
          borderSide: BorderSide(color: color, width: width),
        );
    // Field label colour by state, in Material's precedence: disabled, then
    // error, then focused.
    Color fieldLabel(Set<WidgetState> states) {
      if (states.contains(WidgetState.disabled)) {
        return scheme.onSurface.withValues(
          alpha: NysanaOpacity.disabledContent,
        );
      }
      if (states.contains(WidgetState.error)) return scheme.error;
      if (states.contains(WidgetState.focused)) return scheme.primary;
      return scheme.onSurfaceVariant;
    }

    return ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      fontFamily: NysanaTypeScale.fontFamily,
      package: NysanaTypeScale.package,
      textTheme: text,
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      // Fixed, so web, Windows and Android lay out alike.
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      extensions: [colors, glass],
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: buttonMinSize,
          padding: buttonPadding,
          shape: buttonShape,
          textStyle: buttonText,
          iconSize: buttonIconSize,
          elevation: const WidgetStatePropertyAll(0),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: buttonMinSize,
          padding: buttonPadding,
          shape: buttonShape,
          textStyle: buttonText,
          iconSize: buttonIconSize,
          side: WidgetStateProperty.resolveWith(
            (states) => BorderSide(
              color: states.contains(WidgetState.disabled)
                  ? scheme.outlineVariant
                  : scheme.outline,
              width: NysanaSizes.borderWidth,
            ),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: buttonMinSize,
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: NysanaSpacing.lg),
          ),
          shape: buttonShape,
          textStyle: buttonText,
          iconSize: buttonIconSize,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        // State-dependent, so InputDecorator resolves them per state rather
        // than one flat value overriding its focus, error and disabled looks.
        fillColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? scheme.onSurface.withValues(alpha: NysanaOpacity.disabledFill)
              : scheme.surfaceContainerLowest,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: NysanaSpacing.lg,
          vertical: NysanaSpacing.md,
        ),
        labelStyle: WidgetStateTextStyle.resolveWith(
          (states) =>
              NysanaTypeScale.bodyLarge.copyWith(color: fieldLabel(states)),
        ),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith(
          (states) => NysanaTypeScale.bodyMedium.copyWith(
            color: fieldLabel(states),
            fontWeight: FontWeight.w500,
          ),
        ),
        hintStyle: NysanaTypeScale.bodyLarge.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        helperStyle: NysanaTypeScale.bodySmall.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        errorStyle: NysanaTypeScale.bodySmall.copyWith(color: scheme.error),
        border: fieldBorder(scheme.outline, NysanaSizes.borderWidth),
        enabledBorder: fieldBorder(scheme.outline, NysanaSizes.borderWidth),
        disabledBorder: fieldBorder(
          scheme.outlineVariant,
          NysanaSizes.borderWidth,
        ),
        focusedBorder: fieldBorder(
          scheme.primary,
          NysanaSizes.focusBorderWidth,
        ),
        errorBorder: fieldBorder(scheme.error, NysanaSizes.borderWidth),
        focusedErrorBorder: fieldBorder(
          scheme.error,
          NysanaSizes.focusBorderWidth,
        ),
      ),
      // Design pack: a white (dark: card-coloured) bar with a hairline
      // under it, bold title, no tint or shadow when content scrolls under.
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surfaceContainer,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: scheme.surfaceTint,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: NysanaTypeScale.titleLarge.copyWith(
          color: scheme.onSurface,
          fontWeight: FontWeight.w700,
        ),
        shape: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant,
            width: NysanaSizes.borderWidth,
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        surfaceTintColor: scheme.surfaceTint,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NysanaRadii.lg),
          side: BorderSide(
            color: scheme.outlineVariant,
            width: NysanaSizes.borderWidth,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: NysanaSizes.bottomBarHeight,
        elevation: 0,
        backgroundColor: scheme.surfaceContainer,
        surfaceTintColor: scheme.surfaceTint,
        // Design pack: a tint pill behind the current tab's icon; the bar
        // drops it while its round central tab is current.
        indicatorColor: scheme.secondaryContainer,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: NysanaSizes.iconLg,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              // No tracking, and the same width selected or not: «Тренировки»
              // and «Жаттығулар» fit a fifth of a
              // 360-wide phone (design pack: 11).
              ? NysanaTypeScale.labelSmall.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                )
              : NysanaTypeScale.labelSmall.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        modalBackgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: scheme.surfaceTint,
        showDragHandle: true,
        dragHandleColor: scheme.onSurfaceVariant,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(NysanaRadii.xl),
          ),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: NysanaSizes.borderWidth,
        space: NysanaSizes.borderWidth,
      ),
    );
  }
}
