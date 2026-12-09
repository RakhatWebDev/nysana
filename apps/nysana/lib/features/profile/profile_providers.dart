import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_id/nysana_id.dart';

/// The public page of a Nysana ID number (`person_public`); a value of null
/// is "no page". Read anew each time a page opens.
final publicPersonProvider = FutureProvider.autoDispose
    .family<RegistryResult<PublicPerson?>, int>(
      (ref, number) =>
          ref.watch(profileRepositoryProvider).publicPerson(number),
      name: 'publicPersonProvider',
    );

/// The full record of one's own profile or a ward's (`person_full`).
final personProvider = FutureProvider.autoDispose
    .family<RegistryResult<Profile>, String>(
      (ref, personId) => ref.watch(profileRepositoryProvider).person(personId),
      name: 'personProvider',
    );
