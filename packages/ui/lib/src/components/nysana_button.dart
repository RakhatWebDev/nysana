import 'package:flutter/material.dart';

import '../../l10n/generated/nysana_ui_localizations.dart';
import '../tokens.dart';

/// The emphasis of a [NysanaButton].
enum NysanaButtonVariant {
  /// Filled purple (lavender in dark): the one main action of a screen.
  primary,

  /// Outlined: an alternative action.
  secondary,

  /// Text only: low-emphasis actions such as "Cancel".
  text,
}

/// The app button: Material 3 filled, outlined or text button styled by
/// `NysanaTheme`.
///
/// Disabled when [onPressed] is null or while [loading]; loading swaps the
/// [icon] for a spinner that screen readers announce.
class NysanaButton extends StatelessWidget {
  const NysanaButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = NysanaButtonVariant.primary,
    this.icon,
    this.loading = false,
    this.expanded = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final NysanaButtonVariant variant;
  final IconData? icon;
  final bool loading;

  /// Fill the available width (forms, sheets).
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final callback = loading ? null : onPressed;
    final Widget? leading = loading
        ? SizedBox.square(
            dimension: NysanaSizes.spinner,
            child: CircularProgressIndicator(
              strokeWidth: NysanaSizes.spinnerStroke,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              semanticsLabel: NysanaUiLocalizations.of(context).loading,
            ),
          )
        : icon == null
        ? null
        : Icon(icon);
    final child = Text(label);

    final Widget button = switch (variant) {
      NysanaButtonVariant.primary =>
        leading == null
            ? FilledButton(onPressed: callback, child: child)
            : FilledButton.icon(
                onPressed: callback,
                icon: leading,
                label: child,
              ),
      NysanaButtonVariant.secondary =>
        leading == null
            ? OutlinedButton(onPressed: callback, child: child)
            : OutlinedButton.icon(
                onPressed: callback,
                icon: leading,
                label: child,
              ),
      NysanaButtonVariant.text =>
        leading == null
            ? TextButton(onPressed: callback, child: child)
            : TextButton.icon(onPressed: callback, icon: leading, label: child),
    };
    return expanded ? SizedBox(width: double.infinity, child: button) : button;
  }
}
