import 'package:flutter/material.dart';

import '../tokens.dart';
import 'icon_tile.dart';
import 'nysana_card.dart';

/// Shared navigation/data tile. At narrow widths or large text scales,
/// the optional trailing status is placed on its own line.
class NysanaFeatureCard extends StatelessWidget {
  const NysanaFeatureCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.showChevron = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.titleMedium),
        if (subtitle case final value? when value.isNotEmpty) ...[
          const SizedBox(height: NysanaSpacing.xs),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
    return NysanaCard(
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked =
              trailing != null &&
              (constraints.maxWidth < 340 ||
                  MediaQuery.textScalerOf(context).scale(14) > 19);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  NysanaIconTile(icon),
                  const SizedBox(width: NysanaSpacing.md),
                  Expanded(child: details),
                  if (trailing != null && !stacked) ...[
                    const SizedBox(width: NysanaSpacing.sm),
                    trailing!,
                  ],
                  if (onTap != null && showChevron) ...[
                    const SizedBox(width: NysanaSpacing.sm),
                    Icon(
                      Icons.chevron_right,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
              if (stacked) ...[
                const SizedBox(height: NysanaSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: trailing!,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
