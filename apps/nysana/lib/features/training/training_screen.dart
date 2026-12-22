import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/club_calendar.dart' show clubsWithNewsProvider;
import '../../shared/lessons.dart' show lessonsProvider;
import '../../shared/journey_entry.dart';
import '../../shared/pilot.dart';
import 'club/my_club_screen.dart' show NewsDot;
import 'block_sheet.dart';
import 'match_sheet.dart';
import 'mood_scale.dart';
import 'coach/coach_screens.dart';
import 'training_providers.dart';
import 'training_text.dart';

/// Training (`/training`): the diary. A guest is asked to sign in. Signed
/// in: «Мой прогресс», «Повторить тренировку» (the last training's
/// first block, one tap to the first end; its next blocks are offered by
/// «Сменить дистанцию»), «Начать
/// тренировку», the training that is going on, and past trainings. Works
/// without the network; what is not sent yet is said below.
///
/// [start] comes from Home's buttons (`/training?start=new|repeat`): the
/// screen opens the start sheet (or repeats the last training) once and
/// drops the query.
class TrainingScreen extends ConsumerWidget {
  const TrainingScreen({this.start, super.key});

  /// `new` — «Начать тренировку», `repeat` — «Повторить прошлую».
  final String? start;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final diary = ref.watch(trainingDiaryProvider);
    final Widget body = switch (diary) {
      AsyncData(value: null) => SafeArea(
        top: false,
        child: EmptyState(
          icon: Icons.track_changes,
          title: l10n.trainingGuest,
          actionLabel: l10n.profileSignIn,
          onAction: () => context.push('/sign-in'),
        ),
      ),
      AsyncData() => _Diary(start: start),
      AsyncError() => SafeArea(
        top: false,
        child: EmptyState(
          icon: Icons.error_outline,
          title: l10n.trainingLoadError,
          actionLabel: l10n.trainingRetry,
          onAction: () => ref.invalidate(trainingStoreProvider),
        ),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
    return Scaffold(
      appBar: AppBar(title: Text(l10n.shellTabTraining)),
      body: body,
    );
  }
}

class _Diary extends ConsumerStatefulWidget {
  const _Diary({this.start});

  final String? start;

  @override
  ConsumerState<_Diary> createState() => _DiaryState();
}

class _DiaryState extends ConsumerState<_Diary> {
  @override
  void initState() {
    super.initState();
    _startFromHome();
  }

  @override
  void didUpdateWidget(_Diary old) {
    super.didUpdateWidget(old);
    if (widget.start != old.start) _startFromHome();
  }

  /// Home's «Начать тренировку» / «Повторить прошлую»: once, then the query
  /// is dropped so a rebuild does not start again.
  void _startFromHome() {
    final mode = widget.start;
    if (mode != 'new' && mode != 'repeat') return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      GoRouter.of(context).go('/training');
      BlockSetup? setup;
      if (mode == 'repeat') {
        final plan = await ref.read(trainingLastPlanProvider.future);
        setup = plan.isEmpty ? null : plan.first;
      }
      if (!mounted) return;
      await _start(context, ref, setup: setup);
    });
  }

  Future<void> _start(
    BuildContext context,
    WidgetRef ref, {
    BlockSetup? setup,
  }) async {
    final router = GoRouter.of(context);
    final diary = ref.read(trainingDiaryProvider).value;
    if (diary == null) return;
    var first = setup;
    if (first == null) {
      final last = await diary.lastSetup();
      if (!context.mounted) return;
      first = await showBlockSheet(
        context,
        initial:
            last ??
            const BlockSetup(
              kind: BlockKind.ends,
              disciplineKey: 'jamby',
              distanceM: 30,
            ),
      );
      if (first == null) return;
    }
    // «Матч» in the start sheet: the match sheet first, then the training.
    MatchSetup? match;
    if (first.kind == BlockKind.match) {
      if (!context.mounted) return;
      match = await pickMatch(context, diary, first);
      if (match == null) return;
    }
    try {
      final String id;
      if (match != null) {
        id = await diary.startSession();
        await diary.addMatch(id, match);
      } else {
        id = await diary.startSession(first: first);
      }
      ref.read(pilotProvider).event(PilotEvents.trainingStarted);
      router.go('/training/s/$id');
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
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final sessions = ref.watch(trainingSessionsProvider).value;
    final plan = ref.watch(trainingLastPlanProvider).value ?? const [];
    if (sessions == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final active = [
      for (final s in sessions)
        if (s.session.active) s,
    ];
    final past = [
      for (final s in sessions)
        if (!s.session.active) s,
    ];
    // The top part is built whole (it is short); past trainings, which
    // grow without end, are a lazy list.
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            NysanaSpacing.lg,
            NysanaSpacing.lg,
            NysanaSpacing.lg,
            0,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SyncLine(),
                _ProgressHero(onStart: () => _start(context, ref)),
                const SizedBox(height: NysanaSpacing.md),
                const CoachTasksEntry(),
                const _EntryGrid(),
                const JourneyEntry(key: ValueKey('training-journey')),
                const SizedBox(height: NysanaSpacing.md),
                for (final s in active) ...[
                  NysanaCard(
                    key: ValueKey('training-active-${s.session.id}'),
                    onTap: () => context.go('/training/s/${s.session.id}'),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.trainingActive,
                                style: theme.textTheme.titleMedium,
                              ),
                              Text(
                                '${sessionWhen(context, s.session.startedAt)} · '
                                '${l10n.trainingArrows(s.arrows)}',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _Pill(l10n.trainingContinue),
                      ],
                    ),
                  ),
                  const SizedBox(height: NysanaSpacing.md),
                ],
                // While a training goes on, «Продолжить» is the main action; a
                // second one (morning and evening) is still a tap away.
                if (plan.isNotEmpty && active.isEmpty) ...[
                  NysanaButton(
                    key: const ValueKey('training-repeat-last'),
                    variant: NysanaButtonVariant.secondary,
                    label:
                        '${l10n.trainingRepeatLast}: '
                        '${[for (final b in plan) setupTitle(l10n, b)].join(' → ')}',
                    icon: Icons.replay,
                    expanded: true,
                    onPressed: () => _start(context, ref, setup: plan.first),
                  ),
                  const SizedBox(height: NysanaSpacing.sm),
                ],
                const SizedBox(height: NysanaSpacing.lg),
                Text(l10n.trainingHistory, style: theme.textTheme.titleMedium),
                const SizedBox(height: NysanaSpacing.sm),
                if (past.isEmpty)
                  Text(
                    l10n.trainingNoHistory,
                    style: theme.textTheme.bodyMedium,
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          // Scrolls under the glass bottom bar: end clear of it.
          padding: EdgeInsets.fromLTRB(
            NysanaSpacing.lg,
            0,
            NysanaSpacing.lg,
            NysanaSpacing.lg + MediaQuery.paddingOf(context).bottom,
          ),
          sliver: SliverList.builder(
            itemCount: past.length,
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.only(bottom: NysanaSpacing.sm),
              child: _PastCard(summary: past[i]),
            ),
          ),
        ),
      ],
    );
  }
}

