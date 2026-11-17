import 'package:flutter/material.dart';

import '../../l10n/generated/nysana_ui_localizations.dart';
import '../tokens.dart';

/// A failed load or action: the [message] (a generic one when null) and a
/// «Повторить» button that calls [onRetry].
class ErrorBanner extends StatelessWidget {
  const ErrorBanner({super.key, this.message, required this.onRetry});

  final String? message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaUiLocalizations.of(context);
    final colors = NysanaColors.of(context).error;
    return _Banner(
      icon: Icons.error_outline,
      text: message ?? l10n.errorGeneric,
      background: colors.container,
      foreground: colors.onContainer,
      action: TextButton(
        onPressed: onRetry,
        style: TextButton.styleFrom(foregroundColor: colors.onContainer),
        child: Text(l10n.retry),
      ),
    );
  }
}

/// «Нет связи»: the device is offline; shown above the content.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = NysanaColors.of(context).warning;
    return _Banner(
      icon: Icons.cloud_off_outlined,
      text: NysanaUiLocalizations.of(context).offline,
      background: colors.container,
      foreground: colors.onContainer,
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.text,
    required this.background,
    required this.foreground,
    this.action,
  });

  final IconData icon;
  final String text;
  final Color background;
  final Color foreground;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: foreground);
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(NysanaRadii.md),
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: NysanaSpacing.lg,
          end: action == null ? NysanaSpacing.lg : NysanaSpacing.xs,
          top: action == null ? NysanaSpacing.md : NysanaSpacing.xs,
          bottom: action == null ? NysanaSpacing.md : NysanaSpacing.xs,
        ),
        child: Row(
          children: [
            Icon(icon, size: NysanaSizes.iconMd, color: foreground),
            const SizedBox(width: NysanaSpacing.md),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(text, style: style),
              ),
            ),
            if (action != null) ...[
              const SizedBox(width: NysanaSpacing.sm),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
