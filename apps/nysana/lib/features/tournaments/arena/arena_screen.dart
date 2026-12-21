import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../shared/visible_route.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../../../shared/lessons.dart' show linkOpenerProvider;
import '../live_refresh.dart';
import '../tournaments_screen.dart' show TournamentStatusChip;
import 'arena_repository.dart';
import 'arena_view.dart';

/// Independent spectator hub, reachable without sign-in. Refresh only while
/// the route is visible; no polling in the persistent tab shell.
class ArenaScreen extends ConsumerStatefulWidget {
  const ArenaScreen({super.key});

  @override
  ConsumerState<ArenaScreen> createState() => _ArenaScreenState();
}

class _ArenaScreenState extends ConsumerState<ArenaScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(liveRefreshPeriod, (_) {
      if (mounted && visibleForRefresh(context)) {
        ref.invalidate(publicTournamentsProvider);
      }
    });
    // The previous tab's cached list may be old.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(publicTournamentsProvider);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = NysanaAppLocalizations.of(context);
    final c = NysanaCompetitionsLocalizations.of(context);
    final async = ref.watch(publicTournamentsProvider);
    final all = async.value ?? const <TournamentSummary>[];
    final live = all.where((t) => t.isLive).toList();
    final upcoming =
        all
            .where(
              (t) =>
                  t.status == TournamentStatus.draft ||
                  t.status == TournamentStatus.entriesOpen,
            )
            .toList()
          ..sort((a, b) => a.startsOn.compareTo(b.startsOn));
    final past = all
        .where(
          (t) =>
              t.status == TournamentStatus.closed ||
              t.status == TournamentStatus.archived,
        )
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Arena'),
        leading: context.canPop()
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.go('/tournaments'),
              ),
        actions: [
          IconButton(
            tooltip: MaterialLocalizations.of(
              context,
            ).refreshIndicatorSemanticLabel,
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(publicTournamentsProvider),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          try {
            ref.invalidate(publicTournamentsProvider);
            await ref.read(publicTournamentsProvider.future);
          } on Object {
            /* ErrorBanner displays the read failure. */
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            NysanaHeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.competitionsLiveNow,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: NysanaBrand.heroInk,
                    ),
                  ),
                  const SizedBox(height: NysanaSpacing.xs),
                  Text(
                    async.hasError || !async.hasValue ? '—' : '${live.length}',
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      color: NysanaBrand.heroInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(l.arenaSubtitle),
                ],
              ),
            ),
            const SizedBox(height: NysanaSpacing.md),
            if (async.isLoading) const LinearProgressIndicator(),
            if (async.hasError)
              ErrorBanner(
                onRetry: () => ref.invalidate(publicTournamentsProvider),
              ),
            if (async.hasValue && live.isEmpty && !async.hasError)
              EmptyState(icon: Icons.sensors_off, title: l.arenaNoLive),
            for (final (title, tournaments) in [
              (c.competitionsLiveNow, live),
              (c.competitionsUpcoming, upcoming),
              (c.competitionsPast, past),
            ])
              if (tournaments.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: NysanaSpacing.sm,
                  ),
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                for (final t in tournaments)
                  Padding(
                    padding: const EdgeInsets.only(bottom: NysanaSpacing.sm),
                    child: NysanaFeatureCard(
                      key: ValueKey('arena-${t.slug}'),
                      icon: t.isLive
                          ? Icons.sensors
                          : Icons.emoji_events_outlined,
                      title: t.name.resolve(languageOf(context)),
                      subtitle: formatDates(context, t.startsOn, t.endsOn),
                      trailing: TournamentStatusChip(status: t.status),
                      onTap: () => context.push('/arena/${t.slug}'),
                    ),
                  ),
              ],
            const SizedBox(height: NysanaSpacing.md),
            NysanaFeatureCard(
              icon: Icons.leaderboard_outlined,
              title: 'Club League',
              subtitle: l.arenaClubLink,
              onTap: () => context.go('/league'),
            ),
            const SizedBox(height: NysanaSpacing.sm),
            NysanaFeatureCard(
              icon: Icons.emoji_events_outlined,
              title: l.regionCupTitle,
              onTap: () => context.go('/training/open-round/cup'),
            ),
          ],
        ),
      ),
    );
  }
}

class ArenaTournamentScreen extends ConsumerStatefulWidget {
  const ArenaTournamentScreen({super.key, required this.slug});
  final String slug;

  @override
  ConsumerState<ArenaTournamentScreen> createState() => _ArenaTournamentState();
}

