import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_competitions/nysana_competitions.dart'
    show Trophy, TrophiesView, competitionsRepositoryProvider;
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../shared/visible_route.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../../../shared/club_calendar.dart' show clockProvider;
import '../../../shared/journey.dart';
import '../../../shared/journey_entry.dart' show journeyLevelName;

// One provider key per account ensures a previous user's official trophies
// cannot briefly appear while the current account's request is loading.
final _journeyTrophies = FutureProvider.autoDispose
    .family<List<Trophy>, String>((ref, owner) async {
      if (ref.watch(sessionProvider.select(journeyOwner)) != owner) {
        return const [];
      }
      return ref.watch(competitionsRepositoryProvider).trophies();
    });

/// Private progress and optional practice goals. No change to official
/// match scoring, rankings, trophies or club statistics.
class JourneyScreen extends ConsumerStatefulWidget {
  const JourneyScreen({super.key});

  @override
  ConsumerState<JourneyScreen> createState() => _JourneyScreenState();
}

class _JourneyScreenState extends ConsumerState<JourneyScreen>
    with WidgetsBindingObserver {
  Timer? _clock;
  DateTime? _day;

  void _checkDay() {
    if (!mounted) return;
    final day = journeyDay(ref.read(clockProvider)());
    if (_day != day) {
      _day = day;
      ref.invalidate(journeyProvider);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkDay());
    // Open across midnight: recompute only if the local calendar date changed.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && visibleForRefresh(context)) _checkDay();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkDay();
  }

  @override
  void dispose() {
    _clock?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = NysanaAppLocalizations.of(context);
    final session = ref.watch(sessionProvider);
    final state = ref.watch(journeyProvider);
    final owner = journeyOwner(session);
    final Widget body;
    if (session is AsyncData<Session> && session.value is GuestSession) {
      body = EmptyState(
        icon: Icons.military_tech_outlined,
        title: l.trainingGuest,
        actionLabel: l.profileSignIn,
        onAction: () => context.push('/sign-in'),
      );
    } else if (session.hasError || state.hasError) {
      body = ErrorBanner(
        onRetry: () {
          if (session.hasError) ref.invalidate(sessionProvider);
          ref.invalidate(journeyProvider);
        },
      );
    } else if (state case AsyncData(
      value: final snapshot?,
    ) when owner != null && snapshot.ownerId == owner) {
      final summary = snapshot.summary;
      body = RefreshIndicator(
        onRefresh: () async {
          try {
            ref.invalidate(journeyProvider);
            await ref.read(journeyProvider.future);
          } on Object {
            /* The provider's error is shown above. */
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            _LevelCard(summary: summary),
            const SizedBox(height: NysanaSpacing.md),
            _TodayCard(summary: summary),
            const SizedBox(height: NysanaSpacing.md),
            _WeeklyChallenge(summary: summary),
            const SizedBox(height: NysanaSpacing.md),
            _TargetsCard(summary: summary),
            const SizedBox(height: NysanaSpacing.md),
            _BadgesCard(summary: summary),
            const SizedBox(height: NysanaSpacing.lg),
            Text(
              l.journeyOfficialAwards,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            _OfficialTrophies(owner: snapshot.ownerId),
            const SizedBox(height: NysanaSpacing.sm),
            OutlinedButton.icon(
              icon: const Icon(Icons.insights_outlined),
              label: Text(l.trainingProgress),
              onPressed: () => context.go('/training/progress'),
            ),
          ],
        ),
      );
    } else {
      body = const Center(child: CircularProgressIndicator());
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.journeyTitle)),
      body: body,
    );
  }
}

class _LevelCard extends StatelessWidget {
  const _LevelCard({required this.summary});
  final JourneySummary summary;

