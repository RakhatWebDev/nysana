import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'google/google_auth_adapter.dart';
import 'id_repository.dart';
import 'profile/profile_repository.dart';
import 'registry/registry_repository.dart';
import 'session.dart';

/// The app's [IdRepository]. Throws until the app overrides it (no global
/// singletons):
///
/// ```dart
/// ProviderScope(
///   overrides: [
///     idRepositoryProvider.overrideWith((ref) {
///       final repo = BackendIdRepository(
///         SupabaseIdBackend(Supabase.instance.client, google),
///       );
///       ref.onDispose(repo.dispose);
///       return repo;
///     }),
///   ],
///   child: const App(),
/// );
/// ```
///
/// Widget tests override it with `FakeIdRepository`
/// (`package:nysana_id/testing.dart`).
final idRepositoryProvider = Provider<IdRepository>(
  (ref) => throw UnimplementedError(
    'idRepositoryProvider is not set: override it in the ProviderScope.',
  ),
  name: 'idRepositoryProvider',
);

/// The current [Session]: [SessionRestoring] first, then every change.
final sessionProvider = StreamProvider<Session>(
  (ref) => ref.watch(idRepositoryProvider).sessions,
  name: 'sessionProvider',
);

/// The app's Google adapter, for its sign-in UI. Null means no Google UI.
///
/// The app overrides it with the same single adapter it passes to
/// `SupabaseIdBackend`, and only when Google is configured. A
/// `GoogleRenderedButton` (`WebGoogleAuthAdapter`) shows Google's own
/// button while `available` is true.
final googleAuthAdapterProvider = Provider<GoogleAuthAdapter?>(
  (ref) => null,
  name: 'googleAuthAdapterProvider',
);

/// The app's [RegistryRepository] (`SupabaseRegistryRepository` over the
/// same client as the [IdRepository]). Throws until the app overrides it.
/// Widget tests override it with `FakeRegistryRepository`
/// (`package:nysana_id/testing.dart`).
final registryRepositoryProvider = Provider<RegistryRepository>(
  (ref) => throw UnimplementedError(
    'registryRepositoryProvider is not set: override it in the ProviderScope.',
  ),
  name: 'registryRepositoryProvider',
);

/// The app's [ProfileRepository] (`SupabaseProfileRepository` over the same
/// client, or `UnconfiguredProfileRepository` in a build without server
/// settings). Throws until the app overrides it. Widget tests override it
/// with `FakeProfileRepository` (`package:nysana_id/testing.dart`).
final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => throw UnimplementedError(
    'profileRepositoryProvider is not set: override it in the ProviderScope.',
  ),
  name: 'profileRepositoryProvider',
);
