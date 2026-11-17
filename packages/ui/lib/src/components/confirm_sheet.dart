import 'package:flutter/material.dart';

import '../../l10n/generated/nysana_ui_localizations.dart';
import '../tokens.dart';
import 'nysana_button.dart';

/// Asks the user to confirm in a modal bottom sheet. Resolves to `true`
/// on confirm, `false` on cancel or when the sheet is dismissed.
///
/// [confirmLabel] and [cancelLabel] default to «Подтвердить» / «Отмена»
/// in the current language.
Future<bool> showConfirmSheet(
  BuildContext context, {
  required String title,
  String? message,
  String? confirmLabel,
  String? cancelLabel,
}) async {
  final answer = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    builder: (_) => ConfirmSheet(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
    ),
  );
  return answer ?? false;
}

/// The body of [showConfirmSheet]; pops the route with `true` or `false`.
class ConfirmSheet extends StatelessWidget {
  const ConfirmSheet({
    super.key,
    required this.title,
    this.message,
    this.confirmLabel,
    this.cancelLabel,
  });

  final String title;
  final String? message;
  final String? confirmLabel;
  final String? cancelLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = NysanaUiLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        NysanaSpacing.xl,
        0,
        NysanaSpacing.xl,
        NysanaSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.titleLarge),
          if (message != null) ...[
            const SizedBox(height: NysanaSpacing.sm),
            Text(
              message!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: NysanaSpacing.xl),
          NysanaButton(
            label: confirmLabel ?? l10n.confirm,
            onPressed: () => Navigator.of(context).pop(true),
            expanded: true,
          ),
          const SizedBox(height: NysanaSpacing.sm),
          NysanaButton(
            label: cancelLabel ?? l10n.cancel,
            onPressed: () => Navigator.of(context).pop(false),
            variant: NysanaButtonVariant.text,
            expanded: true,
          ),
        ],
      ),
    );
  }
}
