import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/training_names.dart' show progressTitle;
import 'training_providers.dart';

// «Мой лук» (T26): bows, arrow sets, the tuning log and an honest
// comparison of gear (spec 2026-12-17, part A).

/// Bows, archived ones too (screens filter).
final trainingBowsProvider = FutureProvider<List<BowInfo>>((ref) async {
  ref.watch(trainingSessionsProvider);
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary == null ? const [] : diary.bows(archived: true);
}, name: 'trainingBowsProvider');

/// Arrow sets, archived ones too.
final trainingArrowSetsProvider = FutureProvider<List<ArrowSetInfo>>((
  ref,
) async {
  ref.watch(trainingSessionsProvider);
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary == null ? const [] : diary.arrowSets(archived: true);
}, name: 'trainingArrowSetsProvider');

/// The tuning log of one bow, newest first.
final trainingBowChangesProvider =
    FutureProvider.family<List<BowChangeInfo>, String>((ref, bowId) async {
      ref.watch(trainingBowsProvider);
      final diary = await ref.watch(trainingDiaryProvider.future);
      return diary == null ? const [] : diary.bowChanges(bowId);
    }, name: 'trainingBowChangesProvider');

Future<void> _gearWrite(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function(TrainingDiary d) action,
) async {
  final diary = ref.read(trainingDiaryProvider).value;
  if (diary == null) return;
  try {
    await action(diary);
    ref.invalidate(trainingBowsProvider);
    ref.invalidate(trainingArrowSetsProvider);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(NysanaAppLocalizations.of(context).trainingSaveError),
        ),
      );
    }
  }
}

String bowTypeName(NysanaAppLocalizations l10n, BowType t) => switch (t) {
  BowType.kazakh => l10n.gearBowKazakh,
  BowType.turkish => l10n.gearBowTurkish,
  BowType.korean => l10n.gearBowKorean,
  BowType.mongolian => l10n.gearBowMongolian,
  BowType.other => l10n.gearOther,
};

String materialName(NysanaAppLocalizations l10n, ArrowMaterial m) =>
    switch (m) {
      ArrowMaterial.bamboo => l10n.gearBamboo,
      ArrowMaterial.wood => l10n.gearWood,
      ArrowMaterial.carbon => l10n.gearCarbon,
      ArrowMaterial.aluminium => l10n.gearAluminium,
      ArrowMaterial.other => l10n.gearOther,
    };

String bowParamName(NysanaAppLocalizations l10n, BowParam p) => switch (p) {
  BowParam.braceHeight => l10n.gearParamBraceHeight,
  BowParam.nockPoint => l10n.gearParamNockPoint,
  BowParam.string => l10n.gearParamString,
  BowParam.drawWeight => l10n.gearParamDrawWeight,
  BowParam.tiller => l10n.gearParamTiller,
  BowParam.other => l10n.gearOther,
};

