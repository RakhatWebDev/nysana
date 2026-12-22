import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_competitions/nysana_competitions.dart' show BeatenRecord;
import 'package:nysana_competitions/nysana_competitions.dart' as competitions;
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/club_calendar.dart';
import '../../shared/lessons.dart' show lessonsProvider;
import '../../shared/open_round.dart';
import '../../shared/training_diary.dart';
import '../../shared/journey_entry.dart';
import '../../shared/training_names.dart';
import '../../shared/weekly_summary.dart'
    show recordBeatenText, weekPercentText, weekRecordsBeatenProvider;

/// Home (`/`), where every visit starts (pilot prep part 2): what to do now
/// and how the week went.
///
/// * A guest: what the app is and «Войти».
/// * Signed in without a profile: «Найди себя» first, as on Profile.
/// * The next club training, for members of a club with a schedule.
/// * No training yet: «Записать первую тренировку» and «Вступить в клуб».
/// * With trainings: «Эта неделя» (arrows, hit % per target and distance
///   against last week; a tap opens «Мой прогресс»), «Начать тренировку»,
///   «Повторить прошлую» and, for club members, «Общая доска».
///
/// Training stays as it is: Home only starts things there.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final session = ref.watch(sessionProvider).value;
    final Widget body = switch (session) {
      SignedInSession(:final profile) => _SignedInHome(profile: profile),
      SessionRestoring() ||
      null => const Center(child: CircularProgressIndicator()),
      _ => SingleChildScrollView(
        // Scrolls under the glass bottom bar: end clear of it.
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EmptyState(
              icon: Icons.track_changes,
              title: l10n.homeTagline,
              message: l10n.homeGuestHint,
              actionLabel: l10n.profileSignIn,
              onAction: () => context.push('/sign-in'),
              primaryAction: true,
            ),
            const Padding(
              padding: EdgeInsets.all(NysanaSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _HomeLiveEntry(),
                  SizedBox(height: NysanaSpacing.md),
                  _LessonsCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    };
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const NysanaBrandMark(),
            const SizedBox(width: NysanaSpacing.sm),
            Text(l10n.appTitle),
          ],
        ),
      ),
      body: body,
    );
  }
}

class _SignedInHome extends ConsumerWidget {
  const _SignedInHome({required this.profile});

  final ProfileState profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final sessions = ref.watch(trainingSessionsProvider).value;
    final plan = ref.watch(trainingLastPlanProvider).value ?? const [];
    final week = ref.watch(weekSummaryProvider).value;
    final beaten = ref.watch(weekRecordsBeatenProvider).value ?? const [];
    final clubs = [
      for (final c in ref.watch(myClubsProvider).value ?? const <ClubSummary>[])
        if (c.status == MemberStatus.active) c,
    ];
    final next = ref.watch(nextClubSessionProvider);
    final active = [
      for (final s in sessions ?? const <TrainingSessionSummary>[])
        if (s.session.active) s,
    ];
    final name = _givenName(profile, l10n.localeName);

