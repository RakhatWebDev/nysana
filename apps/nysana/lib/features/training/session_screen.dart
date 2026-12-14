import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'block_sheet.dart';
import 'end_timer_screen.dart';
import 'finish_sheet.dart';
import 'match_sheet.dart';
import 'mood_scale.dart';
import 'reset_strip.dart';
import 'training_providers.dart';
import 'training_text.dart';

part 'match_card.dart';

/// A training (`/training/s/:id`): its blocks in order; the last one takes
/// the next end with one tap. «Сменить дистанцию» starts a new block,
/// «Закончить» works at any moment.
class TrainingSessionScreen extends ConsumerWidget {
  const TrainingSessionScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final async = ref.watch(trainingSessionProvider(sessionId));
    final view = async.value;
    if (view == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.shellTabTraining)),
        body: async.isLoading
            ? const Center(child: CircularProgressIndicator())
            : async.hasError
            ? EmptyState(
                icon: Icons.error_outline,
                title: l10n.trainingLoadError,
                actionLabel: l10n.trainingRetry,
                onAction: () =>
                    ref.invalidate(trainingSessionProvider(sessionId)),
              )
            : EmptyState(
                icon: Icons.search_off,
                title: l10n.trainingNotFound,
                actionLabel: l10n.shellTabTraining,
                onAction: () => context.go('/training'),
              ),
      );
    }
    return _SessionView(view: view);
  }
}

/// Runs a diary write; a failure is shown, never swallowed.
Future<T?> _write<T>(
  BuildContext context,
  WidgetRef ref,
  Future<T> Function(TrainingDiary d) action,
) async {
  final diary = ref.read(trainingDiaryProvider).value;
  if (diary == null) return null;
  try {
    return await action(diary);
  } catch (_) {
    if (context.mounted) {
      final l10n = NysanaAppLocalizations.of(context);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.trainingSaveError)));
    }
    return null;
  }
}

class _SessionView extends ConsumerStatefulWidget {
  const _SessionView({required this.view});

  final TrainingSessionView view;

  @override
  ConsumerState<_SessionView> createState() => _SessionViewState();
}

class _SessionViewState extends ConsumerState<_SessionView> {
  final _scroll = ScrollController();
  int _lastSize = -1;

  /// «Как ты сейчас?» was skipped on this screen.
  bool _moodSkipped = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  int get _size => widget.view.blocks.fold(
    widget.view.blocks.length,
    (a, b) => a + b.ends.length,
  );

