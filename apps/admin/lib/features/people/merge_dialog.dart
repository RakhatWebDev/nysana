import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_types.dart';
import '../../l10n/generated/admin_localizations.dart';
import 'people_screen.dart';

/// Picks the record that stays when [source] is merged. Merged and
/// anonymized records cannot be picked (the server refuses them too).
Future<PersonBrief?> showMergePicker(
  BuildContext context,
  PersonBrief source,
) => showDialog<PersonBrief>(
  context: context,
  builder: (_) => _MergePicker(source: source),
);

class _MergePicker extends StatefulWidget {
  const _MergePicker({required this.source});

  final PersonBrief source;

  @override
  State<_MergePicker> createState() => _MergePickerState();
}

class _MergePickerState extends State<_MergePicker> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.mergePickTitle),
      content: SizedBox(
        width: NysanaSizes.contentMaxWidth,
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(l10n.mergePickHint(widget.source.nysanaNo)),
            const SizedBox(height: NysanaSpacing.md),
            NysanaTextField(
              label: l10n.peopleSearchLabel,
              hint: l10n.peopleSearchHint,
              controller: _controller,
              focusNode: _focus,
              textInputAction: TextInputAction.search,
              onSubmitted: (v) => setState(() => _query = v.trim()),
            ),
            const SizedBox(height: NysanaSpacing.md),
            PeopleResults(
              query: _query,
              exclude: {widget.source.id},
              selectable: (p) => !p.isMerged && !p.anonymized,
              onOpen: (p) => Navigator.of(context).pop(p),
            ),
          ],
        ),
      ),
      actions: [
        NysanaButton(
          label: l10n.cancel,
          variant: NysanaButtonVariant.text,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