    // A short page: built whole (not a lazy list), so everything on it is
    // in the tree for screen readers and tests.
    return SingleChildScrollView(
      // Scrolls under the glass bottom bar: end clear of it.
      padding: const EdgeInsets.all(NysanaSpacing.lg).copyWith(
        bottom: NysanaSpacing.lg + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (name != null) ...[
            _Greeting(name: name),
            const SizedBox(height: NysanaSpacing.lg),
          ],
          if (profile case ProfileNone(:final pendingClaim)) ...[
            _FindSelfCard(pending: pendingClaim != null),
            const SizedBox(height: NysanaSpacing.md),
          ],
          if (sessions != null && sessions.isNotEmpty && week != null) ...[
            _WeekCard(week: week, beaten: beaten),
            const SizedBox(height: NysanaSpacing.lg),
          ],
          for (final s in active) ...[
            NysanaCard(
              key: ValueKey('home-active-${s.session.id}'),
              onTap: () => context.go('/training/s/${s.session.id}'),
              child: Row(
                children: [
                  const Icon(Icons.play_circle_outline),
                  const SizedBox(width: NysanaSpacing.md),
                  Expanded(
                    child: Text(
                      '${l10n.trainingActive} · '
                      '${l10n.trainingArrows(s.arrows)}',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  Text(l10n.trainingContinue),
                ],
              ),
            ),
            const SizedBox(height: NysanaSpacing.md),
          ],
          if (sessions == null)
            const Padding(
              padding: EdgeInsets.all(NysanaSpacing.xl),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (sessions.isEmpty) ...[
            _ActionCard(
              key: const ValueKey('home-first-training'),
              icon: Icons.add_circle_outline,
              title: l10n.homeFirstTraining,
              hint: l10n.homeFirstTrainingHint,
              onTap: () => context.go('/training?start=new'),
            ),
            if (clubs.isEmpty) ...[
              const SizedBox(height: NysanaSpacing.md),
              _ActionCard(
                key: const ValueKey('home-join-club'),
                icon: Icons.qr_code_scanner,
                title: l10n.homeJoinClub,
                hint: l10n.homeJoinClubHint,
                onTap: () => context.go('/training/club'),
              ),
            ],
          ] else ...[
            if (active.isEmpty)
              NysanaButton(
                key: const ValueKey('home-start'),
                label: l10n.trainingStart,
                icon: Icons.add,
                expanded: true,
                onPressed: () => context.go('/training?start=new'),
              ),
          ],
          // «Повторить прошлую» and «Общая доска» share a row (design pack).
          if (_secondary(context, l10n, sessions, active, plan, clubs)
              case final buttons when buttons.isNotEmpty) ...[
            const SizedBox(height: NysanaSpacing.sm),
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 360 ||
                    MediaQuery.textScalerOf(context).scale(14) > 19) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, b) in buttons.indexed) ...[
                        if (i > 0) const SizedBox(height: NysanaSpacing.sm),
                        b,
                      ],
                    ],
                  );
                }
                return Row(
                  children: [
                    for (final (i, b) in buttons.indexed) ...[
                      if (i > 0) const SizedBox(width: NysanaSpacing.sm),
                      Expanded(child: b),
                    ],
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: NysanaSpacing.xl),
          const JourneyEntry(key: ValueKey('home-journey')),
          const SizedBox(height: NysanaSpacing.md),
          if (next != null) ...[
            _NextClubCard(item: next),
            const SizedBox(height: NysanaSpacing.md),
          ],
          if (clubs.isNotEmpty) const _OpenRoundCard(),
          const _HomeLiveEntry(),
        ],
      ),
    );
  }

  List<Widget> _secondary(
    BuildContext context,
    NysanaAppLocalizations l10n,
    List<TrainingSessionSummary>? sessions,
    List<TrainingSessionSummary> active,
    List<Object?> plan,
    List<ClubSummary> clubs,
  ) => [
    if (sessions != null &&
        sessions.isNotEmpty &&
        active.isEmpty &&
        plan.isNotEmpty)
      NysanaButton(
        key: const ValueKey('home-repeat'),
        label: l10n.homeRepeatLast,
        icon: Icons.replay,
        expanded: true,
        variant: NysanaButtonVariant.secondary,
        onPressed: () => context.go('/training?start=repeat'),
      ),
    if (clubs.isNotEmpty && sessions != null)
      NysanaButton(
        key: const ValueKey('home-board'),
        label: l10n.boardTitle,
        icon: Icons.grid_view,
        expanded: true,
        variant: NysanaButtonVariant.secondary,
        // One club: straight to a new board; several: choose the club.
        onPressed: () => context.go(
          clubs.length == 1
              ? '/training/club/${clubs.single.id}/board'
              : '/training/club',
        ),
      ),
  ];
}

/// Entry to the spectator hub, with the current tournament preview when available.
class _HomeLiveEntry extends ConsumerWidget {
  const _HomeLiveEntry();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(competitions.publicTournamentsProvider);
    final list = state.isLoading || state.hasError ? null : state.value;
    final live = (list ?? const <competitions.TournamentSummary>[])
        .where((t) => t.isLive)
        .firstOrNull;
    final c = competitions.NysanaCompetitionsLocalizations.of(context);
    return NysanaFeatureCard(
      key: const ValueKey('home-live-arena'),
      icon: Icons.sensors,
      title: 'Live Arena',
      subtitle:
          live?.name.resolve(competitions.languageOf(context)) ??
          NysanaAppLocalizations.of(context).arenaSubtitle,
      trailing: live == null
          ? null
          : StatusChip(
              label: c.competitionsStatusLive,
              kind: StatusKind.error,
              icon: Icons.circle,
            ),
      onTap: () => context.push('/arena'),
    );
  }
}

