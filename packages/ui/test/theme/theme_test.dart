import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

/// Faces bundled in pubspec.yaml; any other weight would be synthesised.
const _bundledWeights = {
  FontWeight.w400,
  FontWeight.w500,
  FontWeight.w600,
  FontWeight.w700,
};

Map<String, TextStyle?> _styles(TextTheme t) => {
  'displayLarge': t.displayLarge,
  'displayMedium': t.displayMedium,
  'displaySmall': t.displaySmall,
  'headlineLarge': t.headlineLarge,
  'headlineMedium': t.headlineMedium,
  'headlineSmall': t.headlineSmall,
  'titleLarge': t.titleLarge,
  'titleMedium': t.titleMedium,
  'titleSmall': t.titleSmall,
  'bodyLarge': t.bodyLarge,
  'bodyMedium': t.bodyMedium,
  'bodySmall': t.bodySmall,
  'labelLarge': t.labelLarge,
  'labelMedium': t.labelMedium,
  'labelSmall': t.labelSmall,
};

void main() {
  test('brand colours are exact (design pack, Dec 2026)', () {
    expect(NysanaBrand.blue, const Color(0xFF245BEA));
    expect(NysanaBrand.sky, const Color(0xFF79A1FF));
    expect(NysanaBrand.graphite, const Color(0xFF111B2B));
    expect(NysanaBrand.mist, const Color(0xFFF3F6FA));
    expect(NysanaBrand.gold, const Color(0xFFE7BE5A));
  });

  test('light: blue primary, graphite ink, mist page, white cards', () {
    final theme = NysanaTheme.light();
    expect(theme.useMaterial3, isTrue);
    expect(theme.brightness, Brightness.light);
    expect(theme.colorScheme.primary, NysanaBrand.blue);
    expect(theme.colorScheme.onSurface, NysanaBrand.graphite);
    expect(theme.colorScheme.surface, NysanaBrand.mist);
    expect(theme.scaffoldBackgroundColor, NysanaBrand.mist);
    expect(theme.colorScheme.surfaceContainerLow, const Color(0xFFFFFFFF));
  });

  test('dark: light-blue primary on dark blue-grey surfaces', () {
    final theme = NysanaTheme.dark();
    final s = theme.colorScheme;
    expect(theme.brightness, Brightness.dark);
    expect(s.primary, NysanaBrand.sky);
    final blueHue = HSLColor.fromColor(NysanaBrand.blue).hue;
    for (final surface in [
      s.surface,
      s.surfaceContainerLowest,
      s.surfaceContainerLow,
      s.surfaceContainer,
      s.surfaceContainerHigh,
      s.surfaceContainerHighest,
    ]) {
      final hsl = HSLColor.fromColor(surface);
      expect((hsl.hue - blueHue).abs(), lessThan(15), reason: '$surface');
      expect(hsl.lightness, lessThan(0.3), reason: '$surface');
    }
  });

  test('schemes are the explicit token schemes, not fromSeed', () {
    expect(NysanaTheme.light().colorScheme, NysanaColorSchemes.light);
    expect(NysanaTheme.dark().colorScheme, NysanaColorSchemes.dark);
    expect(
      NysanaTheme.of(Brightness.dark).colorScheme,
      NysanaColorSchemes.dark,
    );
  });

  test('semantic colours ride along as a theme extension', () {
    expect(NysanaTheme.light().extension<NysanaColors>(), NysanaColors.light);
    expect(NysanaTheme.dark().extension<NysanaColors>(), NysanaColors.dark);
    for (final b in Brightness.values) {
      final theme = NysanaTheme.of(b);
      final c = theme.extension<NysanaColors>()!;
      final s = theme.colorScheme;
      expect(c.error.fill, s.error);
      expect(c.error.onFill, s.onError);
      expect(c.error.container, s.errorContainer);
      expect(c.error.onContainer, s.onErrorContainer);
      expect(c.accent, NysanaBrand.gold);
    }
  });

  test('NysanaColors lerps between the schemes', () {
    final mid = NysanaColors.light.lerp(NysanaColors.dark, 0.5);
    expect(
      mid.success.fill,
      Color.lerp(
        NysanaColors.light.success.fill,
        NysanaColors.dark.success.fill,
        0.5,
      ),
    );
    expect(NysanaColors.light.lerp(NysanaColors.dark, 1), NysanaColors.dark);
    expect(NysanaColors.light.lerp(null, 0.5), NysanaColors.light);
  });

  test('every text style is Inter from this package, in a bundled weight', () {
    for (final b in Brightness.values) {
      final theme = NysanaTheme.of(b);
      for (final MapEntry(key: name, value: style) in _styles(
        theme.textTheme,
      ).entries) {
        expect(
          style?.fontFamily,
          'packages/nysana_ui/Inter',
          reason: '$b $name',
        );
        expect(
          _bundledWeights,
          contains(style?.fontWeight),
          reason: '$b $name',
        );
        expect(style?.color, theme.colorScheme.onSurface, reason: '$b $name');
      }
      expect(
        theme.primaryTextTheme.bodyMedium?.fontFamily,
        'packages/nysana_ui/Inter',
      );
    }
  });

  test('the type scale is the token scale', () {
    final t = NysanaTheme.light().textTheme;
    expect(t.bodyMedium!.fontSize, NysanaTypeScale.bodyMedium.fontSize);
    expect(t.titleLarge!.fontSize, NysanaTypeScale.titleLarge.fontSize);
    expect(t.labelLarge!.fontWeight, NysanaTypeScale.labelLarge.fontWeight);
  });

  test('buttons share the token height and radius', () {
    for (final b in Brightness.values) {
      final theme = NysanaTheme.of(b);
      for (final style in [
        theme.filledButtonTheme.style!,
        theme.outlinedButtonTheme.style!,
        theme.textButtonTheme.style!,
      ]) {
        expect(
          style.minimumSize!.resolve({})!.height,
          NysanaSizes.buttonHeight,
        );
        final shape = style.shape!.resolve({})! as RoundedRectangleBorder;
        expect(shape.borderRadius, BorderRadius.circular(NysanaRadii.md));
      }
    }
  });

  test('the field fill dims when disabled and stays put otherwise', () {
    for (final b in Brightness.values) {
      final theme = NysanaTheme.of(b);
      final s = theme.colorScheme;
      final fill = theme.inputDecorationTheme.fillColor!;
      Color resolve(Set<WidgetState> states) =>
          WidgetStateProperty.resolveAs(fill, states);
      for (final states in [
        <WidgetState>{},
        {WidgetState.focused},
        {WidgetState.error},
        {WidgetState.focused, WidgetState.error},
      ]) {
        expect(resolve(states), s.surfaceContainerLowest, reason: '$b $states');
      }
      final dimmed = s.onSurface.withValues(alpha: NysanaOpacity.disabledFill);
      expect(resolve({WidgetState.disabled}), dimmed, reason: '$b');
      expect(resolve({WidgetState.disabled, WidgetState.error}), dimmed);
    }
  });

  test('density is fixed so web, desktop and Android lay out alike', () {
    expect(NysanaTheme.light().visualDensity, VisualDensity.standard);
    expect(
      NysanaTheme.light().materialTapTargetSize,
      MaterialTapTargetSize.padded,
    );
  });

  test('NysanaTheme caches one ThemeData per brightness', () {
    expect(identical(NysanaTheme.light(), NysanaTheme.light()), isTrue);
    expect(
      identical(NysanaTheme.dark(), NysanaTheme.of(Brightness.dark)),
      isTrue,
    );
  });

  testWidgets('NysanaColors.of falls back when the theme lacks it', (
    tester,
  ) async {
    late NysanaColors seen;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Builder(
          builder: (context) {
            seen = NysanaColors.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(seen, NysanaColors.dark);
  });
}