  /// After a new block or end the list follows it to the bottom.
  void _followBottom() {
    final size = _size;
    if (size == _lastSize) return;
    final first = _lastSize < 0;
    _lastSize = size;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (first) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(
          end,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _newBlock() async {
    final view = widget.view;
    final diary = ref.read(trainingDiaryProvider).value;
    // A repeated training goes on by its plan; otherwise the current block.
    final initial =
        await diary?.nextSetup(view.session.id) ??
        view.current?.setup.copyWith(plannedEnds: () => null) ??
        await diary?.lastSetup() ??
        const BlockSetup(
          kind: BlockKind.ends,
          disciplineKey: 'jamby',
          distanceM: 30,
        );
    if (!mounted) return;
    final setup = await showBlockSheet(context, initial: initial);
    if (setup == null || !mounted) return;
    if (setup.kind == BlockKind.match) return _newMatch(setup);
    await _write(context, ref, (d) => d.addBlock(view.session.id, setup));
  }

  /// «Матч» in the block sheet: the match sheet starts from its target.
  Future<void> _newMatch(BlockSetup initial) async {
    final diary = ref.read(trainingDiaryProvider).value;
    if (diary == null) return;
    final recent = await diary.recentOpponents();
    final views = [for (final s in await diary.sessions()) s.view];
    final now = DateTime.now();
    if (!mounted) return;
    final match = await showMatchSheet(
      context,
      recentOpponents: recent,
      levelOf: (key, distance) =>
          archerLevel(views, targetKey: key, distanceM: distance, now: now),
      initial: initial,
    );
    if (match == null || !mounted) return;
    await _write(
      context,
      ref,
      (d) => d.addMatch(widget.view.session.id, match),
    );
  }

  Future<void> _finish() async {
    final session = widget.view.session;
    final input = await showFinishSheet(context, session: session);
    if (input == null || !mounted) return;
    await _write(
      context,
      ref,
      (d) => d.finish(
        session.id,
        moodAfter: input.moodAfter,
        note: input.note,
        beforeCompetition: input.beforeCompetition,
        competitionLabel: input.competitionLabel,
      ),
    );
  }

  Future<void> _delete() async {
    final l10n = NysanaAppLocalizations.of(context);
    final ok = await showConfirmSheet(
      context,
      title: l10n.trainingDeleteTitle,
      message: l10n.trainingDeleteMessage,
      confirmLabel: l10n.trainingDelete,
    );
    if (!ok || !mounted) return;
    final router = GoRouter.of(context);
    await _write(context, ref, (d) => d.deleteSession(widget.view.session.id));
    if (mounted) router.go('/training');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final view = widget.view;
    final session = view.session;
    final active = session.active;
    _followBottom();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(sessionWhen(context, session.startedAt)),
            Text(
              l10n.trainingArrows(view.arrows),
              key: const ValueKey('training-total'),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            key: const ValueKey('training-menu'),
            onSelected: (v) {
              if (v == 'delete') _delete();
              if (v == 'edit') _finish();
            },
            itemBuilder: (_) => [
              if (!active)
                PopupMenuItem(
                  value: 'edit',
                  child: Text(l10n.trainingEditFinish),
                ),
              PopupMenuItem(value: 'delete', child: Text(l10n.trainingDelete)),
            ],
          ),
        ],
      ),
      body: ListView(
        controller: _scroll,
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          if (!active) ...[
            _FinishedCard(session: session),
            const SizedBox(height: NysanaSpacing.md),
          ],
          // Asked once, before the first arrow; skippable.
          if (active &&
              session.moodBefore == null &&
              !_moodSkipped &&
              view.arrows == 0) ...[
            _MoodBeforeCard(
              onAnswer: (v) =>
                  _write(context, ref, (d) => d.setMoodBefore(session.id, v)),
              onSkip: () => setState(() => _moodSkipped = true),
            ),
            const SizedBox(height: NysanaSpacing.md),
          ],
          for (final b in view.blocks) ...[
            if (b.kind == BlockKind.match)
              _MatchCard(
                key: ValueKey('match-${b.id}'),
                block: b,
                current: active && identical(b, view.current),
              )
            else
              _BlockCard(
                block: b,
                current: active && identical(b, view.current),
              ),
            const SizedBox(height: NysanaSpacing.md),
          ],
          if (view.blocks.isEmpty && active)
            EmptyState(
              icon: Icons.add_circle_outline,
              title: l10n.trainingNoBlocks,
              actionLabel: l10n.trainingNewBlock,
              onAction: _newBlock,
            ),
        ],
      ),
      bottomNavigationBar: active
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  NysanaSpacing.lg,
                  NysanaSpacing.sm,
                  NysanaSpacing.lg,
                  NysanaSpacing.md,
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: NysanaButton(
                        key: const ValueKey('training-new-block'),
                        label: view.blocks.isEmpty
                            ? l10n.trainingNewBlock
                            : l10n.trainingChangeDistance,
                        variant: NysanaButtonVariant.secondary,
                        onPressed: _newBlock,
                      ),
                    ),
                    const SizedBox(width: NysanaSpacing.md),
                    Expanded(
                      flex: 2,
                      child: NysanaButton(
                        key: const ValueKey('training-finish'),
                        label: l10n.trainingFinish,
                        onPressed: _finish,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }
}

/// «Как ты сейчас?» 1–5 at the start of a training.
class _MoodBeforeCard extends StatelessWidget {
  const _MoodBeforeCard({required this.onAnswer, required this.onSkip});

  final ValueChanged<int> onAnswer;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    return NysanaCard(
      key: const ValueKey('training-mood-before'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.trainingMoodBeforeQuestion,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              TextButton(
                key: const ValueKey('training-mood-before-skip'),
                onPressed: onSkip,
                child: Text(l10n.trainingMoodSkip),
              ),
            ],
          ),
          MoodScale(
            value: null,
            keyPrefix: 'training-mood-before',
            onChanged: (v) {
              if (v != null) onAnswer(v);
            },
          ),
        ],
      ),
    );
  }
}

