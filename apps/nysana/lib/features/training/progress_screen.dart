import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_competitions/nysana_competitions.dart'
    show OfficialBest, officialBestsProvider;
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/journey_entry.dart';
import 'target_marks.dart';
import 'training_providers.dart';
import 'training_text.dart';

/// «Мой прогресс» (`/training/progress`, T16): the month against its arrow
/// goal, this week, and the hit rate of each target and distance over the
/// last four weeks with the change to the four before. A line opens its
/// weeks (and, for «Орта Азия», its stances).
class TrainingProgressScreen extends ConsumerWidget {
  const TrainingProgressScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final async = ref.watch(trainingProgressProvider);
    final p = async.value;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.trainingProgress)),
      body: p != null
          ? _ProgressView(progress: p)
          : async.hasError
          ? EmptyState(
              icon: Icons.error_outline,
              title: l10n.trainingLoadError,
              actionLabel: l10n.trainingRetry,
              onAction: () => ref.invalidate(trainingProgressProvider),
            )
          : async.isLoading
          ? const Center(child: CircularProgressIndicator())
          : EmptyState(
              icon: Icons.insights_outlined,
              title: l10n.trainingGuest,
            ),
    );
  }
}

String _percent(double? p) => p == null ? '—' : '${p.round()} %';

/// «↑ 4», «↓ 2», «→», «мало данных».
String trendText(NysanaAppLocalizations l10n, ProgressLine line) {
  final d = line.delta;
  if (d == null) return l10n.trainingProgressLittleData;
  if (d > 0) return '↑ $d';
  if (d < 0) return '↓ ${-d}';
  return '→';
}

class _ProgressView extends ConsumerWidget {
  const _ProgressView({required this.progress});

  final TrainingProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final p = progress;
    final filter = ref.watch(trainingProgressFilterProvider);
    final monthName = MaterialLocalizations.of(
      context,
    ).formatMonthYear(p.month);
    return ListView(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      children: [
        Text(
          monthName,
          key: const ValueKey('training-progress-month'),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: NysanaSpacing.sm),
        _GoalCard(progress: p),
        const SizedBox(height: NysanaSpacing.md),
        Text(
          l10n.trainingProgressThisWeek(
            l10n.trainingArrows(p.weekArrows),
            l10n.trainingSessionsCount(p.weekSessions),
          ),
          key: const ValueKey('training-progress-week'),
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: NysanaSpacing.lg),
        SegmentedButton<ProgressFilter>(
          segments: [
            ButtonSegment(
              value: ProgressFilter.all,
              label: Text(l10n.trainingProgressAll),
            ),
            ButtonSegment(
              value: ProgressFilter.beforeCompetition,
              label: Text(l10n.trainingBeforeCompetition),
            ),
          ],
          selected: {filter},
          showSelectedIcon: false,
          onSelectionChanged: (v) =>
              ref.read(trainingProgressFilterProvider.notifier).set(v.single),
        ),
        const SizedBox(height: NysanaSpacing.md),
        if (p.lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.lg),
            child: Text(
              l10n.trainingProgressEmpty,
              style: theme.textTheme.bodyMedium,
            ),
          )
        else ...[
          Text(l10n.trainingProgressWindow, style: theme.textTheme.bodySmall),
          const SizedBox(height: NysanaSpacing.sm),
          for (final line in p.lines) ...[
            _LineCard(line: line),
            const SizedBox(height: NysanaSpacing.sm),
          ],
        ],
        if (p.monthWarmupArrows > 0) ...[
          const SizedBox(height: NysanaSpacing.sm),
          Text(
            l10n.trainingProgressWarmup(
              l10n.trainingArrows(p.monthWarmupArrows),
            ),
            key: const ValueKey('training-progress-warmup'),
            style: theme.textTheme.bodyMedium,
          ),
        ],
        const _RecordsCard(),
        const _MatchesCard(),
        const SizedBox(height: NysanaSpacing.md),
        const JourneyEntry(key: ValueKey('progress-journey')),
      ],
    );
  }
}