class _ArenaTournamentState extends ConsumerState<ArenaTournamentScreen> {
  Timer? _timer;
  String? _competitionId;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted && visibleForRefresh(context)) {
        // Continue to refresh before the start and after status changes.
        final t = ref.read(tournamentDataProvider(widget.slug)).value;
        ref.invalidate(tournamentDataProvider(widget.slug));
        if (t != null) ref.invalidate(arenaVideoProvider(t.tournament.id));
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(tournamentDataProvider(widget.slug));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _watch(String tournamentId) async {
    if (_opening) return;
    setState(() => _opening = true);
    var ok = false;
    final l = NysanaAppLocalizations.of(context);
    try {
      final uri = await ref.refresh(arenaVideoProvider(tournamentId).future);
      if (mounted && uri != null && ModalRoute.of(context)?.isCurrent == true) {
        ok = await ref.read(linkOpenerProvider)(uri);
      }
    } on Object {
      ok = false;
    } finally {
      if (mounted) setState(() => _opening = false);
    }
    if (mounted && !ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l.arenaVideoUnavailable)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = NysanaAppLocalizations.of(context);
    final c = NysanaCompetitionsLocalizations.of(context);
    final async = ref.watch(tournamentDataProvider(widget.slug));
    final data = async.value;
    final t = data?.tournament;
    final lang = languageOf(context);
    final video = t == null ? null : ref.watch(arenaVideoProvider(t.id));
    final program =
        data?.programs
            .where((p) => p.competitionId == _competitionId)
            .firstOrNull ??
        data?.programs.firstOrNull;
    final view = data == null || program == null
        ? null
        : buildProgramView(data, program.competitionId);
    final matches = data == null || program == null
        ? const <BracketMatch>[]
        : arenaMatches(data, program.competitionId);
    final active = t?.isLive == true && !async.hasError;
    return Scaffold(
      appBar: AppBar(
        title: Text(t?.name.resolve(lang) ?? 'Live Arena'),
        leading: context.canPop()
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.go('/arena'),
              ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: MaterialLocalizations.of(
              context,
            ).refreshIndicatorSemanticLabel,
            onPressed: () {
              ref.invalidate(tournamentDataProvider(widget.slug));
              if (t != null) ref.invalidate(arenaVideoProvider(t.id));
            },
          ),
        ],
      ),
      body: data == null || t == null
          ? async.hasError
                ? ErrorBanner(
                    onRetry: () =>
                        ref.invalidate(tournamentDataProvider(widget.slug)),
                  )
                : async.isLoading
                ? const Center(child: CircularProgressIndicator())
                : EmptyState(
                    icon: Icons.search_off,
                    title: c.competitionsNotFound,
                  )
          : RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(arenaVideoProvider(t.id));
                try {
                  ref.invalidate(tournamentDataProvider(widget.slug));
                  await ref.read(tournamentDataProvider(widget.slug).future);
                } on Object {
                  /* ErrorBanner displays the read failure. */
                }
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(NysanaSpacing.lg),
                children: [
                  NysanaHeroCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TournamentStatusChip(status: t.status),
                        ),
                        const SizedBox(height: NysanaSpacing.sm),
                        Text(
                          t.name.resolve(lang),
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(color: NysanaBrand.heroInk),
                        ),
                        Text(l.arenaSpectator),
                        const SizedBox(height: NysanaSpacing.md),
                        Text(
                          c.competitionsUpdatedAt(
                            TimeOfDay.fromDateTime(
                              data.loadedAt.toLocal(),
                            ).format(context),
                          ),
                        ),
                        if (active) Text(l.arenaRefresh),
                        const SizedBox(height: NysanaSpacing.md),
                        if (active &&
                            video?.value != null &&
                            video?.hasError == false)
                          FilledButton.icon(
                            key: const ValueKey('arena-watch'),
                            onPressed: _opening ? null : () => _watch(t.id),
                            icon: const Icon(Icons.play_circle_outline),
                            label: Text(l.arenaWatch),
                          )
                        else
                          Text(
                            video?.isLoading == true
                                ? l.arenaVideoLoading
                                : l.arenaVideoUnavailable,
                          ),
                      ],
                    ),
                  ),
                  if (async.isLoading) const LinearProgressIndicator(),
                  if (async.hasError)
                    ErrorBanner(
                      message: l.arenaStale,
                      onRetry: () =>
                          ref.invalidate(tournamentDataProvider(widget.slug)),
                    ),
                  const SizedBox(height: NysanaSpacing.md),
                  if (data.programs.isNotEmpty)
                    Wrap(
                      spacing: NysanaSpacing.sm,
                      runSpacing: NysanaSpacing.sm,
                      children: [
                        for (final p in data.programs)
                          ChoiceChip(
                            key: ValueKey('arena-program-${p.competitionId}'),
                            label: Text(p.label(lang)),
                            selected: p.competitionId == program?.competitionId,
                            onSelected: (_) => setState(
                              () => _competitionId = p.competitionId,
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: NysanaSpacing.md),
                  if (view != null) ...[
                    Text(
                      l.arenaMatches,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: NysanaSpacing.sm),
                    if (matches.isEmpty) Text(l.arenaNoMatches),
                    for (final m in matches.take(8))
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: NysanaSpacing.sm,
                        ),
                        child: _ArenaMatch(
                          data: data,
                          match: m,
                          onOpen: view.isLeague
                              ? null
                              : () => context.push(
                                  '/match/${widget.slug}/${m.id}',
                                ),
                        ),
                      ),
                    const SizedBox(height: NysanaSpacing.md),
                    Text(
                      view.isLeague
                          ? c.competitionsTabLeague
                          : c.competitionsTabQualification,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: NysanaSpacing.sm),
                    for (final line
                        in (view.isLeague ? view.league : view.qualification)
                            .take(5))
                      ListTile(
                        dense: true,
                        leading: Text(line.standing.rank?.toString() ?? '—'),
                        title: Text(entryText(c, line.entry, lang)),
                        subtitle: Text(
                          line.entry?.delegationName.resolve(lang) ?? '',
                        ),
                        trailing: Text(
                          line.standing.total?.toString() ?? '—',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    if ((view.isLeague ? view.league : view.qualification)
                        .isEmpty)
                      Text(l.arenaNoStandings),
                    if (view.places.isNotEmpty) ...[
                      const SizedBox(height: NysanaSpacing.md),
                      Text(
                        l.arenaPlaces,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(l.arenaProvisional),
                      for (final line in view.places.take(5))
                        ListTile(
                          dense: true,
                          leading: Text('${line.place}'),
                          title: Text(entryText(c, line.entry, lang)),
                          subtitle: Text(
                            line.entry?.delegationName.resolve(lang) ?? '',
                          ),
                        ),
                    ],
                  ],
                  const SizedBox(height: NysanaSpacing.md),
                  OutlinedButton.icon(
                    key: const ValueKey('arena-full-results'),
                    onPressed: () => context.go('/tournaments/${widget.slug}'),
                    icon: const Icon(Icons.leaderboard_outlined),
                    label: Text(l.arenaFullResults),
                  ),
                ],
              ),
            ),
    );
  }
}

