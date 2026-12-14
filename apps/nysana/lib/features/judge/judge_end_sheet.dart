import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/judge_work.dart';

/// One end as the judge entered it: a total (`end_total`) or one value per
/// arrow (`per_arrow`).
final class JudgeEndValue {
  const JudgeEndValue.total(int this.total) : arrows = null;
  const JudgeEndValue.arrows(List<int> this.arrows) : total = null;

  final int? total;
  final List<int>? arrows;
}

/// Asks for end [end] of [archer]; null when the judge closes the sheet.
Future<JudgeEndValue?> showJudgeEndSheet(
  BuildContext context, {
  required JudgeProgram program,
  required JudgeArcher archer,
  required int end,
}) => showModalBottomSheet<JudgeEndValue>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _EndSheet(program: program, archer: archer, end: end),
);

class _EndSheet extends StatefulWidget {
  const _EndSheet({
    required this.program,
    required this.archer,
    required this.end,
  });

  final JudgeProgram program;
  final JudgeArcher archer;
  final int end;

  @override
  State<_EndSheet> createState() => _EndSheetState();
}

class _EndSheetState extends State<_EndSheet> {
  int? _total;
  late final List<int?> _arrows = List.filled(
    widget.program.arrowsPerEnd,
    null,
  );

  bool get _perArrow => widget.program.input == JudgeInput.perArrow;

  bool get _complete => _perArrow ? !_arrows.contains(null) : _total != null;

  int get _sum => _arrows.fold(0, (s, a) => s + (a ?? 0));

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final p = widget.program;
    final values = p.arrowValues;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          NysanaSpacing.lg,
          0,
          NysanaSpacing.lg,
          NysanaSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.archer.position} · ${widget.archer.name}',
              style: text.titleMedium,
            ),
            Text(l10n.judgeEndOf(widget.end, p.ends), style: text.bodyMedium),
            const SizedBox(height: NysanaSpacing.md),
            if (_perArrow) ...[
              for (var i = 0; i < _arrows.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: NysanaSpacing.xs),
                  child: Row(
                    children: [
                      SizedBox(width: 72, child: Text(l10n.judgeArrow(i + 1))),
                      Expanded(
                        child: SegmentedButton<int>(
                          emptySelectionAllowed: true,
                          segments: [
                            for (final v in values)
                              ButtonSegment(
                                value: v,
                                label: Text(
                                  values.length == 2
                                      ? (v == 0
                                            ? l10n.judgeMiss
                                            : l10n.judgeHit)
                                      : '$v',
                                ),
                              ),
                          ],
                          selected: {?_arrows[i]},
                          onSelectionChanged: (s) =>
                              setState(() => _arrows[i] = s.firstOrNull),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: NysanaSpacing.sm),
              Text(l10n.judgeTotal(_sum), style: text.titleMedium),
            ] else
              Wrap(
                spacing: NysanaSpacing.sm,
                runSpacing: NysanaSpacing.sm,
                children: [
                  for (var v = 0; v <= p.maxEndTotal; v++)
                    ChoiceChip(
                      label: Text('$v'),
                      selected: _total == v,
                      onSelected: (_) => setState(() => _total = v),
                    ),
                ],
              ),
            const SizedBox(height: NysanaSpacing.lg),
            NysanaButton(
              label: l10n.judgeSaveEnd,
              icon: Icons.check,
              expanded: true,
              onPressed: _complete
                  ? () => Navigator.of(context).pop(
                      _perArrow
                          ? JudgeEndValue.arrows([for (final a in _arrows) a!])
                          : JudgeEndValue.total(_total!),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