/// «Личные рекорды»: the best standard round on each target, by how it was
/// recorded (myself, in the club) and the best official qualification.
class _RecordsCard extends ConsumerWidget {
  const _RecordsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final mine = ref.watch(trainingPersonalRecordsProvider).value;
    if (mine == null) return const SizedBox.shrink();
    // Official results are extra: offline or a guest — none.
    final official = {
      for (final b
          in ref.watch(officialBestsProvider).value ?? const <OfficialBest>[])
        b.categoryKey: b,
    };
    final byKey = {for (final r in mine) r.target.key: r};
    final targets = [
      for (final t in trainingTargets)
        if (byKey.containsKey(t.key) || official.containsKey(t.key)) t,
    ];
    String line(int points, int max, String how) =>
        '${l10n.recordsOutOf(points, max)} · $how';
    return Padding(
      padding: const EdgeInsets.only(top: NysanaSpacing.lg),
      child: NysanaCard(
        key: const ValueKey('training-progress-records'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.personalRecordsTitle, style: theme.textTheme.titleMedium),
            const SizedBox(height: NysanaSpacing.xs),
            Text(
              targets.isEmpty
                  ? l10n.personalRecordsEmpty
                  : l10n.personalRecordsHint,
              style: theme.textTheme.bodySmall,
            ),
            for (final t in targets) ...[
              const SizedBox(height: NysanaSpacing.md),
              Text(
                '${disciplineName(l10n, t.key)} · '
                '${distanceText(l10n, t.distanceM)}',
                key: ValueKey('personal-record-${t.key}'),
                style: theme.textTheme.titleSmall,
              ),
              if (byKey[t.key]?.self case final b?)
                Text(line(b.points, b.max, l10n.recordTrustSelf)),
              if (byKey[t.key]?.club case final b?)
                Text(line(b.points, b.max, l10n.recordTrustClub)),
              if (official[t.key] case final b?)
                Text(line(b.total, b.max, l10n.recordTrustOfficial)),
            ],
          ],
        ),
      ),
    );
  }
}

/// «Матчи»: wins, comebacks and held leads after the first end, the most
/// frequent «Где поплыл?»; hidden until a match is finished.
class _MatchesCard extends ConsumerWidget {
  const _MatchesCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final stats = ref.watch(trainingMatchStatsProvider).value;
    if (stats == null || stats.matches == 0) return const SizedBox.shrink();

    List<String> lines(MatchCounts c) => [
      l10n.trainingMatchesRecord(c.wins, c.losses),
      if (c.trailedAfterFirst > 0)
        l10n.trainingMatchesComebacks(c.comebacks, c.trailedAfterFirst),
      if (c.ledAfterFirst > 0)
        l10n.trainingMatchesHeld(c.heldLeads, c.ledAfterFirst),
    ];

    final both = stats.live.matches > 0 && stats.virtual.matches > 0;
    return Padding(
      padding: const EdgeInsets.only(top: NysanaSpacing.lg),
      child: NysanaCard(
        key: const ValueKey('training-progress-matches'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.trainingMatches, style: theme.textTheme.titleMedium),
            const SizedBox(height: NysanaSpacing.sm),
            for (final line in lines(stats))
              Text(line, style: theme.textTheme.bodyLarge),
            if (stats.topTag case final tag?)
              Text(
                l10n.trainingMatchesTopTag(reflectionTagName(l10n, tag)),
                style: theme.textTheme.bodyMedium,
              ),
            if (both)
              for (final (title, c) in [
                (l10n.trainingMatchesLive, stats.live),
                (l10n.trainingMatchesVirtual, stats.virtual),
              ]) ...[
                const SizedBox(height: NysanaSpacing.md),
                Text(title, style: theme.textTheme.titleSmall),
                for (final line in lines(c))
                  Text(line, style: theme.textTheme.bodyMedium),
              ],
          ],
        ),
      ),
    );
  }
}

/// The month's arrows against the goal, with a bar; set or change the goal.
class _GoalCard extends ConsumerWidget {
  const _GoalCard({required this.progress});

  final TrainingProgress progress;

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final result = await showModalBottomSheet<_GoalEdit>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _GoalSheet(goal: progress.monthGoal),
    );
    if (result == null || !context.mounted) return;
    final diary = ref.read(trainingDiaryProvider).value;
    try {
      await diary?.setMonthGoal(progress.month, result.arrows);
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final p = progress;
    final goal = p.monthGoal;
    final share = p.goalShare;
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NysanaHeroCard(
            padding: const EdgeInsets.all(NysanaSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.trainingProgressMonthGoal,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: NysanaBrand.heroMuted,
                  ),
                ),
                const SizedBox(height: NysanaSpacing.xs),
                Text(
                  goal == null
                      ? l10n.trainingProgressMonthArrows(
                          l10n.trainingArrows(p.monthArrows),
                        )
                      : l10n.trainingProgressGoalOf(p.monthArrows, goal),
                  key: const ValueKey('training-progress-goal'),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: NysanaBrand.heroInk,
                  ),
                ),
                if (share != null) ...[
                  const SizedBox(height: NysanaSpacing.md),
                  NysanaMeter(
                    key: const ValueKey('training-progress-goal-bar'),
                    value: share,
                    onHero: true,
                    semanticsLabel: l10n.trainingProgressMonthGoal,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: NysanaSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: NysanaButton(
              key: const ValueKey('training-progress-goal-edit'),
              label: goal == null
                  ? l10n.trainingProgressSetGoal
                  : l10n.trainingProgressEditGoal,
              icon: Icons.flag_outlined,
              variant: NysanaButtonVariant.text,
              onPressed: () => _edit(context, ref),
            ),
          ),
        ],
      ),
    );
  }
}

final class _GoalEdit {
  const _GoalEdit(this.arrows);

  /// null — remove the goal.
  final int? arrows;
}

