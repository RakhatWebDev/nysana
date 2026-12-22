import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'training_text.dart';

/// Distances offered as chips; any other is typed in.
const _distances = <double>[18, 30, 40, 50, 60, 70];
const _arrowChoices = [3, 5, 6, 7, 9, 10];
const _planChoices = [3, 5, 6, 7, 9, 10];

/// «Новый блок»: target, distance, «Подходы» or «Только стрелы»; «Матч»
/// resolves at once to a setup of kind [BlockKind.match]. A target
/// of the catalogue fills in its distance, arrows and plan (all can be
/// changed) and decides how an end is entered; an own target has a name
/// and is hit or miss.
/// Starts from [initial] (the current or the last block). Resolves to the
/// setup, or null when dismissed.
Future<BlockSetup?> showBlockSheet(
  BuildContext context, {
  required BlockSetup initial,
}) => showModalBottomSheet<BlockSetup>(
  context: context,
  // Over the whole shell, glass bottom bar included: the page under
  // it scrolls beneath the bar, a sheet must not.
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => BlockSheet(initial: initial),
);

class BlockSheet extends StatefulWidget {
  const BlockSheet({super.key, required this.initial});

  final BlockSetup initial;

  @override
  State<BlockSheet> createState() => _BlockSheetState();
}

class _BlockSheetState extends State<BlockSheet> {
  late BlockSetup _s = widget.initial.copyWith(
    scoring: scoringFor(widget.initial.disciplineKey),
  );
  late bool _otherDistance =
      _s.distanceM != null && !_distances.contains(_s.distanceM);
  late final _distance = TextEditingController(
    text: _otherDistance ? _fmt(_s.distanceM!) : '',
  );
  late final _label = TextEditingController(text: _s.disciplineLabel ?? '');

  static String _fmt(double d) =>
      d == d.roundToDouble() ? d.toStringAsFixed(0) : d.toString();

  @override
  void dispose() {
    _distance.dispose();
    _label.dispose();
    super.dispose();
  }

  void _set(BlockSetup s) => setState(() => _s = s);

