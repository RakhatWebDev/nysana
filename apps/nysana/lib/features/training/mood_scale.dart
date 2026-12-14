import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';

/// Colour of a mood answer: 1–2 hard, 3 so-so, 4–5 good.
StatusKind moodKind(int v) => v <= 2
    ? StatusKind.error
    : v == 3
    ? StatusKind.warning
    : StatusKind.success;

NysanaSemanticColor moodColor(NysanaColors colors, int v) => v <= 2
    ? colors.error
    : v == 3
    ? colors.warning
    : colors.success;

/// «Самочувствие 3 → 5»; a dash for a missing answer.
String moodBeforeAfter(NysanaAppLocalizations l10n, int? before, int? after) =>
    l10n.trainingMoodBeforeAfter('${before ?? '—'}', '${after ?? '—'}');

/// The 1–5 scale (wave 2, journal): five chips and the hint under them.
/// Tapping the chosen one again clears it. Keys `<keyPrefix>-1` … `-5`.
class MoodScale extends StatelessWidget {
  const MoodScale({
    super.key,
    required this.value,
    required this.onChanged,
    this.keyPrefix = 'training-mood',
  });

  final int? value;
  final ValueChanged<int?> onChanged;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final colors = NysanaColors.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (var v = 1; v <= 5; v++) ...[
              if (v > 1) const SizedBox(width: NysanaSpacing.xs),
              Expanded(
                child: ChoiceChip(
                  key: ValueKey('$keyPrefix-$v'),
                  label: SizedBox(
                    width: double.infinity,
                    child: Text('$v', textAlign: TextAlign.center),
                  ),
                  showCheckmark: false,
                  selected: value == v,
                  selectedColor: moodColor(colors, v).container,
                  labelStyle: value == v
                      ? TextStyle(color: moodColor(colors, v).onContainer)
                      : null,
                  onSelected: (on) => onChanged(on ? v : null),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: NysanaSpacing.xs),
        Text(l10n.trainingMoodScaleHint, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
