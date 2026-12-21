import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'live_refresh.dart';
import 'own_entries.dart';

/// Tournaments (`/tournaments`): public tournaments, the signed-in
/// athlete's own first, then live, coming up and past.
class TournamentsScreen extends ConsumerWidget {
  const TournamentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final c = NysanaCompetitionsLocalizations.of(context);
    final list = ref.watch(publicTournamentsProvider);
    final own = {
      for (final e in ref.watch(ownEntriesProvider).value ?? const <OwnEntry>[])
        e.tournamentId,
    };

    Widget body;
    if (list.hasError && !list.hasValue) {
      body = Padding(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: ErrorBanner(
          onRetry: () => ref.invalidate(publicTournamentsProvider),
        ),
      );
    } else if (!list.hasValue) {
      body = const Center(child: CircularProgressIndicator());
    } else if (list.value!.isEmpty) {
      body = EmptyState(
        icon: Icons.emoji_events_outlined,
        title: l10n.tournamentsEmpty,
      );
    } else {
      final all = list.value!;
      final mine = [
        for (final t in all)
          if (own.contains(t.id)) t,
      ];
      final rest = [
        for (final t in all)
          if (!own.contains(t.id)) t,
      ];
      final live = [
        for (final t in rest)
          if (t.status == TournamentStatus.running) t,
      ];
      final upcoming = [
        for (final t in rest)
          if (t.status == TournamentStatus.draft ||
              t.status == TournamentStatus.entriesOpen)
            t,
      ].reversed.toList(); // soonest first
      final past = [
        for (final t in rest)
          if (t.status == TournamentStatus.closed ||
              t.status == TournamentStatus.archived)
            t,
      ];
      body = RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(ownEntriesProvider);
          return ref.refresh(publicTournamentsProvider.future);
        },
        child: ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            for (final (title, items) in [
              (c.competitionsMine, mine),
              (c.competitionsLiveNow, live),
              (c.competitionsUpcoming, upcoming),
              (c.competitionsPast, past),
            ])
              if (items.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(
                    top: NysanaSpacing.sm,
                    bottom: NysanaSpacing.sm,
                  ),
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                for (final t in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
                    child: TournamentTile(
                      tournament: t,
                      isMine: own.contains(t.id),
                    ),
                  ),
              ],
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.shellTabTournaments),
        actions: [
          IconButton(
            key: const ValueKey('open-arena'),
            icon: const Icon(Icons.sensors),
            tooltip: 'Live Arena',
            onPressed: () => context.push('/arena'),
          ),
          IconButton(
            key: const ValueKey('open-league'),
            icon: const Icon(Icons.leaderboard_outlined),
            tooltip: l10n.shellTabLeague,
            onPressed: () => context.go('/league'),
          ),
          IconButton(
            key: const ValueKey('open-records'),
            icon: const Icon(Icons.emoji_events_outlined),
            tooltip: NysanaCompetitionsLocalizations.of(context).recordsTitle,
            onPressed: () => context.push('/records'),
          ),
        ],
      ),
      body: body,
    );
  }
}

/// A tournament in the list.
class TournamentTile extends StatelessWidget {
  const TournamentTile({
    super.key,
    required this.tournament,
    this.isMine = false,
  });

  final TournamentSummary tournament;
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final t = tournament;
    final title = t.name.resolve(lang);
    final subtitle = [
      formatDates(context, t.startsOn, t.endsOn),
      if ((t.venue ?? '').isNotEmpty) t.venue!,
    ].join(' · ');
    final open = () => context.go('/tournaments/${t.slug}');
    if (t.isLive) {
      final text = theme.textTheme.apply(
        bodyColor: NysanaBrand.heroInk,
        displayColor: NysanaBrand.heroInk,
      );
      return NysanaHeroCard(
        key: ValueKey('tournament-${t.slug}'),
        onTap: open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: NysanaSpacing.sm,
              runSpacing: NysanaSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Live Arena', style: text.titleSmall),
                TournamentStatusChip(status: t.status),
              ],
            ),
            const SizedBox(height: NysanaSpacing.md),
            Text(title, style: text.titleLarge),
            const SizedBox(height: NysanaSpacing.xs),
            Text(subtitle, style: text.bodyMedium),
          ],
        ),
      );
    }
    return NysanaFeatureCard(
      key: ValueKey('tournament-${t.slug}'),
      icon: Icons.emoji_events_outlined,
      title: title,
      subtitle: subtitle,
      trailing: TournamentStatusChip(status: t.status),
      showChevron: false,
      onTap: open,
    );
  }
}

/// «Идёт» / «Скоро» / «Завершён».
class TournamentStatusChip extends StatelessWidget {
  const TournamentStatusChip({super.key, required this.status});

  final TournamentStatus status;

  @override
  Widget build(BuildContext context) {
    final c = NysanaCompetitionsLocalizations.of(context);
    return switch (status) {
      TournamentStatus.running => StatusChip(
        label: c.competitionsStatusLive,
        kind: StatusKind.error,
        icon: Icons.circle,
      ),
      TournamentStatus.draft || TournamentStatus.entriesOpen => StatusChip(
        label: c.competitionsStatusUpcoming,
        kind: StatusKind.info,
      ),
      TournamentStatus.closed || TournamentStatus.archived => StatusChip(
        label: c.competitionsStatusFinished,
      ),
    };
  }
}