  @override
  Widget build(BuildContext context) {
    final l = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final j = summary;
    final next = j.nextThreshold;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NysanaHeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.military_tech_outlined,
                    size: 36,
                    color: NysanaBrand.heroInk,
                  ),
                  const SizedBox(width: NysanaSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${l.journeyLevel} ${j.level + 1}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: NysanaBrand.heroMuted,
                          ),
                        ),
                        Text(
                          journeyLevelName(l, j.level),
                          key: const ValueKey('journey-level'),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            color: NysanaBrand.heroInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: NysanaSpacing.lg),
              Text(
                '${j.days} · ${l.journeyPracticeDays}',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: NysanaBrand.heroInk,
                ),
              ),
              const SizedBox(height: NysanaSpacing.sm),
              NysanaMeter(
                value: j.levelFraction,
                onHero: true,
                semanticsLabel: l.journeyLevels,
              ),
              const SizedBox(height: NysanaSpacing.sm),
              Text(
                next == null
                    ? l.journeyMaxLevel
                    : '${l.journeyNextLevel} · ${j.days}/$next',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: NysanaBrand.heroMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: NysanaSpacing.sm),
        Text(l.journeyLevelNote, style: theme.textTheme.bodySmall),
        ExpansionTile(
          title: Text(l.journeyLevels),
          children: [
            for (var i = 0; i < journeyThresholds.length; i++)
              ListTile(
                dense: true,
                leading: Icon(
                  j.level >= i
                      ? Icons.check_circle_outline
                      : Icons.lock_outline,
                ),
                title: Text('${i + 1}. ${journeyLevelName(l, i)}'),
                trailing: Text(
                  '${journeyThresholds[i]} · ${l.journeyPracticeDays}',
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.summary});
  final JourneySummary summary;

  @override
  Widget build(BuildContext context) {
    final l = NysanaAppLocalizations.of(context);
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.journeyToday, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: NysanaSpacing.sm),
          _Task(done: summary.todayPracticed, text: l.journeyTodayPractice),
          _Task(done: summary.todayReflected, text: l.journeyTodayReflect),
          const SizedBox(height: NysanaSpacing.sm),
          Text(l.journeyRestNote, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: NysanaSpacing.md),
          OutlinedButton.icon(
            key: const ValueKey('journey-open-training'),
            onPressed: () => context.go('/training'),
            icon: const Icon(Icons.track_changes),
            label: Text(l.shellTabTraining),
          ),
        ],
      ),
    );
  }
}

class _Task extends StatelessWidget {
  const _Task({required this.done, required this.text});
  final bool done;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.xs),
    child: Row(
      children: [
        Icon(
          done ? Icons.check_circle : Icons.radio_button_unchecked,
          color: done ? Theme.of(context).colorScheme.primary : null,
        ),
        const SizedBox(width: NysanaSpacing.sm),
        Expanded(child: Text(text)),
        if (done)
          Text(
            NysanaAppLocalizations.of(context).journeyDone,
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    ),
  );
}

class _WeeklyChallenge extends ConsumerStatefulWidget {
  const _WeeklyChallenge({required this.summary});
  final JourneySummary summary;

  @override
  ConsumerState<_WeeklyChallenge> createState() => _WeeklyChallengeState();
}

class _WeeklyChallengeState extends ConsumerState<_WeeklyChallenge> {
  bool _saving = false;

  Future<void> _set(int days) async {
    if (_saving) return;
    final l = NysanaAppLocalizations.of(context);
    setState(() => _saving = true);
    final ok = await ref.read(journeyGoalProvider.notifier).setDays(days);
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l.trainingSaveError)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final goal = ref.watch(journeyGoalProvider);
    final j = widget.summary;
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.journeyWeekly, style: theme.textTheme.titleMedium),
          const SizedBox(height: NysanaSpacing.sm),
          Text(l.journeyGoalHint, style: theme.textTheme.bodySmall),
          const SizedBox(height: NysanaSpacing.sm),
          Wrap(
            spacing: NysanaSpacing.sm,
            runSpacing: NysanaSpacing.xs,
            children: [
              for (final days in [0, 1, 2, 3])
                ChoiceChip(
                  key: ValueKey('journey-goal-$days'),
                  selected: goal == days,
                  label: Text(days == 0 ? l.journeyGoalOff : '$days'),
                  onSelected: _saving ? null : (_) => _set(days),
                ),
            ],
          ),
          const SizedBox(height: NysanaSpacing.md),
          Text(
            '${l.journeyThisWeek} · ${j.weekDays}${goal == 0 ? "" : " / $goal"}',
            key: const ValueKey('journey-week-progress'),
            style: theme.textTheme.titleSmall,
          ),
          if (goal > 0) ...[
            const SizedBox(height: NysanaSpacing.sm),
            NysanaMeter(
              value: j.weekDays / goal,
              semanticsLabel: l.journeyWeekly,
            ),
            if (j.weekDays >= goal) ...[
              const SizedBox(height: NysanaSpacing.sm),
              Text(l.journeyGoalReached),
            ],
          ],
          const Divider(height: NysanaSpacing.xl),
          Wrap(
            spacing: NysanaSpacing.lg,
            runSpacing: NysanaSpacing.sm,
            children: [
              _Metric(value: j.currentWeeks, label: l.journeyCurrentStreak),
              _Metric(value: j.longestWeeks, label: l.journeyBestStreak),
            ],
          ),
          const SizedBox(height: NysanaSpacing.sm),
          Text(l.journeyStreakHint, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label});
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('$value', style: Theme.of(context).textTheme.headlineMedium),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _TargetsCard extends StatelessWidget {
  const _TargetsCard({required this.summary});
  final JourneySummary summary;

  @override
  Widget build(BuildContext context) {
    final l = NysanaAppLocalizations.of(context);
    final j = summary;
    final labels = {
      'jamby': l.trainingDisciplineJamby,
      'qalqan': l.journeyQalqan,
      'puta': l.trainingDisciplinePuta,
      'orta_asia': l.trainingDisciplineOrtaAsia,
    };
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l.journeyTargets,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: NysanaSpacing.sm),
          Text(
            l.journeyTargetsHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: NysanaSpacing.md),
          for (final e in labels.entries)
            _Task(done: j.targets.contains(e.key), text: e.value),
          const SizedBox(height: NysanaSpacing.sm),
          NysanaMeter(
            value: j.coreTargets / journeyCoreTargets.length,
            semanticsLabel: l.journeyTargets,
          ),
          Text(
            '${j.coreTargets} / ${journeyCoreTargets.length} · ${l.journeyMainTargets}',
          ),
        ],
      ),
    );
  }
}