/// The date, «Сәлем, имя!» and the initial tile that opens Profile.
class _Greeting extends ConsumerWidget {
  const _Greeting({required this.name});

  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = ref.watch(clockProvider)();
    final date = DateFormat.MMMMEEEEd(l10n.localeName).format(now);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                date.isEmpty ? date : date[0].toUpperCase() + date.substring(1),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Text(l10n.homeHello(name), style: theme.textTheme.headlineMedium),
            ],
          ),
        ),
        Semantics(
          button: true,
          label: l10n.homeAvatarHint,
          excludeSemantics: true,
          child: Material(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(NysanaRadii.md),
            child: InkWell(
              borderRadius: BorderRadius.circular(NysanaRadii.md),
              onTap: () => context.go('/me'),
              child: SizedBox.square(
                dimension: NysanaSizes.minTouchTarget,
                child: Center(
                  child: Text(
                    name.characters.first.toUpperCase(),
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The given name in the app's language, or `null` without a profile.
String? _givenName(ProfileState profile, String languageCode) {
  if (profile case ProfileLoaded(:final profile)) {
    final names = profile.names;
    final form =
        switch (languageCode) {
          'kk' => names.kk,
          'ru' => names.ru,
          _ => null,
        } ??
        names.base;
    final given = form.givenName.trim();
    return given.isEmpty ? null : given;
  }
  return null;
}

class _FindSelfCard extends StatelessWidget {
  const _FindSelfCard({required this.pending});

  final bool pending;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return pending
        ? _ActionCard(
            key: const ValueKey('home-claim-pending'),
            icon: Icons.hourglass_top,
            title: l10n.profileClaimPending,
          )
        : _ActionCard(
            key: const ValueKey('home-find-self'),
            icon: Icons.person_search_outlined,
            title: l10n.profileFindSelf,
            hint: l10n.profileNoneInvite,
            onTap: () => context.push('/me/find'),
          );
  }
}

/// «Уроки»: video lessons, for a guest too; hidden while there are none.
class _LessonsCard extends ConsumerWidget {
  const _LessonsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final lessons = ref.watch(lessonsProvider).value ?? const [];
    if (lessons.isEmpty) return const SizedBox.shrink();
    return _ActionCard(
      key: const ValueKey('home-lessons'),
      icon: Icons.ondemand_video_outlined,
      title: l10n.lessonsTitle,
      hint: l10n.lessonsHint,
      onTap: () => context.push('/lessons'),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    this.hint,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) =>
      NysanaFeatureCard(icon: icon, title: title, subtitle: hint, onTap: onTap);
}

/// «Сегодня 19:00 · тренировка клуба «Алтын жебе»» or a club event
/// («Завтра 10:00 · Кубок клуба»); a tap opens the club or the event.
/// «Открытый тур недели» for club members: days left, whether the club has
/// shot, my result and place. Hidden while the server cannot be reached.
class _OpenRoundCard extends ConsumerWidget {
  const _OpenRoundCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final week = ref.watch(openRoundWeekProvider(null)).value;
    if (week == null) return const SizedBox.shrink();
    final now = ref.watch(clockProvider)();
    return Padding(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: _ActionCard(
        key: const ValueKey('home-open-round'),
        icon: Icons.flag_circle_outlined,
        title: l10n.openRoundWeekTitle,
        hint: [
          l10n.openRoundDaysLeft(openRoundDaysLeft(week.endsAt, now)),
          openRoundMineText(l10n, week.mine) ??
              (week.clubShot
                  ? l10n.openRoundClubShot
                  : l10n.openRoundClubNotYet),
        ].join(' · '),
        onTap: () => context.go('/training/open-round'),
      ),
    );
  }
}

class _NextClubCard extends ConsumerWidget {
  const _NextClubCard({required this.item});

  final UpcomingClubItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final now = ref.watch(clockProvider)();
    final locale = l10n.localeName;
    final time = DateFormat.Hm(locale).format(item.start);
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(item.start.year, item.start.month, item.start.day);
    final days = DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    final event = item.kind == ClubItemKind.event;
    final on = '${DateFormat.MMMEd(locale).format(item.start)}, $time';
    final title = event
        ? switch (days) {
            0 => l10n.homeEventToday(time, item.title),
            1 => l10n.homeEventTomorrow(time, item.title),
            _ => l10n.homeEventOn(on, item.title),
          }
        : switch (days) {
            0 => l10n.homeClubToday(time, item.clubName),
            1 => l10n.homeClubTomorrow(time, item.clubName),
            _ => l10n.homeClubOn(on, item.clubName),
          };
    return _ActionCard(
      key: const ValueKey('home-next-club'),
      icon: event ? Icons.emoji_events_outlined : Icons.event_outlined,
      title: title,
      hint: [
        if (event) item.clubName,
        item.place,
        item.note,
      ].where((s) => s.isNotEmpty).join(' · '),
      onTap: () => context.go(item.path),
    );
  }
}

/// «Эта неделя»: arrows and trainings, hit % per target and distance
/// against last week, a match or club competition line. Opens «Мой
/// прогресс».
class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.week, this.beaten = const []});

  final WeekSummary week;

  /// Records of the person beaten this week by someone else.
  final List<BeatenRecord> beaten;

  /// Lines shown on the card; the rest is in «Мой прогресс».
  static const maxLines = 3;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    const on = NysanaBrand.heroInk;
    final text = theme.textTheme.apply(bodyColor: on, displayColor: on);
    final lines = [
      for (final l in week.lines.take(maxLines))
        if (l.current.percent != null) l,
    ];
    final top = lines.firstOrNull;
    final metric = text.headlineLarge?.copyWith(
      fontSize: 34,
      height: 41 / 34,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // Use the existing diary summary; never synthesize a chart or hit map.
    return NysanaHeroCard(
      key: const ValueKey('home-week'),
      onTap: () => context.go('/training/progress'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(l10n.homeWeek, style: text.titleMedium)),
              const Icon(Icons.trending_up, color: on),
            ],
          ),
          const SizedBox(height: NysanaSpacing.md),
          if (week.isEmpty)
            Text(l10n.homeWeekEmpty, style: text.bodyLarge)
          else ...[
            if (top case final t?) ...[
              Text(progressTitle(l10n, t.key), style: text.bodyMedium),
              const SizedBox(height: NysanaSpacing.xs),
              Text('${t.current.percent!.round()}%', style: metric),
              Text(
                '${l10n.trainingHitsCount(t.current.hits)} / '
                '${l10n.trainingArrows(t.current.arrows)}',
                style: text.bodyMedium,
              ),
              const SizedBox(height: NysanaSpacing.sm),
              NysanaMeter(
                key: const ValueKey('home-week-hit-rate'),
                value: t.current.percent! / 100,
                onHero: true,
                semanticsLabel: progressTitle(l10n, t.key),
              ),
              const SizedBox(height: NysanaSpacing.lg),
            ],
            Text(l10n.trainingArrows(week.arrows), style: text.titleLarge),
            Text(
              l10n.trainingSessionsCount(week.sessions),
              style: text.bodyMedium,
            ),
            if (week.previousArrows > 0)
              Text(
                l10n.homeWeekLastWeek(l10n.trainingArrows(week.previousArrows)),
                style: text.bodySmall,
              ),
          ],
          if (top?.delta case final d?) ...[
            const SizedBox(height: NysanaSpacing.md),
            _DeltaChip(delta: d),
          ],
          for (final l in lines.skip(1))
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.sm),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      progressTitle(l10n, l.key),
                      style: text.bodyMedium,
                    ),
                  ),
                  Text(weekPercentText(l), style: text.titleSmall),
                ],
              ),
            ),
          if (week.matches > 0)
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.sm),
              child: Text(
                l10n.homeWeekMatches(week.matchWins, week.matchLosses),
                style: text.bodyMedium,
              ),
            ),
          for (final club in week.clubComps.take(1))
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.sm),
              child: Text(l10n.homeWeekClubComp(club), style: text.bodyMedium),
            ),
          for (final b in beaten.take(2))
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.emoji_events_outlined,
                    size: NysanaSizes.iconMd,
                    color: on,
                  ),
                  const SizedBox(width: NysanaSpacing.xs),
                  Expanded(
                    child: Text(
                      recordBeatenText(l10n, b),
                      style: text.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: NysanaSpacing.lg),
          // Looks like a button; the whole card is the tap target, so
          // it is not a second one for screen readers.
          ExcludeSemantics(
            child: Container(
              constraints: const BoxConstraints(
                minHeight: NysanaSizes.buttonHeight,
              ),
              padding: const EdgeInsets.all(NysanaSpacing.sm),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(NysanaRadii.md),
                border: Border.all(color: on),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(l10n.trainingProgress, style: text.labelLarge),
                  ),
                  const SizedBox(width: NysanaSpacing.xs),
                  Icon(Icons.chevron_right, color: on),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// «+10 п.п. к прошлой неделе»: the change of the top line's hit %.
class _DeltaChip extends StatelessWidget {
  const _DeltaChip({required this.delta});

  final int delta;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = NysanaColors.of(context);
    final tone = delta < 0 ? colors.warning : colors.success;
    final sign = switch (delta) {
      > 0 => '+$delta',
      < 0 => '\u2212${-delta}',
      _ => '0',
    };
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: NysanaSpacing.sm,
            vertical: NysanaSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: tone.container,
            borderRadius: BorderRadius.circular(NysanaRadii.sm),
          ),
          child: Text(
            l10n.homeWeekDelta(sign),
            style: theme.textTheme.labelLarge?.copyWith(
              color: tone.onContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: NysanaSpacing.sm),
        Expanded(
          child: Text(
            l10n.homeWeekDeltaHint,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: NysanaBrand.heroMuted,
            ),
          ),
        ),
      ],
    );
  }
}