  /// Picks a target: its hints replace the distance, arrows and plan.
  void _pickTarget(String? key) {
    final t = BlockSetup.forTarget(key);
    _otherDistance = false;
    _set(
      _s.copyWith(
        disciplineKey: () => key,
        disciplineLabel: () => key == null ? _label.text : null,
        distanceM: key == null ? null : () => t.distanceM,
        scoring: t.scoring,
        arrowsPerEnd: t.arrowsPerEnd,
        plannedEnds: key == null ? null : () => t.plannedEnds,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final ends = _s.kind == BlockKind.ends;
    final error = _s.error;

    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(
        top: NysanaSpacing.lg,
        bottom: NysanaSpacing.sm,
      ),
      child: Text(text, style: theme.textTheme.titleSmall),
    );

    Widget chips(List<Widget> children) => Wrap(
      spacing: NysanaSpacing.sm,
      runSpacing: NysanaSpacing.sm,
      children: children,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                NysanaSpacing.lg,
                NysanaSpacing.lg,
                NysanaSpacing.lg,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.trainingNewBlock,
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: NysanaSpacing.md),
                  SegmentedButton<BlockKind>(
                    segments: [
                      ButtonSegment(
                        value: BlockKind.ends,
                        label: Text(l10n.trainingKindEnds),
                      ),
                      ButtonSegment(
                        value: BlockKind.count,
                        label: Text(l10n.trainingKindCount),
                      ),
                      ButtonSegment(
                        value: BlockKind.match,
                        label: Text(
                          l10n.trainingKindMatch,
                          key: const ValueKey('training-kind-match'),
                        ),
                      ),
                    ],
                    selected: {_s.kind},
                    showSelectedIcon: false,
                    // «Матч» goes on in the match sheet with this target.
                    onSelectionChanged: (v) => v.single == BlockKind.match
                        ? Navigator.of(
                            context,
                          ).pop(_s.copyWith(kind: BlockKind.match))
                        : _set(
                            _s.copyWith(
                              kind: v.single,
                              purpose: () => v.single == BlockKind.count
                                  ? BlockPurpose.warmup
                                  : BlockPurpose.work,
                            ),
                          ),
                  ),
                  label(l10n.trainingDiscipline),
                  chips([
                    for (final key in [...trainingDisciplines, null])
                      ChoiceChip(
                        key: ValueKey('training-target-${key ?? 'own'}'),
                        label: Text(
                          disciplineName(l10n, key) ??
                              l10n.trainingDisciplineNone,
                        ),
                        selected: _s.disciplineKey == key,
                        onSelected: (_) => _pickTarget(key),
                      ),
                  ]),
                  if (_s.disciplineKey == null) ...[
                    const SizedBox(height: NysanaSpacing.sm),
                    TextField(
                      key: const ValueKey('training-target-name'),
                      controller: _label,
                      maxLength: maxDisciplineLabelLength,
                      decoration: InputDecoration(
                        labelText: l10n.trainingTargetName,
                      ),
                      onChanged: (t) =>
                          _set(_s.copyWith(disciplineLabel: () => t)),
                    ),
                  ],
                  label(l10n.trainingDistance),
                  chips([
                    for (final d in _distances)
                      ChoiceChip(
                        label: Text(distanceText(l10n, d)),
                        selected: !_otherDistance && _s.distanceM == d,
                        onSelected: (_) {
                          _otherDistance = false;
                          _set(_s.copyWith(distanceM: () => d));
                        },
                      ),
                    ChoiceChip(
                      label: Text(l10n.trainingDistanceOther),
                      selected: _otherDistance,
                      onSelected: (_) {
                        _otherDistance = true;
                        _set(
                          _s.copyWith(
                            distanceM: () => double.tryParse(
                              _distance.text.replaceAll(',', '.'),
                            ),
                          ),
                        );
                      },
                    ),
                    ChoiceChip(
                      label: Text(l10n.trainingDistanceNone),
                      selected: !_otherDistance && _s.distanceM == null,
                      onSelected: (_) {
                        _otherDistance = false;
                        _set(_s.copyWith(distanceM: () => null));
                      },
                    ),
                  ]),
                  if (_otherDistance) ...[
                    const SizedBox(height: NysanaSpacing.sm),
                    TextField(
                      key: const ValueKey('training-distance-field'),
                      controller: _distance,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      decoration: InputDecoration(
                        labelText: l10n.trainingDistanceHint,
                        errorText: error == 'distance'
                            ? l10n.trainingDistanceError
                            : null,
                      ),
                      onChanged: (t) => _set(
                        _s.copyWith(
                          distanceM: () =>
                              double.tryParse(t.replaceAll(',', '.')),
                        ),
                      ),
                    ),
                  ],
                  if (ends) ...[
                    label(l10n.trainingArrowsPerEnd),
                    Row(
                      children: [
                        IconButton.outlined(
                          tooltip: l10n.trainingLess,
                          onPressed: _s.arrowsPerEnd > 1
                              ? () => _set(
                                  _s.copyWith(
                                    arrowsPerEnd: _s.arrowsPerEnd - 1,
                                  ),
                                )
                              : null,
                          icon: const Icon(Icons.remove),
                        ),
                        SizedBox(
                          width: NysanaSpacing.xxxl,
                          child: Text(
                            '${_s.arrowsPerEnd}',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        IconButton.outlined(
                          tooltip: l10n.trainingMore,
                          onPressed: _s.arrowsPerEnd < maxArrowsPerEnd
                              ? () => _set(
                                  _s.copyWith(
                                    arrowsPerEnd: _s.arrowsPerEnd + 1,
                                  ),
                                )
                              : null,
                          icon: const Icon(Icons.add),
                        ),
                        const SizedBox(width: NysanaSpacing.md),
                        Expanded(
                          child: chips([
                            for (final n in _arrowChoices)
                              ChoiceChip(
                                label: Text('$n'),
                                selected: _s.arrowsPerEnd == n,
                                onSelected: (_) =>
                                    _set(_s.copyWith(arrowsPerEnd: n)),
                              ),
                          ]),
                        ),
                      ],
                    ),
                    label(l10n.trainingPlannedEnds),
                    chips([
                      ChoiceChip(
                        label: Text(l10n.trainingPlanNone),
                        selected: _s.plannedEnds == null,
                        onSelected: (_) =>
                            _set(_s.copyWith(plannedEnds: () => null)),
                      ),
                      for (final n in _planChoices)
                        ChoiceChip(
                          label: Text('$n'),
                          selected: _s.plannedEnds == n,
                          onSelected: (_) =>
                              _set(_s.copyWith(plannedEnds: () => n)),
                        ),
                    ]),
                  ] else ...[
                    label(l10n.trainingPurpose),
                    chips([
                      for (final p in [
                        BlockPurpose.warmup,
                        BlockPurpose.sighting,
                        BlockPurpose.technique,
                      ])
                        ChoiceChip(
                          label: Text(purposeName(l10n, p)),
                          selected: _s.purpose == p,
                          onSelected: (_) =>
                              _set(_s.copyWith(purpose: () => p)),
                        ),
                    ]),
                  ],
                ],
              ),
            ),
          ),
          // Always in view: the sheet is long, the button never scrolls
          // away.
          Padding(
            padding: const EdgeInsets.all(NysanaSpacing.lg),
            child: NysanaButton(
              label: l10n.trainingBlockStart,
              onPressed:
                  error == null && !(_otherDistance && _s.distanceM == null)
                  ? () => Navigator.of(context).pop(_s)
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
