import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Defence in depth: only a canonical public YouTube watch URL is opened.
/// The server separately validates/normalises operator-supplied URLs.
Uri? arenaVideoUri(Object? raw) {
  if (raw is! String) return null;
  final match = RegExp(
    r'^https://www[.]youtube[.]com/watch[?]v=([A-Za-z0-9_-]{11})$',
  ).firstMatch(raw);
  if (match == null || match.end != raw.length) return null;
  return Uri.https('www.youtube.com', '/watch', {'v': match.group(1)!});
}

abstract interface class ArenaRepository {
  Future<Uri?> video(String tournamentId);
}

class UnconfiguredArenaRepository implements ArenaRepository {
  const UnconfiguredArenaRepository();

  @override
  Future<Uri?> video(String tournamentId) async => null;
}

class SupabaseArenaRepository implements ArenaRepository {
  SupabaseArenaRepository(this.client);
  final SupabaseClient client;

  @override
  Future<Uri?> video(String tournamentId) async => arenaVideoUri(
    await client.rpc<Object?>(
      'arena_video',
      params: {'p_tournament': tournamentId},
    ),
  );
}

final arenaRepositoryProvider = Provider<ArenaRepository>(
  (ref) => const UnconfiguredArenaRepository(),
);
final arenaVideoProvider = FutureProvider.autoDispose.family<Uri?, String>(
  (ref, id) => ref.watch(arenaRepositoryProvider).video(id),
);
