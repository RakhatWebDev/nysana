import 'package:flutter/material.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'training_text.dart';

const _distances = <double>[18, 30, 40, 50, 60, 70];
const _endChoices = [1, 3, 5];

/// The level of the archer on a target and distance (0..1), or null when
/// there is too little history ([archerLevel]).
typedef LevelOf = double? Function(String? targetKey, double? distanceM);

/// «Новый матч»: target, distance, ends (3 by default), the opponent — a
/// person by name or Nysana ID (chips of [recentOpponents]) or a virtual
/// one with a situation. Without history the virtual opponent's level is
/// asked: «Сколько из N ты обычно попадаешь?». Starts from [initial]'s
/// target and distance. Resolves to the setup, or null when dismissed.
Future<MatchSetup?> showMatchSheet(
  BuildContext context, {
  required List<String> recentOpponents,
  required LevelOf levelOf,
  BlockSetup? initial,
}) => showModalBottomSheet<MatchSetup>(
  context: context,
  // Over the whole shell, glass bottom bar included: the page under
  // it scrolls beneath the bar, a sheet must not.
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => MatchSheet(
    recentOpponents: recentOpponents,
    levelOf: levelOf,
    initial: initial,
  ),
);

/// `KZ-10001`, `kz10001` or `10001` → `KZ-10001`; anything else — null.
String? nysanaIdOf(String text) {
  final m = RegExp(
    r'^(?:kz-?)?([0-9]{4,})$',
    caseSensitive: false,
  ).firstMatch(text.trim());
  return m == null ? null : 'KZ-${m.group(1)}';
}

class MatchSheet extends StatefulWidget {
  const MatchSheet({
    super.key,
    required this.recentOpponents,
    required this.levelOf,
    this.initial,
  });

  final List<String> recentOpponents;
  final LevelOf levelOf;
  final BlockSetup? initial;

  @override
  State<MatchSheet> createState() => _MatchSheetState();
}

class _MatchSheetState extends State<MatchSheet> {
  late String _target =
      trainingDisciplines.contains(widget.initial?.disciplineKey)
      ? widget.initial!.disciplineKey!
      : 'jamby';
  late double? _distance =
      widget.initial?.disciplineKey == _target &&
          widget.initial?.distanceM != null
      ? widget.initial!.distanceM
      : targetOf(_target)!.distanceM;
  int _ends = defaultMatchEnds;
  OpponentKind _kind = OpponentKind.person;
  MatchScenario _scenario = MatchScenario.catchUp;
  int _catchUp = -3;

  /// The archer's answer to «Сколько из N ты обычно попадаешь?».
  int? _usual;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  TrainingTarget get _t => targetOf(_target)!;

  double? get _history => widget.levelOf(_target, _distance);

  int get _startDiff => switch (_scenario) {
    MatchScenario.catchUp => _catchUp,
    MatchScenario.hold => 2,
    _ => 0,
  };

