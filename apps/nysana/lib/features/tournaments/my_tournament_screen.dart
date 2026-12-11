import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'live_refresh.dart';
import 'own_entries.dart';

/// «Я в турнире» (`/tournaments/:slug/me`): for each of the signed-in
/// athlete's programmes, their place, qualification, every match with the
/// opponent and how it was won or lost, and their own numbers. Live on the
/// day (read again every 30 s) and afterwards.
///
/// With [personId] it is the same view on behalf of a ward
/// (`/me/person/:id/tournaments/:slug`, T09): the ward's entries, read with
/// the server's `can_manage_person` check, and the ward's name as the title.
/// Names of other athletes follow the tournament's public snapshot, exactly
/// as on the tournament page.
class MyTournamentScreen extends ConsumerStatefulWidget {
  const MyTournamentScreen({super.key, required this.slug, this.personId});

  final String slug;

  /// A ward's person id; null — the signed-in athlete themselves.
  final String? personId;

  @override
  ConsumerState<MyTournamentScreen> createState() => _MyTournamentScreenState();
}

class _MyTournamentScreenState extends ConsumerState<MyTournamentScreen>
    with LiveRefresh {
  @override
  String get slug => widget.slug;

  @override
  Widget build(BuildContext context) {
    final c = NysanaCompetitionsLocalizations.of(context);
    final app = NysanaAppLocalizations.of(context);
    final async = ref.watch(tournamentDataProvider(slug));
    final data = async.value;
    keepFresh(data);
    final signedIn = ref.watch(isSignedInProvider);
    final personId = widget.personId;
    final ownAsync = personId == null
        ? ref.watch(ownEntriesProvider)
        : ref.watch(wardEntriesProvider(personId));
    void retryEntries() => personId == null
        ? ref.invalidate(ownEntriesProvider)
        : ref.invalidate(wardEntriesProvider(personId));

    Widget body;
    if (!signedIn) {
      body = EmptyState(
        icon: Icons.person_outline,
        title: c.competitionsMeSignIn,
        actionLabel: app.profileSignIn,
        onAction: () => context.push('/sign-in'),
      );
    } else if (data == null || !ownAsync.hasValue) {
      final error = async.hasError || ownAsync.hasError;
      body = error
          ? Padding(
              padding: const EdgeInsets.all(NysanaSpacing.lg),
              child: ErrorBanner(
                onRetry: () {
                  ref.invalidate(tournamentDataProvider(slug));
                  retryEntries();
                },
              ),
            )
          : async.isLoading || ownAsync.isLoading
          ? const Center(child: CircularProgressIndicator())
          : EmptyState(icon: Icons.search_off, title: c.competitionsNotFound);
    } else {
      final my = buildMyTournament(
        data,
        entryIdsIn(ref, data.tournament.id, personId: personId),
      );
      final theme = Theme.of(context);
      body = my.isEmpty
          ? EmptyState(
              icon: Icons.person_search_outlined,
              title: personId == null
                  ? c.competitionsMeNotEntered
                  : app.wardTournamentNotEntered,
            )
          : RefreshIndicator(
              onRefresh: () => ref.refresh(tournamentDataProvider(slug).future),
              child: ListView(
                padding: const EdgeInsets.all(NysanaSpacing.lg),
                children: [
                  Text(
                    data.tournament.name.resolve(languageOf(context)),
                    style: theme.textTheme.titleLarge,
                  ),
                  Text(
                    [
                      c.competitionsUpdatedAt(
                        TimeOfDay.fromDateTime(data.loadedAt).format(context),
                      ),
                      if (data.tournament.isLive) c.competitionsAutoRefresh,
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: NysanaSpacing.md),
                  for (final p in my)
                    Padding(
                      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
                      child: MyProgramCard(program: p),
                    ),
                ],
              ),
            );
    }
    return Scaffold(
      appBar: AppBar(title: Text(_wardName(context) ?? c.competitionsMeTitle)),
      body: body,
    );
  }

  /// The ward's name from the session; null for one's own view or a person
  /// who is not (or no longer) one's ward.
  String? _wardName(BuildContext context) {
    final personId = widget.personId;
    if (personId == null) return null;
    final session = ref.watch(sessionProvider).value;
    if (session is! SignedInSession) return null;
    for (final w in session.wards) {
      if (w.personId == personId) {
        return w.names.displayName(languageOf(context));
      }
    }
    return null;
  }
}
