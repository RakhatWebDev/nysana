import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/club_calendar.dart' show clubsWithNewsProvider;
import '../../shared/lessons.dart' show lessonsProvider;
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
      AsyncData(value: null) => EmptyState(
        icon: Icons.fitness_center_outlined,
        title: l10n.trainingGuest,
        actionLabel: l10n.profileSignIn,
        onAction: () => context.push('/sign-in'),
      ),
      AsyncData() => _Diary(start: start),
      AsyncError() => EmptyState(
        icon: Icons.error_outline,
        title: l10n.trainingLoadError,
        actionLabel: l10n.trainingRetry,
        onAction: () => ref.invalidate(trainingStoreProvider),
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
    return ListView(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      children: [
        const _SyncLine(),
        const CoachTasksEntry(),
        const _ProgressEntry(),
        const _RoutineEntry(),
        const _DrillsEntry(),
        const _JournalEntry(),
        const _ClubEntry(),
        const _GearEntry(),
        const _LessonsEntry(),
        for (final s in active) ...[
          NysanaCard(
            key: ValueKey('training-active-${s.session.id}'),
            onTap: () => context.go('/training/s/${s.session.id}'),
            child: Row(
              children: [
                const Icon(Icons.play_circle_outline),
                const SizedBox(width: NysanaSpacing.md),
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
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Text(l10n.trainingContinue),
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
            label:
                '${l10n.trainingRepeatLast}: '
                '${[for (final b in plan) setupTitle(l10n, b)].join(' → ')}',
            icon: Icons.replay,
            expanded: true,
            onPressed: () => _start(context, ref, setup: plan.first),
          ),
          const SizedBox(height: NysanaSpacing.sm),
        ],
        NysanaButton(
          key: const ValueKey('training-start'),
          label: l10n.trainingStart,
          icon: Icons.add,
          expanded: true,
          variant: plan.isEmpty && active.isEmpty
              ? NysanaButtonVariant.primary
              : NysanaButtonVariant.secondary,
          onPressed: () => _start(context, ref),
        ),
        const SizedBox(height: NysanaSpacing.xl),
        Text(l10n.trainingHistory, style: theme.textTheme.titleMedium),
        const SizedBox(height: NysanaSpacing.sm),
        if (past.isEmpty)
          Text(l10n.trainingNoHistory, style: theme.textTheme.bodyMedium)
        else
          for (final s in past) ...[
            _PastCard(summary: s),
            const SizedBox(height: NysanaSpacing.sm),
          ],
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

/// «Мой клуб» (T32): the roster, invites and club competitions; a dot when
/// a club has a new announcement or event (T39).
class _ClubEntry extends ConsumerWidget {
  const _ClubEntry();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final news = ref.watch(clubsWithNewsProvider).value ?? const {};
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: NysanaCard(
        key: const ValueKey('training-club'),
        onTap: () => context.go('/training/club'),
        child: Row(
          children: [
            const Icon(Icons.groups_outlined),
            const SizedBox(width: NysanaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.clubMine, style: theme.textTheme.titleMedium),
                  Text(l10n.clubMineHint, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            if (news.isNotEmpty)
              const NewsDot(key: ValueKey('training-club-news')),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

/// «Журнал»: trainings, matches and drills by day.
class _JournalEntry extends StatelessWidget {
  const _JournalEntry();

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: NysanaCard(
        key: const ValueKey('training-journal'),
        onTap: () => context.go('/training/journal'),
        child: Row(
          children: [
            const Icon(Icons.menu_book_outlined),
            const SizedBox(width: NysanaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.trainingJournal,
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    l10n.trainingJournalHint,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

/// «Моё снаряжение» (T26): bows and arrow sets.
class _GearEntry extends StatelessWidget {
  const _GearEntry();

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: NysanaCard(
        key: const ValueKey('training-gear'),
        onTap: () => context.go('/training/gear'),
        child: Row(
          children: [
            const Icon(Icons.architecture),
            const SizedBox(width: NysanaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.gearTitle, style: theme.textTheme.titleMedium),
                  Text(l10n.gearEntryHint, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

/// «Уроки»: video lessons; hidden while there are none.
class _LessonsEntry extends ConsumerWidget {
  const _LessonsEntry();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final lessons = ref.watch(lessonsProvider).value ?? const [];
    if (lessons.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: NysanaCard(
        key: const ValueKey('training-lessons'),
        onTap: () => context.push('/lessons'),
        child: Row(
          children: [
            const Icon(Icons.ondemand_video_outlined),
            const SizedBox(width: NysanaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.lessonsTitle, style: theme.textTheme.titleMedium),
                  Text(l10n.lessonsHint, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

/// «Упражнения»: the library of drills.
class _DrillsEntry extends StatelessWidget {
  const _DrillsEntry();

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: NysanaCard(
        key: const ValueKey('training-drills'),
        onTap: () => context.go('/training/drills'),
        child: Row(
          children: [
            const Icon(Icons.psychology_outlined),
            const SizedBox(width: NysanaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.trainingDrills, style: theme.textTheme.titleMedium),
                  Text(
                    l10n.trainingDrillsHint,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

/// «Мой ритуал»: the steps at a glance; opens the routine screen.
class _RoutineEntry extends ConsumerWidget {
  const _RoutineEntry();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final routine = ref.watch(trainingRoutineProvider).value;
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: NysanaCard(
        key: const ValueKey('training-routine'),
        onTap: () => context.go('/training/routine'),
        child: Row(
          children: [
            const Icon(Icons.self_improvement_outlined),
            const SizedBox(width: NysanaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.trainingRoutine,
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    routine == null
                        ? l10n.trainingRoutineHint
                        : [for (final s in routine.steps) s.title].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

/// «Мой прогресс» with the month at a glance; opens the progress screen.
class _ProgressEntry extends ConsumerWidget {
  const _ProgressEntry();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final p = ref.watch(trainingProgressProvider).value;
    final goal = p?.monthGoal;
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: NysanaCard(
        key: const ValueKey('training-progress'),
        onTap: () => context.go('/training/progress'),
        child: Row(
          children: [
            const Icon(Icons.insights_outlined),
            const SizedBox(width: NysanaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.trainingProgress,
                    style: theme.textTheme.titleMedium,
                  ),
                  if (p != null)
                    Text(
                      goal == null
                          ? l10n.trainingProgressMonthArrows(
                              l10n.trainingArrows(p.monthArrows),
                            )
                          : l10n.trainingProgressGoalOf(p.monthArrows, goal),
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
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