class _ArenaMatch extends StatelessWidget {
  const _ArenaMatch({required this.data, required this.match, this.onOpen});
  final TournamentData data;
  final BracketMatch match;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final c = NysanaCompetitionsLocalizations.of(context);
    final l = NysanaAppLocalizations.of(context);
    final m = match;
    final lang = languageOf(context);
    final stage = data.stages.where((s) => s.id == m.stageId).firstOrNull;
    final league = stage?.kind == StageKind.league;
    final card = league ? null : buildMatchCardView(data, m.id);
    final status = switch (m.status) {
      MatchStatus.inProgress => l.arenaMatchRunning,
      MatchStatus.pending => c.competitionsOutcomeUpcoming,
      MatchStatus.decided => l.arenaMatchFinished,
      MatchStatus.voided => c.competitionsOutcomeVoided,
    };
    Widget side(String? id, int? total) {
      final entry = data.entries[id];
      final club = entry?.delegationName.resolve(lang) ?? '';
      return Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entryText(c, entry, lang)),
                if (club.isNotEmpty)
                  Text(club, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          Text(
            total?.toString() ?? '—',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ],
      );
    }

    return NysanaCard(
      key: ValueKey('arena-match-${m.id}'),
      onTap: card == null ? null : onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: NysanaSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusChip(
                label: status,
                kind: m.status == MatchStatus.inProgress
                    ? StatusKind.error
                    : StatusKind.info,
              ),
              if (card != null) Text(roundText(c, card.label)),
              if (league) Text('${c.competitionsTabTours} · ${m.round}'),
            ],
          ),
          const SizedBox(height: NysanaSpacing.sm),
          Text(
            league ? l.arenaLeagueSets : l.arenaPoints,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: NysanaSpacing.sm),
          side(m.entry1, league ? m.sets1 : m.total1),
          const Divider(),
          side(m.entry2, league ? m.sets2 : m.total2),
          if (card != null && onOpen != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: onOpen,
                child: Text(l.arenaMatchCard),
              ),
            ),
        ],
      ),
    );
  }
}