String _num(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

String bowSubtitle(NysanaAppLocalizations l10n, BowInfo b) => [
  if (b.type case final t?) bowTypeName(l10n, t),
  if (b.drawLbs case final lbs?)
    b.drawLengthIn == null
        ? l10n.gearLbs(_num(lbs))
        : l10n.gearLbsAt(_num(lbs), _num(b.drawLengthIn!)),
].join(' · ');

String setSubtitle(NysanaAppLocalizations l10n, ArrowSetInfo s) => [
  l10n.gearArrowsInSet(s.arrowCount),
  if (s.material case final m?) materialName(l10n, m),
  if (s.spine case final sp?) l10n.gearSpineShort(sp),
].join(' · ');

String _percent(double? p) => p == null ? '—' : '${p.round()} %';

/// The verdict line under a comparison (spec: honest, 300 arrows).
String verdictText(
  NysanaAppLocalizations l10n,
  GearCompareLine line,
  String a,
  String b,
) => switch (line.verdict) {
  GearVerdict.tooFew => l10n.gearVerdictTooFew(gearMinArrows),
  GearVerdict.same => l10n.gearVerdictSame,
  GearVerdict.aBetter => l10n.gearVerdictBetter(
    a,
    line.diffPoints.abs().round(),
  ),
  GearVerdict.bBetter => l10n.gearVerdictBetter(
    b,
    line.diffPoints.abs().round(),
  ),
};

// ---------------------------------------------------------------- screens

/// «Моё снаряжение» (`/training/gear`).
class GearScreen extends ConsumerStatefulWidget {
  const GearScreen({super.key});

  @override
  ConsumerState<GearScreen> createState() => _GearScreenState();
}

class _GearScreenState extends ConsumerState<GearScreen> {
  bool _archived = false;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final bows = ref.watch(trainingBowsProvider).value;
    final sets = ref.watch(trainingArrowSetsProvider).value;
    if (bows == null || sets == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.gearTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final shownBows = [
      for (final b in bows)
        if (_archived || !b.archived) b,
    ];
    final shownSets = [
      for (final s in sets)
        if (_archived || !s.archived) s,
    ];
    final anyArchived =
        bows.any((b) => b.archived) || sets.any((s) => s.archived);
    final canCompare =
        bows.where((b) => !b.archived).length >= 2 ||
        sets.where((s) => !s.archived).length >= 2;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.gearTitle)),
      body: ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          Text(l10n.gearHint, style: theme.textTheme.bodyMedium),
          const SizedBox(height: NysanaSpacing.lg),
          Text(l10n.gearBows, style: theme.textTheme.titleMedium),
          const SizedBox(height: NysanaSpacing.sm),
          for (final b in shownBows) ...[
            NysanaCard(
              key: ValueKey('gear-bow-${b.id}'),
              onTap: () => context.go('/training/gear/bow/${b.id}'),
              child: _GearRow(
                icon: Icons.architecture,
                title: b.name,
                subtitle: bowSubtitle(l10n, b),
                archived: b.archived,
              ),
            ),
            const SizedBox(height: NysanaSpacing.sm),
          ],
          NysanaButton(
            key: const ValueKey('gear-add-bow'),
            label: l10n.gearAddBow,
            icon: Icons.add,
            variant: NysanaButtonVariant.secondary,
            onPressed: () => showBowSheet(context),
          ),
          const SizedBox(height: NysanaSpacing.xl),
          Text(l10n.gearArrowSets, style: theme.textTheme.titleMedium),
          const SizedBox(height: NysanaSpacing.sm),
          for (final s in shownSets) ...[
            NysanaCard(
              key: ValueKey('gear-set-${s.id}'),
              onTap: () => context.go('/training/gear/set/${s.id}'),
              child: _GearRow(
                icon: Icons.straighten,
                title: s.name,
                subtitle: setSubtitle(l10n, s),
                archived: s.archived,
              ),
            ),
            const SizedBox(height: NysanaSpacing.sm),
          ],
          NysanaButton(
            key: const ValueKey('gear-add-set'),
            label: l10n.gearAddSet,
            icon: Icons.add,
            variant: NysanaButtonVariant.secondary,
            onPressed: () => showArrowSetSheet(context),
          ),
          const SizedBox(height: NysanaSpacing.xl),
          NysanaButton(
            key: const ValueKey('gear-compare'),
            label: l10n.gearCompare,
            icon: Icons.compare_arrows,
            expanded: true,
            onPressed: canCompare
                ? () => context.go('/training/gear/compare')
                : null,
          ),
          if (!canCompare) ...[
            const SizedBox(height: NysanaSpacing.xs),
            Text(l10n.gearCompareNeedTwo, style: theme.textTheme.bodySmall),
          ],
          if (anyArchived)
            SwitchListTile(
              key: const ValueKey('gear-show-archived'),
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.gearShowArchived),
              value: _archived,
              onChanged: (v) => setState(() => _archived = v),
            ),
        ],
      ),
    );
  }
}

class _GearRow extends StatelessWidget {
  const _GearRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.archived = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool archived;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    return Row(
      children: [
        NysanaIconTile(icon),
        const SizedBox(width: NysanaSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              if (subtitle.isNotEmpty || archived)
                Text(
                  [
                    if (archived) l10n.gearArchived,
                    subtitle,
                  ].where((s) => s.isNotEmpty).join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
        ),
        const Icon(Icons.chevron_right),
      ],
    );
  }
}