class _BadgesCard extends StatelessWidget {
  const _BadgesCard({required this.summary});
  final JourneySummary summary;

  @override
  Widget build(BuildContext context) {
    final l = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final j = summary;
    final titles = {
      JourneyBadge.firstDay: l.journeyBadgeFirst,
      JourneyBadge.fiveDays: l.journeyBadgeFive,
      JourneyBadge.fifteenDays: l.journeyBadgeFifteen,
      JourneyBadge.threeTargets: l.journeyBadgeTargets,
      JourneyBadge.threeWeeks: l.journeyBadgeWeeks,
      JourneyBadge.reflection: l.journeyBadgeReflection,
    };
    final subtitles = {
      JourneyBadge.firstDay: l.journeyBadgePractice,
      JourneyBadge.fiveDays: l.journeyBadgePractice,
      JourneyBadge.fifteenDays: l.journeyBadgePractice,
      JourneyBadge.threeTargets: l.journeyMainTargets,
      JourneyBadge.threeWeeks: l.journeyBadgeWeeksHint,
      JourneyBadge.reflection: l.journeyBadgeReflectionHint,
    };
    const icons = {
      JourneyBadge.firstDay: Icons.track_changes,
      JourneyBadge.fiveDays: Icons.event_available,
      JourneyBadge.fifteenDays: Icons.military_tech_outlined,
      JourneyBadge.threeTargets: Icons.adjust,
      JourneyBadge.threeWeeks: Icons.calendar_month_outlined,
      JourneyBadge.reflection: Icons.edit_note,
    };
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${l.journeyBadges} · ${j.badgesEarned}/${JourneyBadge.values.length}',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: NysanaSpacing.xs),
          Text(l.journeyBadgesNote, style: theme.textTheme.bodySmall),
          for (final badge in JourneyBadge.values)
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.md),
              child: Row(
                children: [
                  NysanaIconTile(
                    j.earned(badge) ? icons[badge]! : Icons.lock_outline,
                  ),
                  const SizedBox(width: NysanaSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titles[badge]!,
                          key: ValueKey('journey-badge-${badge.name}'),
                        ),
                        Text(
                          subtitles[badge]!,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: NysanaSpacing.sm),
                  if (j.earned(badge))
                    Icon(Icons.check_circle, color: theme.colorScheme.primary)
                  else
                    Text(
                      '${j.badgeProgress(badge)} / ${JourneySummary.badgeGoal(badge)}',
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _OfficialTrophies extends ConsumerWidget {
  const _OfficialTrophies({required this.owner});
  final String owner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = NysanaAppLocalizations.of(context);
    if (ref.watch(sessionProvider.select(journeyOwner)) != owner) {
      return const SizedBox.shrink();
    }
    final state = ref.watch(_journeyTrophies(owner));
    return switch (state) {
      AsyncData(:final value) => TrophiesView(
        trophies: value,
        onOpenTournament: (slug) => context.go('/tournaments/$slug'),
      ),
      AsyncError() => ErrorBanner(
        onRetry: () => ref.invalidate(_journeyTrophies(owner)),
      ),
      _ => Padding(
        padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.sm),
        child: Text(l.journeyOfficialLoading),
      ),
    };
  }
}
