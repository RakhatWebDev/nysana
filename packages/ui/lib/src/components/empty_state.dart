import 'package:flutter/material.dart';

import '../tokens.dart';
import 'nysana_button.dart';

/// What a screen shows when it has nothing yet: an [icon], a [title], an
/// optional [message] and an optional action button.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  }) : assert(
         (actionLabel == null) == (onAction == null),
         'actionLabel and onAction go together',
       );

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(NysanaSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: NysanaSizes.readableWidth,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: NysanaSizes.iconXl,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(height: NysanaSpacing.lg),
              Text(
                title,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              if (message != null) ...[
                const SizedBox(height: NysanaSpacing.sm),
                Text(
                  message!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              if (actionLabel != null) ...[
                const SizedBox(height: NysanaSpacing.xl),
                NysanaButton(
                  label: actionLabel!,
                  onPressed: onAction,
                  variant: NysanaButtonVariant.secondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
