import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_types.dart';
import '../../l10n/generated/admin_localizations.dart';

/// The operator's answers in the anonymize dialog.
typedef AnonymizeInput = ({String reason, String confirmNo});

/// Explains what anonymizing [person] does, asks for the reason and for the
/// Nysana ID typed by hand. The button is active only when the reason is
/// given and the number matches. Resolves to the answers, or null when
/// cancelled.
Future<AnonymizeInput?> showAnonymizeDialog(
  BuildContext context,
  PersonBrief person,
) => showDialog<AnonymizeInput>(
  context: context,
  builder: (_) => _AnonymizeDialog(person: person),
);

class _AnonymizeDialog extends StatefulWidget {
  const _AnonymizeDialog({required this.person});

  final PersonBrief person;

  @override
  State<_AnonymizeDialog> createState() => _AnonymizeDialogState();
}

class _AnonymizeDialogState extends State<_AnonymizeDialog> {
  final _reason = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reason.addListener(_changed);
    _confirm.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _reason.dispose();
    _confirm.dispose();
    super.dispose();
  }

  bool get _ready {
    final reason = _reason.text.trim();
    return reason.isNotEmpty &&
        reason.length <= 200 &&
        _confirm.text.trim().toUpperCase() ==
            widget.person.nysanaNo.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final p = widget.person;
    return AlertDialog(
      title: Text(l10n.anonymizeTitle('${p.nysanaNo} ${p.displayName}')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.anonymizeMessage),
          const SizedBox(height: NysanaSpacing.md),
          NysanaTextField(
            label: l10n.anonymizeReasonLabel,
            controller: _reason,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: NysanaSpacing.md),
          NysanaTextField(
            label: l10n.anonymizeConfirmLabel(p.nysanaNo),
            controller: _confirm,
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
          label: l10n.personAnonymize,
          onPressed: _ready
              ? () => Navigator.of(context).pop((
                  reason: _reason.text.trim(),
                  confirmNo: _confirm.text.trim(),
                ))
              : null,
        ),
      ],
    );
  }
}
