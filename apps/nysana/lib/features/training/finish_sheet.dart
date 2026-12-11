import 'package:flutter/material.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'training_text.dart';

/// What «Закончить» asks: every field can be skipped.
final class FinishInput {
  const FinishInput({
    this.mood,
    this.note,
    this.beforeCompetition = false,
    this.competitionLabel,
  });

  final Mood? mood;
  final String? note;
  final bool beforeCompetition;
  final String? competitionLabel;
}

/// The end-of-training sheet: «как прошло», a note, «перед стартом».
/// Starts from [session] (a finished training is edited the same way).
Future<FinishInput?> showFinishSheet(
  BuildContext context, {
  required TrainingSessionInfo session,
}) => showModalBottomSheet<FinishInput>(
  context: context,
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
  late Mood? _mood = widget.session.mood;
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
    final colors = NysanaColors.of(context);
    final active = widget.session.active;

    NysanaSemanticColor moodColor(Mood m) => switch (m) {
      Mood.good => colors.success,
      Mood.ok => colors.warning,
      Mood.bad => colors.error,
    };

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
            Row(
              children: [
                for (final m in Mood.values) ...[
                  if (m != Mood.values.first)
                    const SizedBox(width: NysanaSpacing.sm),
                  Expanded(
                    child: ChoiceChip(
                      key: ValueKey('training-mood-${m.name}'),
                      label: SizedBox(
                        width: double.infinity,
                        child: Text(
                          moodName(l10n, m),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      showCheckmark: false,
                      selected: _mood == m,
                      selectedColor: moodColor(m).container,
                      labelStyle: _mood == m
                          ? TextStyle(color: moodColor(m).onContainer)
                          : null,
                      avatar: Icon(
                        Icons.circle,
                        size: NysanaSizes.iconSm,
                        color: moodColor(m).fill,
                      ),
                      onSelected: (on) => setState(() => _mood = on ? m : null),
                    ),
                  ),
                ],
              ],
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
                  mood: _mood,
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