class _FinishedCard extends StatelessWidget {
  const _FinishedCard({required this.session});

  final TrainingSessionInfo session;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final mood = session.moodAfter ?? session.moodBefore;
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: NysanaSpacing.sm,
            runSpacing: NysanaSpacing.sm,
            children: [
              StatusChip(
                label: l10n.trainingFinished,
                kind: StatusKind.neutral,
              ),
              if (mood != null)
                StatusChip(
                  key: const ValueKey('training-mood-chip'),
                  label: moodBeforeAfter(
                    l10n,
                    session.moodBefore,
                    session.moodAfter,
                  ),
                  kind: moodKind(mood),
                ),
              if (session.beforeCompetition)
                StatusChip(
                  label: session.competitionLabel == null
                      ? l10n.trainingBeforeCompetition
                      : '${l10n.trainingBeforeCompetition}: '
                            '${session.competitionLabel}',
                  kind: StatusKind.info,
                ),
            ],
          ),
          if (session.note case final note?) ...[
            const SizedBox(height: NysanaSpacing.sm),
            Text(note, style: theme.textTheme.bodyMedium),
          ],
          if (mood == null && session.note == null)
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.xs),
              child: Text(
                l10n.trainingFinishedEmpty,
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}

/// A block: its title, its ends (tap one to fix it) and, for the current
/// block, the pad that records the next end.
class _BlockCard extends ConsumerStatefulWidget {
  const _BlockCard({required this.block, required this.current});

  final TrainingBlockInfo block;
  final bool current;

  @override
  ConsumerState<_BlockCard> createState() => _BlockCardState();
}

class _BlockCardState extends ConsumerState<_BlockCard> {
  /// The stance picked for the next end; null — [TrainingBlockInfo.nextStance].
  Stance? _stance;
  int _stanceFor = -1;

