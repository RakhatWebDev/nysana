import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_ui/nysana_ui.dart';

import 'live_refresh.dart';
import 'own_entries.dart';

/// How often the commentator's card reads the results again.
const commentatorRefreshPeriod = Duration(seconds: 10);

/// The match card (`/match/:slug/:id`): both athletes before and during a
/// bracket match. With `?big=1` it is the commentator's mode: larger type,
/// read again every 10 s while the tournament is live. Outside the tab
/// shell, so a laptop shows only the card.
class MatchScreen extends ConsumerStatefulWidget {
  const MatchScreen({
    super.key,
    required this.slug,
    required this.matchId,
    this.big = false,
  });

  final String slug;
  final String matchId;
  final bool big;

  @override
  ConsumerState<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends ConsumerState<MatchScreen> with LiveRefresh {
  @override
  String get slug => widget.slug;

  @override
  Duration get refreshPeriod =>
      widget.big ? commentatorRefreshPeriod : liveRefreshPeriod;

  @override
  Widget build(BuildContext context) {
    final c = NysanaCompetitionsLocalizations.of(context);
    final async = ref.watch(tournamentDataProvider(slug));
    final data = async.value;
    keepFresh(data);
    final view = data == null ? null : buildMatchCardView(data, widget.matchId);
    final preview = ref.watch(matchPreviewProvider(widget.matchId));

    final Widget body;
    if (view != null) {
      body = RefreshIndicator(
        onRefresh: () {
          ref.invalidate(matchPreviewProvider(widget.matchId));
          ref.invalidate(matchVotesProvider(data.tournament.id));
          return ref.refresh(tournamentDataProvider(slug).future);
        },
        child: MatchCardPage(
          view: view,
          entries: data!.entries,
          // A failed preview shows as «no meetings»: the rest is there.
          preview: preview.hasError ? const MatchPreview() : preview.value,
          big: widget.big,
          vote: widget.big
              ? null
              : MatchVoteSection(
                  tournamentId: data.tournament.id,
                  match: view.match,
                  entries: data.entries,
                  signedIn: ref.watch(isSignedInProvider),
                  onSignIn: () => context.push('/sign-in'),
                ),
          recordHolders: {
            for (final h
                in ref
                        .watch(
                          tournamentRecordHoldersProvider(data.tournament.id),
                        )
                        .value ??
                    const <RecordHolderEntry>[])
              h.entryId,
          },
        ),
      );
    } else if (async.hasError) {
      body = Padding(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: ErrorBanner(
          onRetry: () => ref.invalidate(tournamentDataProvider(slug)),
        ),
      );
    } else if (async.isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = EmptyState(
        icon: Icons.search_off,
        title: c.competitionsMatchCardNotFound,
      );
    }

    final big = widget.big;
    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => context.go('/tournaments/$slug'),
              ),
        title: Text(
          big
              ? c.competitionsMatchCardCommentator
              : c.competitionsMatchCardTitle,
        ),
        actions: [
          IconButton(
            key: const ValueKey('commentator-toggle'),
            tooltip: c.competitionsMatchCardCommentator,
            isSelected: big,
            icon: const Icon(Icons.mic_none),
            selectedIcon: const Icon(Icons.mic),
            onPressed: () => context.replace(
              big
                  ? '/match/$slug/${widget.matchId}'
                  : '/match/$slug/${widget.matchId}?big=1',
            ),
          ),
        ],
      ),
      body: body,
    );
  }
}
