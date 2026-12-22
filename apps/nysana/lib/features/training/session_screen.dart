import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_club/nysana_club.dart' show ClubError;
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/pilot.dart';
import 'block_sheet.dart';
import 'club/club_providers.dart';
import 'end_photo.dart';
import 'end_timer_screen.dart';
import 'finish_sheet.dart';
import 'gear_screen.dart';
import 'match_sheet.dart';
import 'mood_scale.dart';
import 'reset_strip.dart';
import 'score_pads.dart';
import 'sync_line.dart';
import 'target_marks.dart';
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
  } catch (e) {
    if (context.mounted) {
      final l10n = NysanaAppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is TrainingReadOnly
                ? l10n.trainingCopyReadOnly
                : l10n.trainingSaveError,
          ),
        ),
      );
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
    final match = await pickMatch(context, diary, initial);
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
    ref.read(pilotProvider).event(PilotEvents.trainingFinished);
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
          if (!session.readOnly)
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
                PopupMenuItem(
                  value: 'delete',
                  child: Text(l10n.trainingDelete),
                ),
              ],
            ),
        ],
      ),
      body: ListView(
        controller: _scroll,
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          if (!active) const TrainingSyncLine(always: true),
          if (session.readOnly) ...[
            _CopyCard(session: session),
            const SizedBox(height: NysanaSpacing.md),
          ] else if (!active) ...[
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
                readOnly: session.readOnly,
              )
            else
              _BlockCard(
                block: b,
                current: active && identical(b, view.current),
                readOnly: session.readOnly,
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const TrainingSyncLine(always: true),
                    Row(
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

/// A club competition copy: where it came from and
/// «Не учитывать в статистике».
class _CopyCard extends ConsumerWidget {
  const _CopyCard({required this.session});

  final TrainingSessionInfo session;

  /// «Это не я»: asks once, then the server takes the copy away.
  Future<void> _disown(BuildContext context, WidgetRef ref, String comp) async {
    final l10n = NysanaAppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final sure = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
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
              Text(l10n.trainingDisownHint),
              const SizedBox(height: NysanaSpacing.md),
              NysanaButton(
                key: const ValueKey('training-disown-ok'),
                label: l10n.trainingDisown,
                onPressed: () => Navigator.of(sheet).pop(true),
              ),
            ],
          ),
        ),
      ),
    );
    if (sure != true) return;
    try {
      final diary = await ref.read(trainingDiaryProvider.future);
      await ref.read(clubRepositoryProvider).disownBoard(comp);
      await diary?.sync();
      router.go('/training');
      messenger.showSnackBar(SnackBar(content: Text(l10n.trainingDisowned)));
    } on ClubError {
      messenger.showSnackBar(SnackBar(content: Text(l10n.clubError)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    return NysanaCard(
      key: const ValueKey('training-copy'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: NysanaSpacing.sm,
            runSpacing: NysanaSpacing.sm,
            children: [
              StatusChip(
                label: session.fromBoard
                    ? l10n.trainingBoardCopy
                    : l10n.trainingClubComp,
                kind: StatusKind.info,
              ),
              if (session.place case final club?)
                StatusChip(label: club, kind: StatusKind.neutral),
              StatusChip(
                key: const ValueKey('training-trust'),
                label: trustText(l10n, session.trust),
                icon: Icons.verified_outlined,
                kind: StatusKind.success,
              ),
            ],
          ),
          const SizedBox(height: NysanaSpacing.xs),
          Text(l10n.trainingCopyHint, style: theme.textTheme.bodySmall),
          SwitchListTile(
            key: const ValueKey('training-stats-hidden'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.trainingStatsHidden),
            value: session.statsHidden,
            onChanged: (v) =>
                _write(context, ref, (d) => d.setStatsHidden(session.id, v)),
          ),
          if (session.originCompId case final comp?
              when session.fromBoard &&
                  ref.watch(ownBoardProvider(comp)).value == false)
            NysanaButton(
              key: const ValueKey('training-disown'),
              label: l10n.trainingDisown,
              icon: Icons.person_off_outlined,
              variant: NysanaButtonVariant.text,
              onPressed: () => _disown(context, ref, comp),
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
  const _BlockCard({
    required this.block,
    required this.current,
    this.readOnly = false,
  });

  final TrainingBlockInfo block;
  final bool current;

  /// A club competition copy: shown, never changed.
  final bool readOnly;

  @override
  ConsumerState<_BlockCard> createState() => _BlockCardState();
}

class _BlockCardState extends ConsumerState<_BlockCard> {
  /// The stance picked for the next end; null — [TrainingBlockInfo.nextStance].
  Stance? _stance;
  int _stanceFor = -1;

  /// Marks of the next end (T20), placed before its score.
  List<ArrowMark?>? _marks;

  /// The target photo of the next end (T20).
  Uint8List? _photo;

  /// «Ещё подход» over the plan: the pad is open again.
  bool _overPlan = false;

  /// Takes back the end recorded last: a wrong tap is fixed in one more.
  Future<void> _undoEnd() async {
    final ends = widget.block.ends;
    if (ends.isEmpty || !claimEndTap()) return;
    final l10n = NysanaAppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final done = await _write(context, ref, (d) async {
      await d.deleteEnd(ends.last.id);
      return true;
    });
    if (done != true) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.trainingEndUndone(ends.length, ends.last.points)),
        ),
      );
  }

  /// «Ещё круг»: the same block once more, so each round keeps its own
  /// result (a record needs exactly the ends of a round).
  Future<void> _moreRound() async {
    if (!claimEndTap()) return;
    final b = widget.block;
    await _write(
      context,
      ref,
      (d) => d.addBlock(b.row.data['session_id']! as String, b.setup),
    );
  }

  Future<void> _addEnd({int? hits, List<int>? scores}) async {
    final b = widget.block;
    final stance = _stance;
    final marks = _marks;
    final photo = _photo;
    setState(() {
      _stance = null;
      _marks = null;
      _photo = null;
    });
    await _write(
      context,
      ref,
      (d) => d.addEnd(
        b.id,
        hits: hits,
        scores: scores,
        stance: stance,
        marks: marks,
        photo: photo,
      ),
    );
  }

  Future<void> _photoNext() async {
    final bytes = await takeTargetPhoto(context, ref);
    if (bytes == null || !mounted) return;
    setState(() => _photo = bytes);
  }

  Future<void> _markNext() async {
    final b = widget.block;
    final marks = await showTargetMarks(
      context,
      targetKey: b.target?.key,
      arrows: b.arrowsPerEnd,
      initial: _marks,
    );
    if (marks == null || !mounted) return;
    setState(() => _marks = marks.isEmpty ? null : marks);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final b = widget.block;
    final current = widget.current;
    final next = b.ends.length + 1;
    final plan = b.plannedEnds;
    // The plan is shot: no «Подход 6 из 5», the next round is offered.
    final target = b.target;
    final roundDone = plan != null
        ? b.ends.length >= plan
        : target != null && standardRoundPoints(b, target) != null;
    final planDone = b.ends.length == plan && !_overPlan;
    // A pick holds for its end only.
    if (_stanceFor != next) {
      _stanceFor = next;
      _stance = null;
      _marks = null;
      _photo = null;
    }
    final nextStance = _stance ?? b.nextStance;
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (current) ...[
            NysanaHeroCard(
              padding: const EdgeInsets.all(NysanaSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (b.kind == BlockKind.ends) ...[
                        ExcludeSemantics(
                          child: SizedBox.square(
                            dimension: NysanaSizes.iconXl,
                            child: TargetFace(
                              kind: faceKindOf(b.setup.disciplineKey),
                            ),
                          ),
                        ),
                        const SizedBox(width: NysanaSpacing.md),
                      ],
                      Expanded(
                        child: Text(
                          setupTitle(l10n, b.setup),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: NysanaBrand.heroInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: NysanaSpacing.xs),
                  Text(
                    blockResult(l10n, b),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: NysanaBrand.heroInk,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: NysanaSpacing.sm),
          ] else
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
          if (b.kind == BlockKind.ends && b.arrows > 0)
            Text(
              l10n.trainingHitsPercent((100 * b.hits / b.arrows).round()),
              key: ValueKey('training-percent-${b.id}'),
              style: theme.textTheme.bodySmall,
            ),
          BlockGearLine(block: b),
          if (b.kind == BlockKind.ends && b.ends.isNotEmpty) ...[
            const SizedBox(height: NysanaSpacing.sm),
            Wrap(
              spacing: NysanaSpacing.xs,
              runSpacing: NysanaSpacing.xs,
              children: [
                for (final (i, e) in b.ends.indexed)
                  ActionChip(
                    key: ValueKey('training-end-${e.id}'),
                    avatar: e.photo == null
                        ? null
                        : const Icon(Icons.photo_camera_outlined),
                    label: Text('${e.points}'),
                    tooltip: l10n.trainingEndNumber(i + 1),
                    onPressed: widget.readOnly
                        ? null
                        : () => _editEnd(b, e, i + 1),
                  ),
              ],
            ),
          ],
          if (current) ...[
            const SizedBox(height: NysanaSpacing.md),
            if (b.kind == BlockKind.count)
              _CountPad(block: b)
            else if (planDone) ...[
              Text(
                l10n.trainingRoundDone,
                key: const ValueKey('training-round-done'),
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: NysanaSpacing.sm),
              _moreRoundButton(l10n),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  NysanaButton(
                    key: const ValueKey('training-more-end'),
                    label: l10n.trainingMoreEnd,
                    icon: Icons.add,
                    variant: NysanaButtonVariant.text,
                    onPressed: () => setState(() => _overPlan = true),
                  ),
                  _undoButton(l10n),
                ],
              ),
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      plan == null
                          ? l10n.trainingEndNumber(next)
                          : next > plan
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
                ZonesPad(
                  key: ValueKey('zones-${b.id}-$next'),
                  arrows: b.arrowsPerEnd,
                  zones: b.zones,
                  draftKey: b.id,
                  onDone: (scores) => _addEnd(scores: scores),
                )
              else
                HitsPad(
                  arrows: b.arrowsPerEnd,
                  onPick: (hits) => _addEnd(hits: hits),
                ),
              const SizedBox(height: NysanaSpacing.xs),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  NysanaButton(
                    key: const ValueKey('training-next-marks'),
                    label: _marks == null
                        ? l10n.trainingMarksButton
                        : l10n.trainingMarksCount(
                            _marks!.length,
                            b.arrowsPerEnd,
                          ),
                    icon: Icons.ads_click,
                    variant: NysanaButtonVariant.text,
                    onPressed: _markNext,
                  ),
                  NysanaButton(
                    key: const ValueKey('training-next-photo'),
                    label: _photo == null
                        ? l10n.trainingPhotoButton
                        : l10n.trainingPhotoTaken,
                    icon: _photo == null
                        ? Icons.photo_camera_outlined
                        : Icons.check_circle_outline,
                    variant: NysanaButtonVariant.text,
                    onPressed: _photoNext,
                  ),
                  if (b.ends.isNotEmpty) _undoButton(l10n),
                ],
              ),
              if (roundDone) _moreRoundButton(l10n),
            ],
          ],
        ],
      ),
    );
  }

  Widget _undoButton(NysanaAppLocalizations l10n) => NysanaButton(
    key: const ValueKey('training-undo-end'),
    label: l10n.trainingUndoEnd,
    icon: Icons.undo,
    variant: NysanaButtonVariant.text,
    onPressed: _undoEnd,
  );

  Widget _moreRoundButton(NysanaAppLocalizations l10n) => NysanaButton(
    key: const ValueKey('training-more-round'),
    label: l10n.trainingMoreRound,
    icon: Icons.replay,
    onPressed: _moreRound,
  );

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
      builder: (sheet) => SingleChildScrollView(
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
              ZonesPad(
                arrows: e.arrows,
                zones: b.zones,
                initial: e.scores,
                onDone: (s) => Navigator.of(sheet).pop(_EndEdit(scores: s)),
              )
            else
              HitsPad(
                arrows: e.arrows,
                selected: e.hits,
                onPick: (h) => Navigator.of(sheet).pop(_EndEdit(hits: h)),
              ),
            const SizedBox(height: NysanaSpacing.md),
            if (e.photo case final path?) ...[
              EndPhotoThumb(path: path),
              Row(
                children: [
                  Expanded(
                    child: NysanaButton(
                      key: const ValueKey('training-end-photo-retake'),
                      label: l10n.trainingPhotoRetake,
                      icon: Icons.photo_camera_outlined,
                      variant: NysanaButtonVariant.text,
                      onPressed: () => Navigator.of(
                        sheet,
                      ).pop(const _EndEdit(rephoto: true)),
                    ),
                  ),
                  Expanded(
                    child: NysanaButton(
                      key: const ValueKey('training-end-photo-remove'),
                      label: l10n.trainingPhotoRemove,
                      icon: Icons.delete_outline,
                      variant: NysanaButtonVariant.text,
                      onPressed: () => Navigator.of(
                        sheet,
                      ).pop(const _EndEdit(unphoto: true)),
                    ),
                  ),
                ],
              ),
            ] else
              NysanaButton(
                key: const ValueKey('training-end-photo-take'),
                label: l10n.trainingPhotoButton,
                icon: Icons.photo_camera_outlined,
                variant: NysanaButtonVariant.secondary,
                onPressed: () =>
                    Navigator.of(sheet).pop(const _EndEdit(rephoto: true)),
              ),
            const SizedBox(height: NysanaSpacing.sm),
            NysanaButton(
              key: const ValueKey('training-end-marks'),
              label: e.marks == null
                  ? l10n.trainingMarksButton
                  : l10n.trainingMarksCount(e.marks!.length, e.arrows),
              icon: Icons.ads_click,
              variant: NysanaButtonVariant.secondary,
              onPressed: () =>
                  Navigator.of(sheet).pop(const _EndEdit(remark: true)),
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
    if (result.unphoto) {
      await _write(context, ref, (d) => d.removeEndPhoto(e.id));
      return;
    }
    if (result.rephoto) {
      final bytes = await takeTargetPhoto(context, ref);
      if (bytes == null || !mounted) return;
      await _write(context, ref, (d) => d.setEndPhoto(e.id, bytes));
      return;
    }
    if (result.remark) {
      final marks = await showTargetMarks(
        context,
        targetKey: b.target?.key,
        arrows: e.arrows,
        initial: e.marks,
      );
      if (marks == null || !mounted) return;
      await _write(
        context,
        ref,
        (d) => d.setEndMarks(e.id, marks.isEmpty ? null : marks),
      );
      return;
    }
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
    this.remark = false,
    this.rephoto = false,
    this.unphoto = false,
  });

  final int? hits;
  final List<int>? scores;
  final bool delete;

  /// A new stance ([restance]) for an Orta Asia end.
  final Stance? stance;
  final bool restance;

  /// Open the marks of the end (T20).
  final bool remark;

  /// Take (again) or delete the end's target photo (T20).
  final bool rephoto;
  final bool unphoto;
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