class _GoalSheet extends StatefulWidget {
  const _GoalSheet({required this.goal});

  final int? goal;

  @override
  State<_GoalSheet> createState() => _GoalSheetState();
}

class _GoalSheetState extends State<_GoalSheet> {
  late final _field = TextEditingController(text: widget.goal?.toString());

  int? get _value => int.tryParse(_field.text.trim());
  bool get _valid {
    final v = _value;
    return v != null && v >= 1 && v <= maxMonthGoal;
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        NysanaSpacing.lg,
        NysanaSpacing.lg,
        NysanaSpacing.lg,
        NysanaSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.trainingProgressMonthGoal,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: NysanaSpacing.md),
          TextField(
            key: const ValueKey('training-progress-goal-field'),
            controller: _field,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: l10n.trainingProgressGoalHint,
              errorText: _field.text.isNotEmpty && !_valid
                  ? l10n.trainingProgressGoalError
                  : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: NysanaSpacing.lg),
          NysanaButton(
            key: const ValueKey('training-progress-goal-save'),
            label: l10n.trainingProgressSave,
            onPressed: _valid
                ? () => Navigator.of(context).pop(_GoalEdit(_value))
                : null,
          ),
          if (widget.goal != null) ...[
            const SizedBox(height: NysanaSpacing.sm),
            NysanaButton(
              key: const ValueKey('training-progress-goal-remove'),
              label: l10n.trainingProgressRemoveGoal,
              variant: NysanaButtonVariant.text,
              onPressed: () => Navigator.of(context).pop(const _GoalEdit(null)),
            ),
          ],
        ],
      ),
    );
  }
}

/// «Жамбы · 30 м    72 %   ↑ 4»; a tap opens the weeks.
class _LineCard extends StatelessWidget {
  const _LineCard({required this.line});

  final ProgressLine line;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = line.current;
    final scored = (targetOf(line.key.targetKey)?.maxZone ?? 1) > 1;
    final title = progressTitle(l10n, line.key);
    return NysanaCard(
      key: ValueKey('training-progress-line-$title'),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _LineSheet(line: line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: SizedBox.square(
                  dimension: NysanaSizes.iconXl,
                  child: TargetFace(kind: faceKindOf(line.key.targetKey)),
                ),
              ),
              const SizedBox(width: NysanaSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    Text(
                      [
                        l10n.trainingArrows(c.arrows),
                        if (scored) l10n.trainingProgressPoints(c.points),
                      ].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
          const SizedBox(height: NysanaSpacing.sm),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: NysanaSpacing.md,
            runSpacing: NysanaSpacing.xs,
            children: [
              Text(_percent(c.percent), style: theme.textTheme.headlineSmall),
              Text(
                trendText(l10n, line),
                key: ValueKey('training-progress-trend-$title'),
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
          if (c.percent case final rate?) ...[
            const SizedBox(height: NysanaSpacing.sm),
            NysanaMeter(
              key: ValueKey('training-progress-meter-$title'),
              value: rate / 100,
              semanticsLabel: title,
            ),
          ],
        ],
      ),
    );
  }
}

/// The weeks of a line as bars of the hit rate; «Орта Азия» by stance.
class _LineSheet extends StatelessWidget {
  const _LineSheet({required this.line});

  final ProgressLine line;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final m = MaterialLocalizations.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            progressTitle(l10n, line.key),
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: NysanaSpacing.md),
          Text(l10n.trainingProgressWeeks, style: theme.textTheme.titleSmall),
          const SizedBox(height: NysanaSpacing.sm),
          for (final w in line.weeks) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    m.formatMediumDate(w.start),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                Text(
                  _percent(w.tally.percent),
                  style: theme.textTheme.titleSmall,
                ),
              ],
            ),
            if (w.tally.percent case final rate?) ...[
              const SizedBox(height: NysanaSpacing.xs),
              NysanaMeter(
                value: rate / 100,
                semanticsLabel: m.formatMediumDate(w.start),
              ),
            ],
            const SizedBox(height: NysanaSpacing.md),
          ],
          if (line.grouping case final g?) ...[
            const SizedBox(height: NysanaSpacing.lg),
            GroupingView(grouping: g, targetKey: line.key.targetKey),
          ],
          if (line.byStance.isNotEmpty) ...[
            const SizedBox(height: NysanaSpacing.lg),
            Text(
              l10n.trainingProgressByStance,
              style: theme.textTheme.titleSmall,
            ),
            for (final s in line.byStance)
              ListTile(
                key: ValueKey('training-progress-stance-${s.key.stance!.name}'),
                contentPadding: EdgeInsets.zero,
                title: Text(stanceName(l10n, s.key.stance!)),
                subtitle: Text(l10n.trainingArrows(s.current.arrows)),
                trailing: Text(
                  '${_percent(s.current.percent)}   ${trendText(l10n, s)}',
                  style: theme.textTheme.titleMedium,
                ),
              ),
          ],
        ],
      ),
    );
  }
}