  MatchSetup? get _setup {
    final block = BlockSetup.forTarget(
      _target,
    ).copyWith(distanceM: () => _distance, plannedEnds: () => _ends);
    if (_kind == OpponentKind.person) {
      final text = _name.text.trim();
      if (text.isEmpty) return null;
      final id = nysanaIdOf(text);
      return MatchSetup(
        block: block,
        opponent: OpponentKind.person,
        opponentName: id == null ? text : null,
        opponentPersonId: id,
      );
    }
    final level =
        _history ?? (_usual == null ? null : _usual! / _t.arrowsPerEnd);
    if (level == null) return null;
    return MatchSetup(
      block: block,
      opponent: OpponentKind.virtual,
      scenario: _scenario,
      level: level,
      startDiff: _startDiff,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final setup = _setup;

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
                    l10n.trainingNewMatch,
                    style: theme.textTheme.titleLarge,
                  ),
                  label(l10n.trainingDiscipline),
                  chips([
                    for (final key in trainingDisciplines)
                      ChoiceChip(
                        key: ValueKey('match-target-$key'),
                        label: Text(disciplineName(l10n, key)!),
                        selected: _target == key,
                        onSelected: (_) => setState(() {
                          _target = key;
                          _distance = targetOf(key)!.distanceM;
                          _usual = null;
                        }),
                      ),
                  ]),
                  label(l10n.trainingDistance),
                  chips([
                    for (final d in {..._distances, ?_distance})
                      ChoiceChip(
                        label: Text(distanceText(l10n, d)),
                        selected: _distance == d,
                        onSelected: (_) => setState(() {
                          _distance = d;
                          _usual = null;
                        }),
                      ),
                  ]),
                  label(l10n.trainingMatchEnds),
                  chips([
                    for (final n in _endChoices)
                      ChoiceChip(
                        key: ValueKey('match-ends-$n'),
                        label: Text('$n'),
                        selected: _ends == n,
                        onSelected: (_) => setState(() => _ends = n),
                      ),
                  ]),
                  label(l10n.trainingOpponent),
                  SegmentedButton<OpponentKind>(
                    segments: [
                      ButtonSegment(
                        value: OpponentKind.person,
                        label: Text(
                          l10n.trainingOpponentPerson,
                          key: const ValueKey('match-person'),
                        ),
                      ),
                      ButtonSegment(
                        value: OpponentKind.virtual,
                        label: Text(
                          l10n.trainingOpponentVirtual,
                          key: const ValueKey('match-virtual'),
                        ),
                      ),
                    ],
                    selected: {_kind},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) => setState(() => _kind = v.single),
                  ),
                  const SizedBox(height: NysanaSpacing.md),
                  if (_kind == OpponentKind.person) ...[
                    TextField(
                      key: const ValueKey('match-opponent-name'),
                      controller: _name,
                      maxLength: maxOpponentNameLength,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: l10n.trainingOpponentName,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    if (widget.recentOpponents.isNotEmpty)
                      chips([
                        for (final name in widget.recentOpponents)
                          ActionChip(
                            label: Text(name),
                            onPressed: () => setState(() => _name.text = name),
                          ),
                      ]),
                  ] else ...[
                    label(l10n.trainingScenario),
                    chips([
                      for (final s in MatchScenario.values)
                        ChoiceChip(
                          key: ValueKey('match-scenario-${s.wire}'),
                          label: Text(scenarioName(l10n, s)),
                          selected: _scenario == s,
                          onSelected: (_) => setState(() => _scenario = s),
                        ),
                    ]),
                    if (_scenario == MatchScenario.catchUp) ...[
                      const SizedBox(height: NysanaSpacing.sm),
                      chips([
                        for (final d in [-3, -2])
                          ChoiceChip(
                            label: Text(l10n.trainingStartDiff(signed(d))),
                            selected: _catchUp == d,
                            onSelected: (_) => setState(() => _catchUp = d),
                          ),
                      ]),
                    ],
                    if (_history == null) ...[
                      label(l10n.trainingLevelQuestion(_t.arrowsPerEnd)),
                      chips([
                        for (var n = 0; n <= _t.arrowsPerEnd; n++)
                          ChoiceChip(
                            key: ValueKey('match-usual-$n'),
                            label: Text('$n'),
                            selected: _usual == n,
                            onSelected: (_) => setState(() => _usual = n),
                          ),
                      ]),
                    ],
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(NysanaSpacing.lg),
            child: NysanaButton(
              key: const ValueKey('match-start'),
              label: l10n.trainingMatchStart,
              onPressed: setup == null
                  ? null
                  : () => Navigator.of(context).pop(setup),
            ),
          ),
        ],
      ),
    );
  }
}

/// The match sheet with the archer's recent opponents and level (for the
/// virtual opponent); `null` when it was closed.
Future<MatchSetup?> pickMatch(
  BuildContext context,
  TrainingDiary diary,
  BlockSetup initial,
) async {
  final recent = await diary.recentOpponents();
  final views = [for (final s in await diary.sessions()) s.view];
  final now = DateTime.now();
  if (!context.mounted) return null;
  return showMatchSheet(
    context,
    recentOpponents: recent,
    levelOf: (key, distance) =>
        archerLevel(views, targetKey: key, distanceM: distance, now: now),
    initial: initial,
  );
}
