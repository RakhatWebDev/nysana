import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/contrast.dart';

/// WCAG AA for normal-size text.
const _text = 4.5;

/// WCAG AA for non-text UI parts (field borders), SC 1.4.11.
const _nonText = 3.0;

void main() {
  for (final brightness in Brightness.values) {
    final theme = NysanaTheme.of(brightness);
    final s = theme.colorScheme;
    final c = theme.extension<NysanaColors>()!;

    group('$brightness', () {
      final surfaces = {
        'surface': s.surface,
        'surfaceContainerLowest': s.surfaceContainerLowest,
        'surfaceContainerLow': s.surfaceContainerLow,
        'surfaceContainer': s.surfaceContainer,
        'surfaceContainerHigh': s.surfaceContainerHigh,
        'surfaceContainerHighest': s.surfaceContainerHighest,
      };

      test('body and secondary text read on every surface', () {
        for (final MapEntry(key: name, value: bg) in surfaces.entries) {
          expect(
            contrastRatio(s.onSurface, bg),
            greaterThanOrEqualTo(_text),
            reason: 'onSurface on $name',
          );
          expect(
            contrastRatio(s.onSurfaceVariant, bg),
            greaterThanOrEqualTo(_text),
            reason: 'onSurfaceVariant on $name',
          );
        }
      });

      test('the scaffold background is the surface', () {
        expect(theme.scaffoldBackgroundColor, s.surface);
      });

      test('primary works as text (text buttons) on every surface', () {
        for (final MapEntry(key: name, value: bg) in surfaces.entries) {
          expect(
            contrastRatio(s.primary, bg),
            greaterThanOrEqualTo(_text),
            reason: 'primary on $name',
          );
        }
      });

      test('error works as text (field label, error message) everywhere', () {
        // The disabled label and text (onSurface at 38 %) are not checked:
        // WCAG 1.4.3 exempts inactive components.
        for (final MapEntry(key: name, value: bg) in surfaces.entries) {
          expect(
            contrastRatio(s.error, bg),
            greaterThanOrEqualTo(_text),
            reason: 'error on $name',
          );
        }
      });

      test('every on-colour reads on its fill', () {
        final pairs = {
          'onPrimary/primary': (s.onPrimary, s.primary),
          'onPrimaryContainer/primaryContainer': (
            s.onPrimaryContainer,
            s.primaryContainer,
          ),
          'onSecondary/secondary': (s.onSecondary, s.secondary),
          'onSecondaryContainer/secondaryContainer': (
            s.onSecondaryContainer,
            s.secondaryContainer,
          ),
          'onError/error': (s.onError, s.error),
          'onErrorContainer/errorContainer': (
            s.onErrorContainer,
            s.errorContainer,
          ),
          'onInverseSurface/inverseSurface': (
            s.onInverseSurface,
            s.inverseSurface,
          ),
          'onAccent/accent': (c.onAccent, c.accent),
        };
        for (final (name, semantic) in [
          ('success', c.success),
          ('warning', c.warning),
          ('error', c.error),
          ('info', c.info),
        ]) {
          pairs['$name onFill/fill'] = (semantic.onFill, semantic.fill);
          pairs['$name onContainer/container'] = (
            semantic.onContainer,
            semantic.container,
          );
        }
        for (final MapEntry(key: name, value: (fg, bg)) in pairs.entries) {
          expect(
            contrastRatio(fg, bg),
            greaterThanOrEqualTo(_text),
            reason: '$brightness $name',
          );
        }
      });

      test('field borders stand out from the field and the page', () {
        for (final bg in [s.surface, s.surfaceContainerLowest]) {
          expect(contrastRatio(s.outline, bg), greaterThanOrEqualTo(_nonText));
        }
      });
    });
  }

  test('gold is a medal fill, never text on the light page', () {
    // ≈1.7:1 — unreadable, so no text role of the light scheme is gold.
    expect(contrastRatio(NysanaBrand.gold, NysanaBrand.mist), lessThan(2));
    final s = NysanaTheme.light().colorScheme;
    final textRoles = [
      s.onSurface,
      s.onSurfaceVariant,
      s.primary,
      s.onPrimaryContainer,
      s.onSecondaryContainer,
      s.onErrorContainer,
    ];
    expect(textRoles, isNot(contains(NysanaBrand.gold)));
    final t = NysanaTheme.light().textTheme;
    for (final style in [t.bodyLarge, t.bodyMedium, t.titleMedium]) {
      expect(style!.color, isNot(NysanaBrand.gold));
    }
  });
}
