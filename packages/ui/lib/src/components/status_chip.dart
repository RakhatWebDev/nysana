import 'package:flutter/material.dart';

import '../tokens.dart';

/// What a [StatusChip] reports.
enum StatusKind { neutral, success, warning, error, info }

/// A small, non-interactive pill with a status label (e.g. "Confirmed"),
/// coloured by its [kind] from the semantic container colours.
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    this.kind = StatusKind.neutral,
    this.icon,
  });

  final String label;
  final StatusKind kind;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = NysanaColors.of(context);
    final (background, foreground) = switch (kind) {
      StatusKind.neutral => (
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
      StatusKind.success => (
        colors.success.container,
        colors.success.onContainer,
      ),
      StatusKind.warning => (
        colors.warning.container,
        colors.warning.onContainer,
      ),
      StatusKind.error => (colors.error.container, colors.error.onContainer),
      StatusKind.info => (colors.info.container, colors.info.onContainer),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(NysanaRadii.pill),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: NysanaSizes.chipHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: NysanaSpacing.md),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: NysanaSizes.iconSm, color: foreground),
                const SizedBox(width: NysanaSpacing.xs),
              ],
              Text(
                label,
                style: NysanaTypeScale.labelMedium.copyWith(color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
