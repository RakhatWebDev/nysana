import 'package:flutter/material.dart';

import '../tokens.dart';

/// A determinate presentation of a real ratio, e.g. hit rate or a goal.
/// Clamping is visual only; callers keep and display the original totals.
class NysanaMeter extends StatelessWidget {
  const NysanaMeter({
    super.key,
    required this.value,
    this.semanticsLabel,
    this.onHero = false,
  });

  final double value;
  final String? semanticsLabel;
  final bool onHero;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fraction = value.isFinite ? value.clamp(0.0, 1.0).toDouble() : 0.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(NysanaRadii.pill),
      child: LinearProgressIndicator(
        value: fraction,
        minHeight: 8,
        color: onHero ? NysanaBrand.sky : scheme.primary,
        backgroundColor: onHero
            ? NysanaBrand.heroInk.withValues(alpha: .16)
            : scheme.surfaceContainerHighest,
        semanticsLabel: semanticsLabel,
      ),
    );
  }
}
