import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_types.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';

/// Confirms approval. Resolves to "end the current managers' access" (true
/// by default), or null when cancelled.
Future<bool?> showApproveDialog(BuildContext context, ProfileRequest request) =>
    showDialog<bool>(
      context: context,
      builder: (_) => _ApproveDialog(request: request),
    );

class _ApproveDialog extends StatefulWidget {
  const _ApproveDialog({required this.request});

  final ProfileRequest request;

  @override
  State<_ApproveDialog> createState() => _ApproveDialogState();
}

class _ApproveDialogState extends State<_ApproveDialog> {
  bool _endManagers = true;

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final r = widget.request;
    final hasManagers = r.managers.any((m) => m.isActive);
    return AlertDialog(
      title: Text(
        l10n.approveTitle(
          r.person.displayName,
          r.person.nysanaNo,
          l10n.email(r.requesterEmail),
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.approveMessage),
          if (hasManagers)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _endManagers,
              onChanged: (v) => setState(() => _endManagers = v ?? true),
              title: Text(l10n.approveEndManagers),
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
          label: l10n.approveConfirm,
          onPressed: () => Navigator.of(context).pop(_endManagers),
        ),
      ],
    );
  }
}

/// Asks for the (optional) reason. Resolves to the reason ('' for none), or
/// null when cancelled.
Future<String?> showRejectDialog(
  BuildContext context,
  ProfileRequest request,
) => showDialog<String>(
  context: context,
  builder: (_) => _RejectDialog(request: request),
);

class _RejectDialog extends StatefulWidget {
  const _RejectDialog({required this.request});

  final ProfileRequest request;

  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.rejectTitle(l10n.email(widget.request.requesterEmail))),
      content: NysanaTextField(
        label: l10n.rejectReasonLabel,
        controller: _reason,
        textInputAction: TextInputAction.done,
      ),
      actions: [
        NysanaButton(
          label: l10n.cancel,
          variant: NysanaButtonVariant.text,
          onPressed: () => Navigator.of(context).pop(),
        ),
        NysanaButton(
          label: l10n.rejectConfirm,
          onPressed: () => Navigator.of(context).pop(_reason.text.trim()),
        ),
      ],
    );
  }
}