/// Totals of a bow or a set by target and distance.
class _Totals extends ConsumerWidget {
  const _Totals({required this.side});

  final GearSide side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final sessions = ref.watch(trainingSessionsProvider).value ?? const [];
    final rows = gearTotals([for (final s in sessions) s.view], side);
    if (rows.isEmpty) {
      return Text(l10n.gearNoArrowsYet, style: theme.textTheme.bodyMedium);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (k, t) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: NysanaSpacing.xs),
            child: Row(
              children: [
                Expanded(child: Text(progressTitle(l10n, k))),
                Text(
                  '${l10n.trainingArrows(t.arrows)} · ${_percent(t.percent)}',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One bow (`/training/gear/bow/:id`): totals and the tuning log.
class BowScreen extends ConsumerWidget {
  const BowScreen({super.key, required this.bowId});

  final String bowId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final bows = ref.watch(trainingBowsProvider).value;
    final bow = bows?.where((b) => b.id == bowId).firstOrNull;
    if (bow == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.gearTitle)),
        body: bows == null
            ? const Center(child: CircularProgressIndicator())
            : Center(child: Text(l10n.gearNotFound)),
      );
    }
    final changes =
        ref.watch(trainingBowChangesProvider(bowId)).value ?? const [];
    final sessions = ref.watch(trainingSessionsProvider).value ?? const [];
    final views = [for (final s in sessions) s.view];
    return Scaffold(
      appBar: AppBar(
        title: Text(bow.name),
        actions: [
          IconButton(
            key: const ValueKey('gear-edit'),
            tooltip: l10n.gearEdit,
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showBowSheet(context, bow: bow),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          if (bowSubtitle(l10n, bow) case final s when s.isNotEmpty)
            Text(s, style: theme.textTheme.bodyMedium),
          if (bow.note case final n?) ...[
            const SizedBox(height: NysanaSpacing.xs),
            Text(n, style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: NysanaSpacing.lg),
          Text(l10n.gearTotals, style: theme.textTheme.titleMedium),
          const SizedBox(height: NysanaSpacing.sm),
          _Totals(side: bowSide(bow.id)),
          const SizedBox(height: NysanaSpacing.xl),
          Text(l10n.gearTuning, style: theme.textTheme.titleMedium),
          const SizedBox(height: NysanaSpacing.xs),
          Text(l10n.gearTuningHint, style: theme.textTheme.bodySmall),
          const SizedBox(height: NysanaSpacing.sm),
          for (final c in changes) ...[
            NysanaCard(
              key: ValueKey('gear-change-${c.id}'),
              child: _ChangeCard(change: c, lines: tuningBeforeAfter(views, c)),
            ),
            const SizedBox(height: NysanaSpacing.sm),
          ],
          NysanaButton(
            key: const ValueKey('gear-add-change'),
            label: l10n.gearAddChange,
            icon: Icons.add,
            variant: NysanaButtonVariant.secondary,
            onPressed: () => showBowChangeSheet(context, bowId: bow.id),
          ),
        ],
      ),
    );
  }
}

class _ChangeCard extends ConsumerWidget {
  const _ChangeCard({required this.change, required this.lines});

  final BowChangeInfo change;
  final List<GearCompareLine> lines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final loc = Localizations.localeOf(context).toLanguageTag();
    final day = MaterialLocalizations.of(
      context,
    ).formatMediumDate(change.changedOn);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                [bowParamName(l10n, change.param), ?change.value].join(': '),
                style: theme.textTheme.titleSmall,
              ),
            ),
            Text(day, style: theme.textTheme.bodySmall, key: ValueKey(loc)),
            IconButton(
              tooltip: l10n.gearDelete,
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _gearWrite(
                context,
                ref,
                (d) => d.deleteBowChange(change.id),
              ).then((_) => ref.invalidate(trainingBowChangesProvider)),
            ),
          ],
        ),
        if (change.note case final n?)
          Text(n, style: theme.textTheme.bodySmall),
        const SizedBox(height: NysanaSpacing.xs),
        if (lines.isEmpty)
          Text(l10n.gearTuningNoData, style: theme.textTheme.bodySmall)
        else
          for (final line in lines) ...[
            Text(
              progressTitle(l10n, line.key),
              style: theme.textTheme.labelLarge,
            ),
            Text(
              l10n.gearBeforeAfter(
                _percent(line.b.percent),
                line.b.arrows,
                _percent(line.a.percent),
                line.a.arrows,
              ),
            ),
            Text(
              verdictText(l10n, line, l10n.gearAfter, l10n.gearBefore),
              style: theme.textTheme.bodySmall,
            ),
          ],
      ],
    );
  }
}

