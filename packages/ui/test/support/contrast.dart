import 'dart:math' as math;
import 'dart:ui';

/// WCAG 2.x contrast ratio: (L1 + 0.05) / (L2 + 0.05), L1 the lighter.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
