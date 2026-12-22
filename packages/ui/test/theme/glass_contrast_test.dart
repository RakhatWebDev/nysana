import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/contrast.dart';

/// The bar's labels must stay readable (WCAG AA, 4.5:1) on its glass
/// whatever the page shows under it: every surface of the theme and its
/// blue (the week and progress cards). The blur only averages these
/// colours, so the plain blend of the fill over each is the worst case.
void main() {
  for (final brightness in Brightness.values) {
    final theme = NysanaTheme.of(brightness);
    final s = theme.colorScheme;
    final glass = theme.extension<NysanaGlassStyle>()!;

    test('$brightness: bar labels read on glass over any backdrop', () {
      final backdrops = {
        'surface': s.surface,
        'surfaceContainerLowest': s.surfaceContainerLowest,
        'surfaceContainer': s.surfaceContainer,
        'surfaceContainerHighest': s.surfaceContainerHighest,
        'primary': s.primary,
        'primaryContainer': s.primaryContainer,
      };
      final labels = {
        'onSurface': s.onSurface,
        'onSurfaceVariant': s.onSurfaceVariant,
        'primary': s.primary,
      };
      for (final MapEntry(key: under, value: backdrop) in backdrops.entries) {
        final pane = Color.alphaBlend(glass.fill, backdrop);
        for (final MapEntry(key: name, value: label) in labels.entries) {
          expect(
            contrastRatio(label, pane),
            greaterThanOrEqualTo(4.5),
            reason: '$name on glass over $under',
          );
        }
      }
    });
  }
}