  Future<void> _addEnd({int? hits, List<int>? scores}) async {
    final b = widget.block;
    final stance = _stance;
    setState(() => _stance = null);
    await _write(
      context,
      ref,
      (d) => d.addEnd(b.id, hits: hits, scores: scores, stance: stance),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final b = widget.block;
    final current = widget.current;
    final next = b.ends.length + 1;
    final plan = b.plannedEnds;
    // A pick holds for its end only.
    if (_stanceFor != next) {
      _stanceFor = next;
      _stance = null;
    }
    final nextStance = _stance ?? b.nextStance;
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  setupTitle(l10n, b.setup),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Text(blockResult(l10n, b), style: theme.textTheme.titleMedium),
            ],
          ),
          if (b.kind == BlockKind.ends && b.ends.isNotEmpty) ...[
            const SizedBox(height: NysanaSpacing.sm),
            Wrap(
              spacing: NysanaSpacing.xs,
              runSpacing: NysanaSpacing.xs,
              children: [
                for (final (i, e) in b.ends.indexed)
                  ActionChip(
                    key: ValueKey('training-end-${e.id}'),
                    label: Text('${e.points}'),
                    tooltip: l10n.trainingEndNumber(i + 1),
                    onPressed: () => _editEnd(b, e, i + 1),
                  ),
              ],
            ),
          ],
          if (current) ...[
            const SizedBox(height: NysanaSpacing.md),
            if (b.kind == BlockKind.count)
              _CountPad(block: b)
            else ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      plan == null
                          ? l10n.trainingEndNumber(next)
                          : l10n.trainingEndOfPlan(next, plan),
                      key: const ValueKey('training-next-end'),
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  // The end timer (T25): optional, records nothing.
                  EndTimerButton(arrows: b.arrowsPerEnd),
                ],
              ),
              if (nextStance != null) ...[
                const SizedBox(height: NysanaSpacing.sm),
                _StanceChips(
                  keyPrefix: 'training-next-stance',
                  selected: nextStance,
                  onPick: (s) => setState(() => _stance = s),
                ),
              ],
              const SizedBox(height: NysanaSpacing.sm),
              if (b.scoring == Scoring.zones)
                _ZonesPad(
                  key: ValueKey('zones-${b.id}-$next'),
                  arrows: b.arrowsPerEnd,
                  zones: b.zones,
                  onDone: (scores) => _addEnd(scores: scores),
                )
              else
                _HitsPad(
                  arrows: b.arrowsPerEnd,
                  onPick: (hits) => _addEnd(hits: hits),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _editEnd(
    TrainingBlockInfo b,
    TrainingEndInfo e,
    int number,
  ) async {
    final l10n = NysanaAppLocalizations.of(context);
    final result = await showModalBottomSheet<_EndEdit>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => Padding(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.trainingEndNumber(number),
              style: Theme.of(sheet).textTheme.titleLarge,
            ),
            const SizedBox(height: NysanaSpacing.md),
            if (b.stanceOf(e) case final st?) ...[
              _StanceChips(
                keyPrefix: 'training-end-stance',
                selected: st,
                onPick: (s) => Navigator.of(
                  sheet,
                ).pop(_EndEdit(stance: s, restance: true)),
              ),
              const SizedBox(height: NysanaSpacing.md),
            ],
            if (b.scoring == Scoring.zones)
              _ZonesPad(
                arrows: e.arrows,
                zones: b.zones,
                initial: e.scores,
                onDone: (s) => Navigator.of(sheet).pop(_EndEdit(scores: s)),
              )
            else
              _HitsPad(
                arrows: e.arrows,
                selected: e.hits,
                onPick: (h) => Navigator.of(sheet).pop(_EndEdit(hits: h)),
              ),
            const SizedBox(height: NysanaSpacing.lg),
            NysanaButton(
              key: const ValueKey('training-end-delete'),
              label: l10n.trainingEndDelete,
              icon: Icons.delete_outline,
              variant: NysanaButtonVariant.text,
              onPressed: () =>
                  Navigator.of(sheet).pop(const _EndEdit(delete: true)),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    await _write(
      context,
      ref,
      (d) => result.delete
          ? d.deleteEnd(e.id)
          : result.restance
          // The pattern's own stance is kept as «by the pattern».
          ? d.setEndStance(
              e.id,
              result.stance == b.stanceAt(number) ? null : result.stance,
            )
          : d.updateEnd(e.id, hits: result.hits, scores: result.scores),
    );
  }
}

final class _EndEdit {
  const _EndEdit({
    this.hits,
    this.scores,
    this.delete = false,
    this.stance,
    this.restance = false,
  });

  final int? hits;
  final List<int>? scores;
  final bool delete;

  /// A new stance ([restance]) for an Orta Asia end.
  final Stance? stance;
  final bool restance;
}

/// «Стоя · С разворотом · С колена»: the stance of an Orta Asia end.
class _StanceChips extends StatelessWidget {
  const _StanceChips({
    required this.keyPrefix,
    required this.selected,
    required this.onPick,
  });

  final String keyPrefix;
  final Stance selected;
  final ValueChanged<Stance> onPick;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Wrap(
      spacing: NysanaSpacing.sm,
      runSpacing: NysanaSpacing.sm,
      children: [
        for (final s in Stance.values)
          ChoiceChip(
            key: ValueKey('$keyPrefix-${s.name}'),
            label: Text(stanceName(l10n, s)),
            selected: s == selected,
            onSelected: (_) => onPick(s),
          ),
      ],
    );
  }
}

/// Lays [count] equal buttons out in rows that fill the width: one row up
/// to 6, two rows up to 12, then rows of 6.
Widget _padGrid(int count, Widget Function(int i) button) => LayoutBuilder(
  builder: (context, c) {
    final perRow = count <= 6 ? count : (count <= 12 ? (count + 1) ~/ 2 : 6);
    const gap = NysanaSpacing.sm;
    final w = (c.maxWidth - gap * (perRow - 1)) / perRow;
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (var i = 0; i < count; i++)
          SizedBox(
            width: w,
            height: NysanaSizes.minTouchTarget + NysanaSpacing.md,
            child: button(i),
          ),
      ],
    );
  },
);

/// «Сколько попал»: one button per possible count, one tap records it.
class _HitsPad extends StatelessWidget {
  const _HitsPad({
    super.key,
    required this.arrows,
    required this.onPick,
    this.selected,
  });