class _PastCard extends StatelessWidget {
  const _PastCard({required this.summary});

  final TrainingSessionSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = NysanaColors.of(context);
    final s = summary.session;
    final mood = s.moodAfter;
    final blocks = [
      for (final b in summary.view.blocks)
        if (b.kind == BlockKind.ends)
          '${setupTitle(l10n, b.setup)}  ${blockResult(l10n, b)}',
    ];
    return NysanaCard(
      key: ValueKey('training-past-${s.id}'),
      onTap: () => context.go('/training/s/${s.id}'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(
              top: NysanaSpacing.xs,
              right: NysanaSpacing.md,
            ),
            child: Icon(
              mood == null ? Icons.circle_outlined : Icons.circle,
              size: NysanaSizes.iconSm,
              color: mood == null
                  ? theme.colorScheme.outline
                  : moodColor(colors, mood).fill,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        sessionWhen(context, s.startedAt),
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    Text(l10n.trainingArrows(summary.arrows)),
                  ],
                ),
                for (final line in blocks)
                  Text(line, style: theme.textTheme.bodySmall),
                Text(
                  trustText(l10n, s.trust),
                  key: ValueKey('training-trust-${s.id}'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
                if (s.beforeCompetition)
                  Text(
                    s.competitionLabel == null
                        ? l10n.trainingBeforeCompetition
                        : '${l10n.trainingBeforeCompetition}: '
                              '${s.competitionLabel}',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// «Продолжить» on a training going on: a tint pill (design pack).
class _Pill extends StatelessWidget {
  const _Pill(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: NysanaSpacing.md,
        vertical: NysanaSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(NysanaRadii.sm),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          color: scheme.onPrimaryContainer,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// «Твой прогресс»: the blue card on top (design pack) with the month's
/// arrows (or the month goal), «Мой прогресс» and «Начать тренировку».
class _ProgressHero extends ConsumerWidget {
  const _ProgressHero({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final on = scheme.onPrimary;
    final text = theme.textTheme.apply(bodyColor: on, displayColor: on);
    final p = ref.watch(trainingProgressProvider).value;
    final goal = p?.monthGoal;
    final onBlue = ButtonStyle(
      foregroundColor: WidgetStatePropertyAll(on),
      side: WidgetStatePropertyAll(BorderSide(color: on)),
      overlayColor: WidgetStatePropertyAll(scheme.primaryContainer),
    );
    return Container(
      padding: const EdgeInsets.all(NysanaSpacing.lg + NysanaSpacing.xs),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(NysanaRadii.xl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(l10n.trainingYourProgress, style: text.titleMedium),
              ),
              ExcludeSemantics(child: Icon(Icons.trending_up, color: on)),
            ],
          ),
          const SizedBox(height: NysanaSpacing.sm),
          // Number left, «Мой прогресс» right; on a narrow phone or with
          // large text the button wraps under the number.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: NysanaSpacing.sm,
            runSpacing: NysanaSpacing.md,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (p != null)
                    Text(
                      goal == null
                          ? l10n.trainingArrows(p.monthArrows)
                          : l10n.trainingProgressGoalOf(p.monthArrows, goal),
                      style: text.headlineLarge?.copyWith(
                        fontSize: 34,
                        height: 41 / 34,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  Text(l10n.trainingThisMonth, style: text.bodyMedium),
                ],
              ),
              OutlinedButton.icon(
                key: const ValueKey('training-progress'),
                style: onBlue,
                onPressed: () => context.go('/training/progress'),
                icon: const Icon(Icons.chevron_right),
                label: Text(l10n.trainingProgress),
              ),
            ],
          ),
          if (p?.goalShare case final share?) ...[
            const SizedBox(height: NysanaSpacing.md),
            NysanaMeter(
              value: share,
              onHero: true,
              semanticsLabel: l10n.trainingProgress,
            ),
          ],
          const SizedBox(height: NysanaSpacing.lg),
          OutlinedButton.icon(
            key: const ValueKey('training-start'),
            style: onBlue,
            onPressed: onStart,
            icon: const Icon(Icons.add),
            label: Text(l10n.trainingStart),
          ),
        ],
      ),
    );
  }
}

/// The sections of Training as a two-column grid of tiles (design pack):
/// ritual, drills, journal, club, gear and, while there are any, lessons.
class _EntryGrid extends ConsumerWidget {
  const _EntryGrid();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final routine = ref.watch(trainingRoutineProvider).value;
    final news = ref.watch(clubsWithNewsProvider).value ?? const {};
    final lessons = ref.watch(lessonsProvider).value ?? const [];
    final tiles = [
      _Tile(
        key: const ValueKey('training-routine'),
        icon: Icons.checklist,
        title: l10n.trainingRoutine,
        hint: routine == null
            ? l10n.trainingRoutineHint
            : [for (final s in routine.steps) s.title].join(' · '),
        onTap: () => context.go('/training/routine'),
      ),
      _Tile(
        key: const ValueKey('training-drills'),
        icon: Icons.psychology_outlined,
        title: l10n.trainingDrills,
        hint: l10n.trainingDrillsHint,
        onTap: () => context.go('/training/drills'),
      ),
      _Tile(
        key: const ValueKey('training-journal'),
        icon: Icons.menu_book_outlined,
        title: l10n.trainingJournal,
        hint: l10n.trainingJournalHint,
        onTap: () => context.go('/training/journal'),
      ),
      _Tile(
        key: const ValueKey('training-club'),
        icon: Icons.groups_outlined,
        title: l10n.clubMine,
        hint: l10n.clubMineHint,
        badge: news.isEmpty
            ? null
            : const NewsDot(key: ValueKey('training-club-news')),
        onTap: () => context.go('/training/club'),
      ),
      _Tile(
        key: const ValueKey('training-gear'),
        icon: Icons.architecture,
        title: l10n.gearTitle,
        hint: l10n.gearEntryHint,
        onTap: () => context.go('/training/gear'),
      ),
      if (lessons.isNotEmpty)
        _Tile(
          key: const ValueKey('training-lessons'),
          icon: Icons.ondemand_video_outlined,
          title: l10n.lessonsTitle,
          hint: l10n.lessonsHint,
          onTap: () => context.push('/lessons'),
        ),
    ];
    return Column(
      children: [
        for (var i = 0; i < tiles.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: NysanaSpacing.sm),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tiles[i]),
                  const SizedBox(width: NysanaSpacing.sm),
                  Expanded(
                    child: i + 1 < tiles.length
                        ? tiles[i + 1]
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: NysanaSpacing.sm),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    required this.hint,
    required this.onTap,
    this.badge,
    super.key,
  });

  final IconData icon;
  final String title;
  final String hint;
  final VoidCallback onTap;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return NysanaCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [NysanaIconTile(icon, size: 40), const Spacer(), ?badge],
          ),
          const SizedBox(height: NysanaSpacing.md),
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: NysanaSpacing.xxs),
          Text(
            hint,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// «Не отправлено: N» while something waits for the network.
class _SyncLine extends ConsumerWidget {
  const _SyncLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final s = ref.watch(trainingSyncStateProvider).value;
    if (s == null || s.pending == 0) return const SizedBox.shrink();
    final text = s.needsLogin
        ? l10n.trainingSyncLogin
        : s.rejected > 0
        ? l10n.trainingSyncRejected
        : l10n.trainingSyncPending;
    final colors = NysanaColors.of(context);
    final c = s.rejected > 0 || s.needsLogin ? colors.error : colors.warning;
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: DecoratedBox(
        key: const ValueKey('training-sync'),
        decoration: BoxDecoration(
          color: c.container,
          borderRadius: BorderRadius.circular(NysanaRadii.md),
        ),
        child: Padding(
          padding: const EdgeInsets.all(NysanaSpacing.md),
          child: Row(
            children: [
              Icon(Icons.cloud_upload_outlined, color: c.onContainer),
              const SizedBox(width: NysanaSpacing.md),
              Expanded(
                child: Text(
                  text,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: c.onContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
