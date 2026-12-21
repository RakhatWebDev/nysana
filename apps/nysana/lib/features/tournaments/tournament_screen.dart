import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_ui/nysana_ui.dart';

import 'live_refresh.dart';
import 'own_entries.dart';
import 'tournaments_screen.dart' show TournamentStatusChip;

/// A tournament (`/tournaments/:slug`): its programmes, each with the
/// qualification table, the bracket and the final places; for a signed-in
/// participant a «Вы участвуете» card leading to their own screen. While
/// the tournament is live the page reads its results again every 30 s.
class TournamentScreen extends ConsumerStatefulWidget {
  const TournamentScreen({super.key, required this.slug});

  final String slug;

  @override
  ConsumerState<TournamentScreen> createState() => _TournamentScreenState();
}

class _TournamentScreenState extends ConsumerState<TournamentScreen>
    with LiveRefresh {
  @override
  String get slug => widget.slug;

  String? _program;

  @override
  Widget build(BuildContext context) {
    final c = NysanaCompetitionsLocalizations.of(context);
    final async = ref.watch(tournamentDataProvider(slug));
    final data = async.value;
    keepFresh(data);

    if (data == null) {
      return Scaffold(
        appBar: AppBar(),
        body: async.hasError
            ? Padding(
                padding: const EdgeInsets.all(NysanaSpacing.lg),
                child: ErrorBanner(
                  onRetry: () => ref.invalidate(tournamentDataProvider(slug)),
                ),
              )
            : async.isLoading
            ? const Center(child: CircularProgressIndicator())
            : EmptyState(icon: Icons.search_off, title: c.competitionsNotFound),
      );
    }

    final lang = languageOf(context);
    final own = ownEntryIdsIn(ref, data.tournament.id);
    // The «рекордсмен» badge: extra, a failed read shows none.
    final recordHolders = {
      for (final h
          in ref
                  .watch(tournamentRecordHoldersProvider(data.tournament.id))
                  .value ??
              const <RecordHolderEntry>[])
        h.entryId,
    };
    final my = buildMyTournament(data, own);
    final programs = data.programs;
    final selected =
        programs.any((p) => p.competitionId == _program) && _program != null
        ? _program!
        : (my.isNotEmpty
              ? my.first.program.competitionId
              : programs.isEmpty
              ? null
              : programs.first.competitionId);
    final view = selected == null ? null : buildProgramView(data, selected);
    final votes =
        ref.watch(matchVotesProvider(data.tournament.id)).value ??
        const <String, MatchVotes>{};
    // «Идёт на рекорд»: extra too, no records read — no line.
    final records = ref.watch(countryRecordsProvider).value;
    final paces = selected == null || records == null
        ? const <String, RecordPace>{}
        : recordPaces(data, selected, records);

    return Scaffold(
      appBar: AppBar(
        title: Text(data.tournament.name.resolve(lang)),
        actions: [
          IconButton(
            key: const ValueKey('open-spectator'),
            tooltip: 'Live Arena',
            onPressed: () => context.push('/arena/$slug'),
            icon: const Icon(Icons.sensors),
          ),
          IconButton(
            key: const ValueKey('open-predictors'),
            tooltip: c.competitionsPredictorsTitle,
            onPressed: () => context.go('/tournaments/$slug/predictors'),
            icon: const Icon(Icons.how_to_vote_outlined),
          ),
          IconButton(
            tooltip: MaterialLocalizations.of(
              context,
            ).refreshIndicatorSemanticLabel,
            onPressed: () {
              ref.invalidate(tournamentDataProvider(slug));
              ref.invalidate(matchVotesProvider(data.tournament.id));
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: DefaultTabController(
        key: ValueKey('tabs-$selected'),
        length: 3,
        initialIndex: view == null ? 0 : _initialTab(view),
        child: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverToBoxAdapter(
              child: _Header(
                data: data,
                refreshing: async.isLoading,
                failed: async.hasError,
                my: my,
                onOpenMe: () => context.go('/tournaments/$slug/me'),
                programs: programs,
                selected: selected,
                onSelect: (id) => setState(() => _program = id),
                view: view,
              ),
            ),
            if (view != null)
              SliverPersistentHeader(
                pinned: true,
                delegate: _TabBarDelegate(
                  TabBar(
                    tabs: view.isLeague
                        ? [
                            Tab(text: c.competitionsTabLeague),
                            Tab(text: c.competitionsTabTours),
                            Tab(text: c.competitionsTabResults),
                          ]
                        : [
                            Tab(text: c.competitionsTabQualification),
                            Tab(text: c.competitionsTabBracket),
                            Tab(text: c.competitionsTabResults),
                          ],
                  ),
                  Theme.of(context).colorScheme.surface,
                ),
              ),
          ],
          body: view == null
              ? const SizedBox.shrink()
              : TabBarView(
                  children: view.isLeague
                      ? [
                          LeagueTable(lines: view.league, own: own),
                          LeagueToursView(
                            key: ValueKey('tours-$selected'),
                            tours: view.tours,
                            entries: data.entries,
                            own: own,
                          ),
                          FinalPlacesList(places: view.places, own: own),
                        ]
                      : [
                          QualificationTable(
                            lines: view.qualification,
                            own: own,
                            recordHolders: recordHolders,
                            recordPaces: paces,
                          ),
                          BracketView(
                            key: ValueKey('bracket-$selected'),
                            rounds: view.bracket,
                            entries: data.entries,
                            own: own,
                            onOpenMatch: (m) =>
                                context.push('/match/$slug/${m.id}'),
                            votes: votes,
                          ),
                          FinalPlacesList(places: view.places, own: own),
                        ],
                ),
        ),
      ),
    );
  }

  /// Results when there are places, the bracket once it has started,
  /// else the qualification.
  int _initialTab(ProgramView v) {
    if (v.places.isNotEmpty) return 2;
    if (v.isLeague) return 0;
    if (v.eliminationStage?.isStarted ?? false) {
      final anyMatch = v.bracket.any(
        (r) => r.matches.any((m) => m.status != MatchStatus.pending),
      );
      if (anyMatch) return 1;
    }
    return 0;
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.data,
    required this.refreshing,
    required this.failed,
    required this.my,
    required this.onOpenMe,
    required this.programs,
    required this.selected,
    required this.onSelect,
    required this.view,
  });

  final TournamentData data;
  final bool refreshing;
  final bool failed;
  final List<MyProgram> my;
  final VoidCallback onOpenMe;
  final List<Program> programs;
  final String? selected;
  final ValueChanged<String> onSelect;
  final ProgramView? view;

  @override
  Widget build(BuildContext context) {
    final c = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final t = data.tournament;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        NysanaSpacing.lg,
        NysanaSpacing.sm,
        NysanaSpacing.lg,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NysanaHeroCard(
            padding: const EdgeInsets.all(NysanaSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: NysanaSpacing.md,
                  runSpacing: NysanaSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (t.isLive)
                      Text(
                        'Live Arena',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: NysanaBrand.heroInk,
                        ),
                      ),
                    TournamentStatusChip(status: t.status),
                  ],
                ),
                const SizedBox(height: NysanaSpacing.sm),
                Text(
                  [
                    formatDates(context, t.startsOn, t.endsOn),
                    if ((t.venue ?? '').isNotEmpty) t.venue!,
                  ].join(' · '),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: NysanaBrand.heroInk,
                  ),
                ),
                const SizedBox(height: NysanaSpacing.xs),
                Text(
                  [
                    c.competitionsUpdatedAt(
                      TimeOfDay.fromDateTime(data.loadedAt).format(context),
                    ),
                    if (t.isLive) c.competitionsAutoRefresh,
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: NysanaBrand.heroMuted,
                  ),
                ),
              ],
            ),
          ),
          if (refreshing)
            const Padding(
              padding: EdgeInsets.only(top: NysanaSpacing.xs),
              child: LinearProgressIndicator(),
            ),
          if (failed)
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.sm),
              child: Text(
                NysanaUiLocalizations.of(context).errorGeneric,
                style: muted,
              ),
            ),
          if (my.isNotEmpty) ...[
            const SizedBox(height: NysanaSpacing.md),
            NysanaCard(
              key: const ValueKey('me-banner'),
              onTap: onOpenMe,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      NysanaIconTile(Icons.person_pin),
                      const SizedBox(width: NysanaSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.competitionsMeBanner,
                              style: theme.textTheme.titleSmall,
                            ),
                            for (final p in my)
                              Text(
                                '${p.program.label(lang)}: ${standingText(c, p)}',
                                style: theme.textTheme.bodyMedium,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: onOpenMe,
                      child: Text(c.competitionsMeOpen),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (programs.length > 1) ...[
            const SizedBox(height: NysanaSpacing.md),
            Wrap(
              spacing: NysanaSpacing.sm,
              runSpacing: NysanaSpacing.sm,
              children: [
                for (final p in programs)
                  ChoiceChip(
                    key: ValueKey('program-${p.competitionId}'),
                    label: Text(p.label(lang)),
                    selected: p.competitionId == selected,
                    onSelected: (_) => onSelect(p.competitionId),
                  ),
              ],
            ),
          ],
          if (view != null) ...[
            const SizedBox(height: NysanaSpacing.sm),
            Text(
              [
                if (programs.length <= 1) view!.program.label(lang),
                if ((view!.program.distance ?? '').isNotEmpty)
                  c.competitionsDistance(view!.program.distance!),
                c.competitionsParticipants(view!.entryCount),
              ].join(' · '),
              style: muted,
            ),
          ],
          const SizedBox(height: NysanaSpacing.sm),
        ],
      ),
    );
  }
}

class _TabBarDelegate extends SliverPersistentHeaderDelegate {
  _TabBarDelegate(this.tabBar, this.background);

  final TabBar tabBar;
  final Color background;

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => ColoredBox(color: background, child: tabBar);

  @override
  bool shouldRebuild(_TabBarDelegate old) =>
      old.tabBar != tabBar || old.background != background;
}