  final int arrows;
  final int? selected;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      padding: EdgeInsets.zero,
      textStyle: Theme.of(context).textTheme.titleLarge,
    );
    return _padGrid(
      arrows + 1,
      (h) => h == selected
          ? FilledButton(
              key: ValueKey('training-hits-$h'),
              style: style,
              onPressed: () => onPick(h),
              child: Text('$h'),
            )
          : FilledButton.tonal(
              key: ValueKey('training-hits-$h'),
              style: style,
              onPressed: () => onPick(h),
              child: Text('$h'),
            ),
    );
  }
}

/// The zones of the target («М 1 2», «М 1 2 3 4 5»; old blocks 10…1 М):
/// a score per arrow, the end is recorded by itself when every arrow has a
/// score. Shows which arrow is next and the running total.
class _ZonesPad extends StatefulWidget {
  const _ZonesPad({
    super.key,
    required this.arrows,
    required this.zones,
    required this.onDone,
    this.initial,
  });

  final int arrows;

  /// Scores from 0 (miss) up.
  final List<int> zones;
  final List<int>? initial;
  final ValueChanged<List<int>> onDone;

  @override
  State<_ZonesPad> createState() => _ZonesPadState();
}

class _ZonesPadState extends State<_ZonesPad> {
  // Correcting an end starts empty: the old scores are shown above.
  final _scores = <int>[];

  void _tap(int s) {
    if (_scores.length >= widget.arrows) return;
    setState(() => _scores.add(s));
    if (_scores.length == widget.arrows) {
      final done = List<int>.of(_scores);
      setState(_scores.clear);
      widget.onDone(done);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final style = FilledButton.styleFrom(
      padding: EdgeInsets.zero,
      textStyle: theme.textTheme.titleLarge,
    );
    Widget key(int s, {String? label}) => FilledButton.tonal(
      key: ValueKey('training-zone-$s'),
      style: style,
      onPressed: () => _tap(s),
      child: Text(label ?? '$s'),
    );
    final old = widget.initial;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (old != null)
          Text(
            l10n.trainingWas(old.join(' ')),
            style: theme.textTheme.bodySmall,
          ),
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.trainingArrowOf(
                  (_scores.length + 1).clamp(1, widget.arrows),
                  widget.arrows,
                ),
                key: const ValueKey('training-arrow-of'),
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Text(
              l10n.trainingEndSum(_scores.fold(0, (a, b) => a + b)),
              key: const ValueKey('training-end-sum'),
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                [
                  for (var i = 0; i < widget.arrows; i++)
                    i < _scores.length
                        ? (_scores[i] == 0
                              ? l10n.trainingMissShort
                              : '${_scores[i]}')
                        : '·',
                ].join('  '),
                key: const ValueKey('training-zones-entered'),
                style: theme.textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: l10n.trainingUndoArrow,
              onPressed: _scores.isEmpty
                  ? null
                  : () => setState(_scores.removeLast),
              icon: const Icon(Icons.backspace_outlined),
            ),
          ],
        ),
        const SizedBox(height: NysanaSpacing.sm),
        // Few zones go М 1 2 …, the way the target is read; the old 0–10
        // scale keeps 10 9 … 1 М, the high zones first.
        _padGrid(widget.zones.length, (i) {
          final few = widget.zones.length <= 6;
          final s = few ? widget.zones[i] : widget.zones.reversed.elementAt(i);
          return s == 0 ? key(0, label: l10n.trainingMissShort) : key(s);
        }),
      ],
    );
  }
}

/// «+ стрелы» for warm-up, sighting and technique: the volume counts.
class _CountPad extends ConsumerWidget {
  const _CountPad({required this.block});

  final TrainingBlockInfo block;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    Widget add(int n) => FilledButton.tonal(
      key: ValueKey('training-add-$n'),
      onPressed: () => _write(context, ref, (d) => d.addArrows(block.id, n)),
      child: Text(n > 0 ? '+$n' : '$n'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.trainingAddArrows,
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: NysanaSpacing.sm),
        Wrap(
          spacing: NysanaSpacing.sm,
          runSpacing: NysanaSpacing.sm,
          children: [add(1), add(3), add(5), add(6), add(9), add(10), add(-1)],
        ),
      ],
    );
  }
}
