import 'package:flutter/material.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'mood_scale.dart';

/// What «Закончить» asks: every field can be skipped.
final class FinishInput {
  const FinishInput({
    this.moodAfter,
    this.note,
    this.beforeCompetition = false,
    this.competitionLabel,
  });

  /// 1–5; `null` — not answered.
  final int? moodAfter;
  final String? note;
  final bool beforeCompetition;
  final String? competitionLabel;
}

/// The end-of-training sheet: mood 1–5, a note, «перед стартом».
/// Starts from [session] (a finished training is edited the same way).
Future<FinishInput?> showFinishSheet(
  BuildContext context, {
  required TrainingSessionInfo session,
}) => showModalBottomSheet<FinishInput>(
  context: context,
  // Over the whole shell, glass bottom bar included: the page under
  // it scrolls beneath the bar, a sheet must not.
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => FinishSheet(session: session),
);

class FinishSheet extends StatefulWidget {
  const FinishSheet({super.key, required this.session});

  final TrainingSessionInfo session;

  @override
  State<FinishSheet> createState() => _FinishSheetState();
}

class _FinishSheetState extends State<FinishSheet> {
  late int? _mood = widget.session.moodAfter;
  late bool _before = widget.session.beforeCompetition;
  late final _note = TextEditingController(text: widget.session.note ?? '');
  late final _label = TextEditingController(
    text: widget.session.competitionLabel ?? '',
  );

  @override
  void dispose() {
    _note.dispose();
    _label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final active = widget.session.active;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.trainingFinishTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: NysanaSpacing.lg),
            Text(
              l10n.trainingMoodAfterQuestion,
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            MoodScale(
              value: _mood,
              onChanged: (v) => setState(() => _mood = v),
            ),
            const SizedBox(height: NysanaSpacing.lg),
            TextField(
              key: const ValueKey('training-note'),
              controller: _note,
              maxLength: maxNoteLength,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: l10n.trainingNote,
                counterText: '',
              ),
            ),
            SwitchListTile(
              key: const ValueKey('training-before-competition'),
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.trainingBeforeCompetition),
              subtitle: Text(l10n.trainingBeforeCompetitionHint),
              value: _before,
              onChanged: (v) => setState(() => _before = v),
            ),
            if (_before)
              TextField(
                key: const ValueKey('training-competition'),
                controller: _label,
                maxLength: maxCompetitionLabelLength,
                decoration: InputDecoration(
                  labelText: l10n.trainingCompetitionLabel,
                  counterText: '',
                ),
              ),
            const SizedBox(height: NysanaSpacing.xl),
            NysanaButton(
              label: active ? l10n.trainingFinish : l10n.trainingSave,
              onPressed: () => Navigator.of(context).pop(
                FinishInput(
                  moodAfter: _mood,
                  note: _note.text,
                  beforeCompetition: _before,
                  competitionLabel: _label.text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
