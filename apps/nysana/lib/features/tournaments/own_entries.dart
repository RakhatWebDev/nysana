import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_id/nysana_id.dart';

/// The signed-in person's own entries in public tournaments. Empty for a
/// guest and for someone signed in without a profile (nothing can be
/// theirs yet). Read again whenever the session changes (sign-in, a
/// profile just linked).
final ownEntriesProvider = FutureProvider<List<OwnEntry>>((ref) async {
  final session = ref.watch(sessionProvider).value;
  if (session is! SignedInSession) return const [];
  if (session.profile is! ProfileLoaded) return const [];
  return ref.watch(competitionsRepositoryProvider).ownEntries();
}, name: 'ownEntriesProvider');

/// Whether the session is a signed-in one (a guest is asked to sign in).
final isSignedInProvider = Provider<bool>(
  (ref) => ref.watch(sessionProvider).value is SignedInSession,
  name: 'isSignedInProvider',
);

/// The own entry ids in the tournament [tournamentId]; empty while they
/// load or when the read failed (the page still works without them).
Set<String> ownEntryIdsIn(WidgetRef ref, String tournamentId) => {
  for (final e in ref.watch(ownEntriesProvider).value ?? const <OwnEntry>[])
    if (e.tournamentId == tournamentId) e.entryId,
};

/// The entry ids of the athlete shown on «me»: the signed-in person's own
/// ([personId] null) or their ward's, in the tournament [tournamentId].
Set<String> entryIdsIn(WidgetRef ref, String tournamentId, {String? personId}) {
  if (personId == null) return ownEntryIdsIn(ref, tournamentId);
  return {
    for (final e
        in ref.watch(wardEntriesProvider(personId)).value ?? const <OwnEntry>[])
      if (e.tournamentId == tournamentId) e.entryId,
  };
}