/// One arrow set (`/training/gear/set/:id`): totals.
class ArrowSetScreen extends ConsumerWidget {
  const ArrowSetScreen({super.key, required this.setId});

  final String setId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final sets = ref.watch(trainingArrowSetsProvider).value;
    final set = sets?.where((s) => s.id == setId).firstOrNull;
    if (set == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.gearTitle)),
        body: sets == null
            ? const Center(child: CircularProgressIndicator())
            : Center(child: Text(l10n.gearNotFound)),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(set.name),
        actions: [
          IconButton(
            key: const ValueKey('gear-edit'),
            tooltip: l10n.gearEdit,
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showArrowSetSheet(context, set: set),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          Text(setSubtitle(l10n, set), style: theme.textTheme.bodyMedium),
          if (set.lengthIn != null || set.pointGrains != null)
            Text(
              [
                if (set.lengthIn case final l?) l10n.gearLengthValue(_num(l)),
                if (set.pointGrains case final g?) l10n.gearPointValue(g),
              ].join(' · '),
              style: theme.textTheme.bodySmall,
            ),
          if (set.note case final n?) ...[
            const SizedBox(height: NysanaSpacing.xs),
            Text(n, style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: NysanaSpacing.lg),
          Text(l10n.gearTotals, style: theme.textTheme.titleMedium),
          const SizedBox(height: NysanaSpacing.sm),
          _Totals(side: arrowSetSide(set.id)),
        ],
      ),
    );
  }
}

/// «Сравнить» (`/training/gear/compare`): two sets or two bows side by side.
class GearCompareScreen extends ConsumerStatefulWidget {
  const GearCompareScreen({super.key});

  @override
  ConsumerState<GearCompareScreen> createState() => _GearCompareScreenState();
}

