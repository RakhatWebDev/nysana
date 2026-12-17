// Медиа-помощник турнира, шаг 1: моменты со временем и названия видео
// (migration 20270105000100_media_moments.sql). The scores, seeds and names
// come from the tournament's public snapshot, the same one its public page
// shows; the times and records from `operator_media_feed`.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'operator_repository.dart';
import 'supabase_operator_repository.dart';

/// What the «Медиа» tab shows. [data] is null while the tournament is not
/// public: the snapshot is read like a spectator reads it.
@immutable
final class MediaData {
  const MediaData({required this.feed, this.data});

  final MediaFeed feed;
  final TournamentData? data;
}

abstract interface class MediaRepository {
  Future<OpResult<MediaData>> media(String tournamentId);
}

final mediaRepositoryProvider = Provider<MediaRepository>(
  (ref) => const UnconfiguredMediaRepository(),
  name: 'mediaRepositoryProvider',
);

/// The «Медиа» tab's data of one tournament.
final mediaDataProvider = FutureProvider.autoDispose
    .family<OpResult<MediaData>, String>(
      (ref, tournamentId) =>
          ref.watch(mediaRepositoryProvider).media(tournamentId),
      name: 'mediaDataProvider',
    );

/// [MediaRepository] over Supabase.
final class SupabaseMediaRepository implements MediaRepository {
  SupabaseMediaRepository(
    SupabaseClient client, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _client = client,
       _competitions = SupabaseCompetitionsRepository(client),
       _onError = onError;

  final SupabaseClient _client;
  final SupabaseCompetitionsRepository _competitions;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  @override
  Future<OpResult<MediaData>> media(String tournamentId) async {
    try {
      final json = await _client.rpc<Map<String, dynamic>>(
        'operator_media_feed',
        params: {'p_tournament': tournamentId},
      );
      final feed = MediaFeed.fromJson(json);
      final data = feed.isPublic
          ? await _competitions.tournament(feed.slug)
          : null;
      return OpOk(MediaData(feed: feed, data: data));
    } on Object catch (e, st) {
      _onError?.call(e, st);
      return OpFailed(
        e is CompetitionsException ? OpError.network : opErrorOf(e),
      );
    }
  }
}

/// A build without server settings.
final class UnconfiguredMediaRepository implements MediaRepository {
  const UnconfiguredMediaRepository();

  @override
  Future<OpResult<MediaData>> media(String tournamentId) async =>
      const OpFailed(OpError.notAuthorized);
}
