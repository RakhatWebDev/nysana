import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_ui/nysana_ui.dart';
import 'package:nysana_id/nysana_id.dart'
    show sessionProvider, SignedInSession, ProfileLoaded;

import '../../l10n/generated/nysana_app_localizations.dart';
import 'person_details.dart';

// Bind the private entry lookup to both the account and linked person.
final _ownHistoryProvider = FutureProvider.autoDispose
    .family<List<OwnEntry>, (String, String)>((ref, key) async {
      final session = ref.watch(sessionProvider);
      if (session.isLoading || session.hasError) return const [];
      if (session.value case SignedInSession(
        userId: final userId,
        profile: ProfileLoaded(:final profile),
      ) when (userId, profile.personId) == key) {
        return ref.watch(competitionsRepositoryProvider).ownEntries();
      }
      return const [];
    });

/// The public tournaments a ward is entered in (T09), newest first. A
/// tournament opens «me» on the ward's behalf
/// (`/me/person/:id/tournaments/:slug`): place, matches and numbers, as
/// the athlete would see them.
class WardTournaments extends ConsumerWidget {
  const WardTournaments({super.key, required this.personId, this.own = false});

  final String personId;
  final bool own;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = own ? ref.watch(sessionProvider) : null;
    final owner = session?.value;
    if (own &&
        (session == null ||
            session.isLoading ||
            session.hasError ||
            owner is! SignedInSession)) {
      return const SizedBox.shrink();
    }
    final entriesProvider = own
        ? _ownHistoryProvider(((owner as SignedInSession).userId, personId))
        : wardEntriesProvider(personId);
    final entries = ref.watch(entriesProvider);
    final list = ref.watch(publicTournamentsProvider);

    void retry() {
      ref.invalidate(entriesProvider);
      ref.invalidate(publicTournamentsProvider);
    }

    final Widget content;
    if (entries.hasError || list.hasError) {
      content = ErrorBanner(onRetry: retry);
    } else if (entries.isLoading || !entries.hasValue || !list.hasValue) {
      content = const Padding(
        padding: EdgeInsets.all(NysanaSpacing.lg),
        child: Center(child: CircularProgressIndicator()),
      );
    } else {
      final ids = {for (final e in entries.value!) e.tournamentId};
      final tournaments = [
        for (final t in list.value!)
          if (ids.contains(t.id)) t,
      ];
      content = tournaments.isEmpty
          ? Text(
              own ? l10n.profileTournamentsEmpty : l10n.wardTournamentsEmpty,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final t in tournaments) ...[
                  _WardTournamentTile(
                    personId: personId,
                    tournament: t,
                    own: own,
                  ),
                  const SizedBox(height: NysanaSpacing.sm),
                ],
              ],
            );
    }

    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(own ? l10n.shellTabTournaments : l10n.wardTournaments),
          if (!own) ...[
            const SizedBox(height: NysanaSpacing.xs),
            Text(l10n.wardTournamentsHint, style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: NysanaSpacing.md),
          content,
        ],
      ),
    );
  }
}

class _WardTournamentTile extends StatelessWidget {
  const _WardTournamentTile({
    required this.personId,
    required this.tournament,
    required this.own,
  });

  final String personId;
  final TournamentSummary tournament;
  final bool own;

  @override
  Widget build(BuildContext context) {
    final c = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final t = tournament;
    final dates = MaterialLocalizations.of(context);
    final when = t.startsOn == t.endsOn
        ? dates.formatMediumDate(t.startsOn)
        : '${dates.formatShortMonthDay(t.startsOn)} – '
              '${dates.formatMediumDate(t.endsOn)}';
    return NysanaCard(
      key: ValueKey(
        own ? 'own-tournament-${t.slug}' : 'ward-tournament-${t.slug}',
      ),
      onTap: () {
        if (own) {
          context.go('/tournaments/${t.slug}/me');
        } else {
          unawaited(context.push('/me/person/$personId/tournaments/${t.slug}'));
        }
      },
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.name.resolve(languageOf(context)),
                  style: theme.textTheme.titleMedium,
                ),
                Text(
                  [when, if ((t.venue ?? '').isNotEmpty) t.venue!].join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (t.isLive)
            StatusChip(
              label: c.competitionsStatusLive,
              kind: StatusKind.error,
              icon: Icons.circle,
            ),
          const Icon(Icons.chevron_right),
        ],
      ),
    );
  }
}
