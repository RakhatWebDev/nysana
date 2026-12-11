import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_types.dart';
import '../../l10n/generated/admin_localizations.dart';

/// Confirms hiding [person]'s name and asks who asked and how. Resolves to
/// the note ('' for none), or null when cancelled.
Future<String?> showHideNameDialog(BuildContext context, PersonBrief person) =>
    showDialog<String>(
      context: context,
      builder: (_) => _HideNameDialog(person: person),
    );

class _HideNameDialog extends StatefulWidget {
  const _HideNameDialog({required this.person});

  final PersonBrief person;

  @override
  State<_HideNameDialog> createState() => _HideNameDialogState();
}

class _HideNameDialogState extends State<_HideNameDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final p = widget.person;
    return AlertDialog(
      title: Text(l10n.hideNameTitle('${p.nysanaNo} ${p.displayName}')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.hideNameMessage),
          const SizedBox(height: NysanaSpacing.md),
          NysanaTextField(
            label: l10n.hideNameNoteLabel,
            controller: _note,
            textInputAction: TextInputAction.done,
          ),
        ],
      ),
      actions: [
        NysanaButton(
          label: l10n.cancel,
          variant: NysanaButtonVariant.text,
          onPressed: () => Navigator.of(context).pop(),
        ),
        NysanaButton(
          label: l10n.personHideName,
          onPressed: () => Navigator.of(context).pop(_note.text.trim()),
        ),
      ],
    );
  }
}
