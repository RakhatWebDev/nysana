import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'operator_repository.dart';
import 'supabase_operator_repository.dart';

String? canonicalBroadcastUrl(String raw) {
  final match = RegExp(
    r'^https://(www[.]youtube[.]com/watch[?]v=|www[.]youtube[.]com/live/|youtu[.]be/)([A-Za-z0-9_-]{11})$',
  ).firstMatch(raw);
  if (match == null || match.end != raw.length) return null;
  return 'https://www.youtube.com/watch?v=${match.group(2)}';
}

abstract interface class BroadcastRepository {
  Future<OpResult<String?>> settings(String tournamentId);
  Future<OpResult<String?>> save(String tournamentId, String? url);
}

class UnconfiguredBroadcastRepository implements BroadcastRepository {
  const UnconfiguredBroadcastRepository();

  @override
  Future<OpResult<String?>> settings(String tournamentId) async =>
      const OpFailed(OpError.notAuthorized);

  @override
  Future<OpResult<String?>> save(String tournamentId, String? url) async =>
      const OpFailed(OpError.notAuthorized);
}

class SupabaseBroadcastRepository implements BroadcastRepository {
  SupabaseBroadcastRepository(this.client, {this.onError});
  final SupabaseClient client;
  final void Function(Object, StackTrace)? onError;

  Future<OpResult<String?>> _rpc(
    String name,
    Map<String, Object?> params,
  ) async {
    try {
      final raw = await client.rpc<Object?>(name, params: params);
      final url = (raw as Map)['url'] as String?;
      if (url != null && canonicalBroadcastUrl(url) != url) {
        throw const FormatException('Invalid broadcast response');
      }
      return OpOk(url);
    } on Object catch (error, stack) {
      onError?.call(error, stack);
      return OpFailed(opErrorOf(error));
    }
  }

  @override
  Future<OpResult<String?>> settings(String tournamentId) =>
      _rpc('arena_video_settings', {'p_tournament': tournamentId});

  @override
  Future<OpResult<String?>> save(String tournamentId, String? url) =>
      _rpc('arena_video_save', {'p_tournament': tournamentId, 'p_url': url});
}

final broadcastRepositoryProvider = Provider<BroadcastRepository>(
  (ref) => const UnconfiguredBroadcastRepository(),
);
final broadcastSettingsProvider = FutureProvider.autoDispose
    .family<OpResult<String?>, String>(
      (ref, tournamentId) =>
          ref.watch(broadcastRepositoryProvider).settings(tournamentId),
    );
