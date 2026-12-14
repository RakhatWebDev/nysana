import 'package:flutter/material.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';

/// The drawing of a catalogue target; an own target gets plain rings.
TargetFaceKind faceKindOf(String? targetKey) => switch (targetKey) {
  'jamby' => TargetFaceKind.jamby,
  'qalqan' => TargetFaceKind.qalqanKazakh,
  'qalqan_tr' => TargetFaceKind.qalqanTurkish,
  'puta' => TargetFaceKind.puta,
  'orta_asia' => TargetFaceKind.ortaAsia,
  _ => TargetFaceKind.plain,
};

Offset markOffset(ArrowMark m) => Offset(m.x.toDouble(), m.y.toDouble());

/// Opens the marking screen for an end of [arrows] arrows on [targetKey].
/// Answers the marks (empty — removed), or `null` when left unchanged.
Future<List<ArrowMark?>?> showTargetMarks(
  BuildContext context, {
  required String? targetKey,
  required int arrows,
  List<ArrowMark?>? initial,
}) => Navigator.of(context).push<List<ArrowMark?>>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => TargetMarksScreen(
      targetKey: targetKey,
      arrows: arrows,
      initial: initial ?? const [],
    ),
  ),
);

/// «Где легли стрелы»: a tap per arrow, «Мимо», «Отменить», «Готово».
class TargetMarksScreen extends StatefulWidget {
  const TargetMarksScreen({
    super.key,
    required this.targetKey,
    required this.arrows,
    this.initial = const [],
  });

  final String? targetKey;
  final int arrows;
  final List<ArrowMark?> initial;

  @override
  State<TargetMarksScreen> createState() => _TargetMarksScreenState();
}

class _TargetMarksScreenState extends State<TargetMarksScreen> {
  late final List<ArrowMark?> _marks = [...widget.initial];

  bool get _full => _marks.length >= widget.arrows;

  void _add(ArrowMark? m) {
    if (_full) return;
    setState(() => _marks.add(m));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.trainingMarksTitle),
        actions: [
          if (widget.initial.isNotEmpty)
            TextButton(
              key: const ValueKey('training-marks-clear'),
              onPressed: () => Navigator.of(context).pop(<ArrowMark?>[]),
              child: Text(l10n.trainingMarksClear),
            ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.trainingMarksHelp, style: theme.textTheme.bodyMedium),
              const SizedBox(height: NysanaSpacing.md),
              Expanded(
                child: Center(
                  child: TargetFace(
                    key: const ValueKey('training-marks-face'),
                    kind: faceKindOf(widget.targetKey),
                    marks: [
                      for (final m in _marks)
                        if (m != null) markOffset(m),
                    ],
                    onTap: (p) => _add(ArrowMark.clamped(p.dx, p.dy)),
                  ),
                ),
              ),
              const SizedBox(height: NysanaSpacing.md),
              Text(
                l10n.trainingMarksCount(_marks.length, widget.arrows),
                key: const ValueKey('training-marks-count'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: NysanaSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: NysanaButton(
                      key: const ValueKey('training-marks-miss'),
                      label: l10n.trainingMarksMiss,
                      variant: NysanaButtonVariant.secondary,
                      onPressed: _full ? null : () => _add(null),
                    ),
                  ),
                  const SizedBox(width: NysanaSpacing.sm),
                  Expanded(
                    child: NysanaButton(
                      key: const ValueKey('training-marks-undo'),
                      label: l10n.trainingMarksUndo,
                      icon: Icons.undo,
                      variant: NysanaButtonVariant.secondary,
                      onPressed: _marks.isEmpty
                          ? null
                          : () => setState(_marks.removeLast),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: NysanaSpacing.sm),
              NysanaButton(
                key: const ValueKey('training-marks-done'),
                label: l10n.trainingMarksDone,
                onPressed: () => Navigator.of(context).pop([..._marks]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «Кучность» of a progress line: recent marks on the target and a phrase.
class GroupingView extends StatelessWidget {
  const GroupingView({super.key, required this.grouping, this.targetKey});

  final Grouping grouping;
  final String? targetKey;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final g = grouping;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.trainingGroupingTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: NysanaSpacing.sm),
        Text(
          groupingText(l10n, g),
          key: const ValueKey('training-grouping-text'),
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: NysanaSpacing.sm),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: TargetFace(
              kind: faceKindOf(targetKey),
              numbered: false,
              marks: [for (final p in g.points) markOffset(p)],
              centre: g.enough && g.centre != null
                  ? markOffset(g.centre!)
                  : null,
            ),
          ),
        ),
        const SizedBox(height: NysanaSpacing.xs),
        Text(
          l10n.trainingGroupingStats(g.points.length, g.misses),
          style: theme.textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

String groupingText(NysanaAppLocalizations l10n, Grouping g) =>
    switch (g.direction) {
      null => l10n.trainingGroupingFew(g.points.length, groupingMinMarks),
      GroupingDirection.centre => l10n.trainingGroupingCentre,
      final d => l10n.trainingGroupingOff(directionName(l10n, d)),
    };

String directionName(NysanaAppLocalizations l10n, GroupingDirection d) =>
    switch (d) {
      GroupingDirection.centre => l10n.trainingGroupingCentre,
      GroupingDirection.up => l10n.trainingDirUp,
      GroupingDirection.upRight => l10n.trainingDirUpRight,
      GroupingDirection.right => l10n.trainingDirRight,
      GroupingDirection.downRight => l10n.trainingDirDownRight,
      GroupingDirection.down => l10n.trainingDirDown,
      GroupingDirection.downLeft => l10n.trainingDirDownLeft,
      GroupingDirection.left => l10n.trainingDirLeft,
      GroupingDirection.upLeft => l10n.trainingDirUpLeft,
    };
