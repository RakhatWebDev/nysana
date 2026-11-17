import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'id_repository.dart';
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
