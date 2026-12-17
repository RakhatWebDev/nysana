import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_competitions/nysana_competitions.dart' show BeatenRecord;
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/club_calendar.dart';
import '../../shared/lessons.dart' show lessonsProvider;
import '../../shared/open_round.dart';
import '../../shared/training_diary.dart';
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
      _ => Column(
        children: [
          Expanded(
            child: EmptyState(
              icon: Icons.home_outlined,
              title: l10n.homeTagline,
              actionLabel: l10n.profileSignIn,
              onAction: () => context.push('/sign-in'),
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(NysanaSpacing.lg),
            child: _LessonsCard(),
          ),
        ],
      ),
    };
    return Scaffold(
      appBar: AppBar(title: Text(l10n.appTitle)),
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

    return ListView(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      children: [
        if (name != null) ...[
          Text(l10n.homeHello(name), style: theme.textTheme.headlineSmall),
          const SizedBox(height: NysanaSpacing.lg),
        ],
        if (profile case ProfileNone(:final pendingClaim)) ...[
          _FindSelfCard(pending: pendingClaim != null),
          const SizedBox(height: NysanaSpacing.md),
        ],
        if (next != null) ...[
          _NextClubCard(item: next),
          const SizedBox(height: NysanaSpacing.md),
        ],
        if (clubs.isNotEmpty) const _OpenRoundCard(),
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
          if (week != null) _WeekCard(week: week, beaten: beaten),
          const SizedBox(height: NysanaSpacing.lg),
          if (active.isEmpty) ...[
            NysanaButton(
              key: const ValueKey('home-start'),
              label: l10n.trainingStart,
              icon: Icons.add,
              expanded: true,
              onPressed: () => context.go('/training?start=new'),
            ),
            if (plan.isNotEmpty) ...[
              const SizedBox(height: NysanaSpacing.sm),
              NysanaButton(
                key: const ValueKey('home-repeat'),
                label: l10n.homeRepeatLast,
                icon: Icons.replay,
                expanded: true,
                variant: NysanaButtonVariant.secondary,
                onPressed: () => context.go('/training?start=repeat'),
              ),
            ],
          ],
        ],
        if (clubs.isNotEmpty && sessions != null) ...[
          const SizedBox(height: NysanaSpacing.sm),
          NysanaButton(
            key: const ValueKey('home-board'),
            label: l10n.boardTitle,
            icon: Icons.grid_on_outlined,
            expanded: true,
            variant: NysanaButtonVariant.secondary,
            // One club: straight to a new board; several: choose the club.
            onPressed: () => context.go(
              clubs.length == 1
                  ? '/training/club/${clubs.single.id}/board'
                  : '/training/club',
            ),
          ),
        ],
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return NysanaCard(
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon),
          const SizedBox(width: NysanaSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                if (hint case final h?)
                  Text(h, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          if (onTap != null) const Icon(Icons.chevron_right),
        ],
      ),
    );
  }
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
    final lines = [
      for (final l in week.lines.take(maxLines))
        if (l.current.percent != null) l,
    ];
    return NysanaCard(
      key: const ValueKey('home-week'),
      onTap: () => context.go('/training/progress'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(l10n.homeWeek, style: theme.textTheme.titleMedium),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
          const SizedBox(height: NysanaSpacing.xs),
          if (week.isEmpty)
            Text(l10n.homeWeekEmpty, style: theme.textTheme.bodyMedium)
          else
            Text(
              l10n.trainingArrows(week.arrows),
              style: theme.textTheme.headlineSmall,
            ),
          if (week.previousArrows > 0)
            Text(
              l10n.homeWeekLastWeek(l10n.trainingArrows(week.previousArrows)),
              style: theme.textTheme.bodySmall,
            ),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.xs),
              child: Row(
                children: [
                  Expanded(child: Text(progressTitle(l10n, l.key))),
                  Text(weekPercentText(l), style: theme.textTheme.titleSmall),
                ],
              ),
            ),
          if (week.matches > 0)
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.xs),
              child: Text(
                l10n.homeWeekMatches(week.matchWins, week.matchLosses),
              ),
            ),
          for (final club in week.clubComps.take(1))
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.xs),
              child: Text(l10n.homeWeekClubComp(club)),
            ),
          for (final b in beaten.take(2))
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.emoji_events_outlined, size: 18),
                  const SizedBox(width: NysanaSpacing.xs),
                  Expanded(child: Text(recordBeatenText(l10n, b))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