class _GearCompareScreenState extends ConsumerState<GearCompareScreen> {
  bool _bows = false;
  String? _a;
  String? _b;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final bows = [
      for (final b
          in ref.watch(trainingBowsProvider).value ?? const <BowInfo>[])
        if (!b.archived) (b.id, b.name),
    ];
    final sets = [
      for (final s
          in ref.watch(trainingArrowSetsProvider).value ??
              const <ArrowSetInfo>[])
        if (!s.archived) (s.id, s.name),
    ];
    // Sets by default, bows when there are not two sets.
    final bowsMode = _bows || sets.length < 2;
    final items = bowsMode ? bows : sets;
    final ids = {for (final i in items) i.$1};
    final a = ids.contains(_a) ? _a : (items.isNotEmpty ? items[0].$1 : null);
    final b = ids.contains(_b) && _b != a
        ? _b
        : items.where((i) => i.$1 != a).firstOrNull?.$1;
    final nameOf = {for (final i in items) i.$1: i.$2};
    final sessions = ref.watch(trainingSessionsProvider).value ?? const [];
    final lines = a == null || b == null
        ? const <GearCompareLine>[]
        : compareGear(
            [for (final s in sessions) s.view],
            bowsMode ? bowSide(a) : arrowSetSide(a),
            bowsMode ? bowSide(b) : arrowSetSide(b),
          );
    Widget picker(String key, String? value, ValueChanged<String?> on) =>
        DropdownButtonFormField<String>(
          key: ValueKey(key),
          initialValue: value,
          decoration: InputDecoration(
            labelText: key == 'gear-compare-a' ? 'A' : 'B',
          ),
          isExpanded: true,
          items: [
            for (final i in items)
              DropdownMenuItem(
                value: i.$1,
                child: Text(i.$2, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: on,
        );
    return Scaffold(
      appBar: AppBar(title: Text(l10n.gearCompare)),
      body: ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          if (bows.length >= 2 && sets.length >= 2) ...[
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text(l10n.gearArrowSets)),
                ButtonSegment(value: true, label: Text(l10n.gearBows)),
              ],
              selected: {bowsMode},
              onSelectionChanged: (v) => setState(() {
                _bows = v.single;
                _a = null;
                _b = null;
              }),
            ),
            const SizedBox(height: NysanaSpacing.md),
          ],
          if (items.length < 2)
            Text(l10n.gearCompareNeedTwo)
          else ...[
            NysanaAdaptivePair(
              first: picker(
                'gear-compare-a',
                a,
                (v) => setState(() => _a = v),
              ),
              second: picker(
                'gear-compare-b',
                b,
                (v) => setState(() => _b = v),
              ),
            ),
            const SizedBox(height: NysanaSpacing.lg),
            if (lines.isEmpty)
              Text(l10n.gearCompareNoCommon, style: theme.textTheme.bodyMedium)
            else
              for (final line in lines) ...[
                NysanaCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        progressTitle(l10n, line.key),
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: NysanaSpacing.xs),
                      for (final (name, t) in [
                        (nameOf[a]!, line.a),
                        (nameOf[b]!, line.b),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(top: NysanaSpacing.sm),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                spacing: NysanaSpacing.sm,
                                runSpacing: NysanaSpacing.xs,
                                children: [
                                  Text(name, style: theme.textTheme.titleSmall),
                                  Text(
                                    '${l10n.trainingArrows(t.arrows)} · '
                                    '${_percent(t.percent)}',
                                  ),
                                ],
                              ),
                              if (t.percent case final rate?) ...[
                                const SizedBox(height: NysanaSpacing.xs),
                                NysanaMeter(
                                  value: rate / 100,
                                  semanticsLabel: name,
                                ),
                              ],
                            ],
                          ),
                        ),
                      const SizedBox(height: NysanaSpacing.xs),
                      Text(
                        verdictText(l10n, line, nameOf[a]!, nameOf[b]!),
                        key: const ValueKey('gear-verdict'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: NysanaSpacing.sm),
              ],
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- sheets

double? _parseNum(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

final _decimal = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];

/// New bow or edit [bow].
Future<void> showBowSheet(BuildContext context, {BowInfo? bow}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _BowSheet(bow: bow),
    );

class _BowSheet extends ConsumerStatefulWidget {
  const _BowSheet({this.bow});

  final BowInfo? bow;

  @override
  ConsumerState<_BowSheet> createState() => _BowSheetState();
}

class _BowSheetState extends ConsumerState<_BowSheet> {
  late final _name = TextEditingController(text: widget.bow?.name);
  late final _lbs = TextEditingController(
    text: widget.bow?.drawLbs == null ? '' : _num(widget.bow!.drawLbs!),
  );
  late final _len = TextEditingController(
    text: widget.bow?.drawLengthIn == null
        ? ''
        : _num(widget.bow!.drawLengthIn!),
  );
  late final _note = TextEditingController(text: widget.bow?.note);
  late BowType? _type = widget.bow?.type;
  late bool _archived = widget.bow?.archived ?? false;

  @override
  void dispose() {
    for (final c in [_name, _lbs, _len, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  String? get _error {
    final lbs = _lbs.text.trim().isEmpty ? null : _parseNum(_lbs.text);
    final len = _len.text.trim().isEmpty ? null : _parseNum(_len.text);
    if (_name.text.trim().isEmpty) return 'name';
    if (_lbs.text.trim().isNotEmpty && (lbs == null || lbs < 5 || lbs > 200)) {
      return 'lbs';
    }
    if (_len.text.trim().isNotEmpty && (len == null || len < 15 || len > 40)) {
      return 'len';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final err = _error;
    return _SheetFrame(
      title: widget.bow == null ? l10n.gearNewBow : l10n.gearEdit,
      fields: [
        TextField(
          key: const ValueKey('gear-bow-name'),
          controller: _name,
          maxLength: maxGearNameLength,
          decoration: InputDecoration(labelText: l10n.gearName),
          onChanged: (_) => setState(() {}),
        ),
        Wrap(
          spacing: NysanaSpacing.xs,
          children: [
            for (final t in BowType.values)
              ChoiceChip(
                key: ValueKey('gear-bow-type-${t.name}'),
                label: Text(bowTypeName(l10n, t)),
                selected: _type == t,
                onSelected: (v) => setState(() => _type = v ? t : null),
              ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('gear-bow-lbs'),
                controller: _lbs,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: _decimal,
                decoration: InputDecoration(
                  labelText: l10n.gearDrawWeight,
                  errorText: err == 'lbs' ? '5–200' : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: NysanaSpacing.md),
            Expanded(
              child: TextField(
                key: const ValueKey('gear-bow-len'),
                controller: _len,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: _decimal,
                decoration: InputDecoration(
                  labelText: l10n.gearDrawLength,
                  errorText: err == 'len' ? '15–40' : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        TextField(
          controller: _note,
          maxLength: maxGearNoteLength,
          maxLines: 3,
          minLines: 1,
          decoration: InputDecoration(labelText: l10n.gearNote),
        ),
        if (widget.bow != null)
          SwitchListTile(
            key: const ValueKey('gear-archive'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.gearArchive),
            subtitle: Text(l10n.gearArchiveHint),
            value: _archived,
            onChanged: (v) => setState(() => _archived = v),
          ),
      ],
      onSave: err != null
          ? null
          : () => _gearWrite(
              context,
              ref,
              (d) => d.saveBow(
                id: widget.bow?.id,
                name: _name.text,
                type: _type,
                drawLbs: _parseNum(_lbs.text),
                drawLengthIn: _parseNum(_len.text),
                note: _note.text,
                archived: _archived,
              ),
            ),
    );
  }
}

/// New arrow set or edit [set].
Future<void> showArrowSetSheet(BuildContext context, {ArrowSetInfo? set}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ArrowSetSheet(set: set),
    );

class _ArrowSetSheet extends ConsumerStatefulWidget {
  const _ArrowSetSheet({this.set});

  final ArrowSetInfo? set;

  @override
  ConsumerState<_ArrowSetSheet> createState() => _ArrowSetSheetState();
}

class _ArrowSetSheetState extends ConsumerState<_ArrowSetSheet> {
  late final _name = TextEditingController(text: widget.set?.name);
  late final _count = TextEditingController(
    text: '${widget.set?.arrowCount ?? 12}',
  );
  late final _len = TextEditingController(
    text: widget.set?.lengthIn == null ? '' : _num(widget.set!.lengthIn!),
  );
  late final _spine = TextEditingController(text: widget.set?.spine);
  late final _grains = TextEditingController(
    text: widget.set?.pointGrains?.toString() ?? '',
  );
  late final _note = TextEditingController(text: widget.set?.note);
  late ArrowMaterial? _material = widget.set?.material;
  late bool _archived = widget.set?.archived ?? false;

  @override
  void dispose() {
    for (final c in [_name, _count, _len, _spine, _grains, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  String? get _error {
    if (_name.text.trim().isEmpty) return 'name';
    final n = int.tryParse(_count.text.trim());
    if (n == null || n < 1 || n > maxArrowsInSet) return 'count';
    final len = _parseNum(_len.text);
    if (_len.text.trim().isNotEmpty && (len == null || len < 15 || len > 40)) {
      return 'len';
    }
    final g = int.tryParse(_grains.text.trim());
    if (_grains.text.trim().isNotEmpty && (g == null || g < 0 || g > 1000)) {
      return 'grains';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final err = _error;
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return _SheetFrame(
      title: widget.set == null ? l10n.gearNewSet : l10n.gearEdit,
      fields: [
        TextField(
          key: const ValueKey('gear-set-name'),
          controller: _name,
          maxLength: maxGearNameLength,
          decoration: InputDecoration(labelText: l10n.gearName),
          onChanged: (_) => setState(() {}),
        ),
        TextField(
          key: const ValueKey('gear-set-count'),
          controller: _count,
          keyboardType: TextInputType.number,
          inputFormatters: digits,
          decoration: InputDecoration(
            labelText: l10n.gearArrowCount,
            errorText: err == 'count' ? '1–$maxArrowsInSet' : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: NysanaSpacing.sm),
        Wrap(
          spacing: NysanaSpacing.xs,
          children: [
            for (final m in ArrowMaterial.values)
              ChoiceChip(
                key: ValueKey('gear-set-material-${m.name}'),
                label: Text(materialName(l10n, m)),
                selected: _material == m,
                onSelected: (v) => setState(() => _material = v ? m : null),
              ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _len,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: _decimal,
                decoration: InputDecoration(
                  labelText: l10n.gearLength,
                  errorText: err == 'len' ? '15–40' : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: NysanaSpacing.md),
            Expanded(
              child: TextField(
                controller: _spine,
                maxLength: maxSpineLength,
                decoration: InputDecoration(labelText: l10n.gearSpine),
              ),
            ),
            const SizedBox(width: NysanaSpacing.md),
            Expanded(
              child: TextField(
                controller: _grains,
                keyboardType: TextInputType.number,
                inputFormatters: digits,
                decoration: InputDecoration(
                  labelText: l10n.gearPoint,
                  errorText: err == 'grains' ? '0–1000' : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        TextField(
          controller: _note,
          maxLength: maxGearNoteLength,
          maxLines: 3,
          minLines: 1,
          decoration: InputDecoration(labelText: l10n.gearNote),
        ),
        if (widget.set != null)
          SwitchListTile(
            key: const ValueKey('gear-archive'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.gearArchive),
            subtitle: Text(l10n.gearArchiveHint),
            value: _archived,
            onChanged: (v) => setState(() => _archived = v),
          ),
      ],
      onSave: err != null
          ? null
          : () => _gearWrite(
              context,
              ref,
              (d) => d.saveArrowSet(
                id: widget.set?.id,
                name: _name.text,
                arrowCount: int.parse(_count.text.trim()),
                material: _material,
                lengthIn: _parseNum(_len.text),
                spine: _spine.text,
                pointGrains: int.tryParse(_grains.text.trim()),
                note: _note.text,
                archived: _archived,
              ),
            ),
    );
  }
}

/// A new entry in the tuning log of [bowId].
Future<void> showBowChangeSheet(
  BuildContext context, {
  required String bowId,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _BowChangeSheet(bowId: bowId),
);

class _BowChangeSheet extends ConsumerStatefulWidget {
  const _BowChangeSheet({required this.bowId});

  final String bowId;

  @override
  ConsumerState<_BowChangeSheet> createState() => _BowChangeSheetState();
}

class _BowChangeSheetState extends ConsumerState<_BowChangeSheet> {
  final _value = TextEditingController();
  final _note = TextEditingController();
  BowParam _param = BowParam.braceHeight;
  DateTime _day = DateUtils.dateOnly(DateTime.now());

  @override
  void dispose() {
    _value.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return _SheetFrame(
      title: l10n.gearAddChange,
      fields: [
        Wrap(
          spacing: NysanaSpacing.xs,
          children: [
            for (final p in BowParam.values)
              ChoiceChip(
                key: ValueKey('gear-param-${p.wire}'),
                label: Text(bowParamName(l10n, p)),
                selected: _param == p,
                onSelected: (_) => setState(() => _param = p),
              ),
          ],
        ),
        TextField(
          key: const ValueKey('gear-change-value'),
          controller: _value,
          maxLength: maxBowChangeValueLength,
          decoration: InputDecoration(labelText: l10n.gearChangeValue),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event),
          title: Text(MaterialLocalizations.of(context).formatMediumDate(_day)),
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: _day,
              firstDate: DateTime(2020),
              lastDate: DateUtils.dateOnly(DateTime.now()),
            );
            if (d != null) setState(() => _day = d);
          },
        ),
        TextField(
          controller: _note,
          maxLength: maxGearNoteLength,
          maxLines: 3,
          minLines: 1,
          decoration: InputDecoration(labelText: l10n.gearNote),
        ),
      ],
      onSave: () => _gearWrite(
        context,
        ref,
        (d) => d.saveBowChange(
          bowId: widget.bowId,
          changedOn: _day,
          param: _param,
          value: _value.text,
          note: _note.text,
        ),
      ).then((_) => ref.invalidate(trainingBowChangesProvider(widget.bowId))),
    );
  }
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.title,
    required this.fields,
    required this.onSave,
  });

  final String title;
  final List<Widget> fields;
  final Future<void> Function()? onSave;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: NysanaSpacing.lg,
        right: NysanaSpacing.lg,
        top: NysanaSpacing.lg,
        bottom: MediaQuery.viewInsetsOf(context).bottom + NysanaSpacing.lg,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: NysanaSpacing.md),
            ...fields,
            const SizedBox(height: NysanaSpacing.md),
            NysanaButton(
              key: const ValueKey('gear-save'),
              label: l10n.gearSave,
              expanded: true,
              onPressed: onSave == null
                  ? null
                  : () async {
                      final nav = Navigator.of(context);
                      await onSave!();
                      nav.pop();
                    },
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------- in a training

/// «Лук · Набор» under a block: shown once the archer has any gear; a tap
/// picks the bow and set of this block (a club copy too).
class BlockGearLine extends ConsumerWidget {
  const BlockGearLine({super.key, required this.block});

  final TrainingBlockInfo block;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final bows = ref.watch(trainingBowsProvider).value ?? const [];
    final sets = ref.watch(trainingArrowSetsProvider).value ?? const [];
    if (bows.isEmpty && sets.isEmpty) return const SizedBox.shrink();
    final bow = bows.where((b) => b.id == block.bowId).firstOrNull;
    final set = sets.where((s) => s.id == block.arrowSetId).firstOrNull;
    final text = [?bow?.name, ?set?.name].join(' · ');
    return InkWell(
      key: ValueKey('gear-line-${block.id}'),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        builder: (_) => _BlockGearSheet(block: block),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.xs),
        child: Row(
          children: [
            const Icon(Icons.architecture, size: 18),
            const SizedBox(width: NysanaSpacing.xs),
            Expanded(
              child: Text(
                text.isEmpty ? l10n.gearPickForBlock : text,
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BlockGearSheet extends ConsumerStatefulWidget {
  const _BlockGearSheet({required this.block});

  final TrainingBlockInfo block;

  @override
  ConsumerState<_BlockGearSheet> createState() => _BlockGearSheetState();
}

class _BlockGearSheetState extends ConsumerState<_BlockGearSheet> {
  late String? _bow = widget.block.bowId;
  late String? _set = widget.block.arrowSetId;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final bows = [
      for (final b
          in ref.watch(trainingBowsProvider).value ?? const <BowInfo>[])
        if (!b.archived || b.id == _bow) b,
    ];
    final sets = [
      for (final s
          in ref.watch(trainingArrowSetsProvider).value ??
              const <ArrowSetInfo>[])
        if (!s.archived || s.id == _set) s,
    ];
    return _SheetFrame(
      title: l10n.gearForBlock,
      fields: [
        if (bows.isNotEmpty) ...[
          Text(l10n.gearBows, style: theme.textTheme.labelLarge),
          Wrap(
            spacing: NysanaSpacing.xs,
            children: [
              ChoiceChip(
                label: Text(l10n.gearNone),
                selected: _bow == null,
                onSelected: (_) => setState(() => _bow = null),
              ),
              for (final b in bows)
                ChoiceChip(
                  key: ValueKey('gear-pick-bow-${b.id}'),
                  label: Text(b.name),
                  selected: _bow == b.id,
                  onSelected: (_) => setState(() => _bow = b.id),
                ),
            ],
          ),
          const SizedBox(height: NysanaSpacing.sm),
        ],
        if (sets.isNotEmpty) ...[
          Text(l10n.gearArrowSets, style: theme.textTheme.labelLarge),
          Wrap(
            spacing: NysanaSpacing.xs,
            children: [
              ChoiceChip(
                label: Text(l10n.gearNone),
                selected: _set == null,
                onSelected: (_) => setState(() => _set = null),
              ),
              for (final s in sets)
                ChoiceChip(
                  key: ValueKey('gear-pick-set-${s.id}'),
                  label: Text(s.name),
                  selected: _set == s.id,
                  onSelected: (_) => setState(() => _set = s.id),
                ),
            ],
          ),
        ],
      ],
      onSave: () => _gearWrite(
        context,
        ref,
        (d) => d.setBlockGear(widget.block.id, bowId: _bow, arrowSetId: _set),
      ),
    );
  }
}
