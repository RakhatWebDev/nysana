// «Уроки»: video lessons in Kazakh and Russian that the operator adds in
// the admin (migration 20270105000100_lessons.sql). The video lives on
// YouTube, Instagram or TikTok; the app keeps the link and opens it there.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;
import 'package:url_launcher/url_launcher.dart' as launcher;

/// The topics, in the order the screen shows them.
enum LessonTopic {
  beginner,
  technique,
  gear,
  rules,
  other;

  static LessonTopic of(String? key) =>
      values.firstWhere((t) => t.name == key, orElse: () => LessonTopic.other);
}

/// One lesson as the server gives it: at least one title and one link.
@immutable
class Lesson {
  const Lesson({
    required this.id,
    required this.topic,
    this.titleKk,
    this.titleRu,
    this.descriptionKk,
    this.descriptionRu,
    this.urlKk,
    this.urlRu,
    this.minutes,
  });

  factory Lesson.fromJson(Map<String, Object?> j) => Lesson(
    id: (j['id']! as num).toInt(),
    topic: LessonTopic.of(j['topic'] as String?),
    titleKk: j['title_kk'] as String?,
    titleRu: j['title_ru'] as String?,
    descriptionKk: j['description_kk'] as String?,
    descriptionRu: j['description_ru'] as String?,
    urlKk: j['url_kk'] as String?,
    urlRu: j['url_ru'] as String?,
    minutes: (j['minutes'] as num?)?.toInt(),
  );

  final int id;
  final LessonTopic topic;
  final String? titleKk;
  final String? titleRu;
  final String? descriptionKk;
  final String? descriptionRu;
  final String? urlKk;
  final String? urlRu;
  final int? minutes;

  /// What to show in the app's [languageCode]: the video in that language
  /// when there is one, otherwise the other one ([LessonView.videoLanguage]
  /// tells which). English reads the Russian version first.
  LessonView viewFor(String languageCode) {
    final kkFirst = languageCode == 'kk';
    final url = kkFirst ? (urlKk ?? urlRu) : (urlRu ?? urlKk);
    final videoKk = url == urlKk && urlKk != null;
    String? pick(String? kk, String? ru) => kkFirst ? (kk ?? ru) : (ru ?? kk);
    return LessonView(
      title: pick(titleKk, titleRu) ?? '',
      description: pick(descriptionKk, descriptionRu),
      url: url!,
      videoLanguage: videoKk ? 'kk' : 'ru',
      minutes: minutes,
    );
  }
}

/// A lesson in one language.
@immutable
class LessonView {
  const LessonView({
    required this.title,
    required this.url,
    required this.videoLanguage,
    this.description,
    this.minutes,
  });

  final String title;
  final String? description;
  final String url;

  /// `kk` or `ru`: the language of the video behind [url].
  final String videoLanguage;
  final int? minutes;

  /// The preview picture for a YouTube link; null for other sites.
  String? get thumbnailUrl => switch (youtubeVideoId(url)) {
    final id? => 'https://img.youtube.com/vi/$id/hqdefault.jpg',
    null => null,
  };
}

/// The video id of a YouTube link (`watch?v=`, `youtu.be/`, `shorts/`,
/// `embed/`, `live/`), or null.
String? youtubeVideoId(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  final host = uri.host.toLowerCase();
  final idPattern = RegExp(r'^[A-Za-z0-9_-]{6,20}$');
  String? checked(String? id) =>
      id != null && idPattern.hasMatch(id) ? id : null;
  if (host == 'youtu.be') {
    return checked(uri.pathSegments.firstOrNull);
  }
  if (host == 'youtube.com' || host.endsWith('.youtube.com')) {
    final v = uri.queryParameters['v'];
    if (v != null) return checked(v);
    final s = uri.pathSegments;
    if (s.length >= 2 && const {'shorts', 'embed', 'live'}.contains(s[0])) {
      return checked(s[1]);
    }
  }
  return null;
}

/// The lessons, or why not.
abstract interface class LessonsRepository {
  Future<List<Lesson>> lessons();
}

/// [LessonsRepository] over the `lessons` RPC.
final class RpcLessonsRepository implements LessonsRepository {
  RpcLessonsRepository(this._rpc);

  factory RpcLessonsRepository.supabase(SupabaseClient client) =>
      RpcLessonsRepository(() => client.rpc<Object?>('lessons'));

  final Future<Object?> Function() _rpc;

  @override
  Future<List<Lesson>> lessons() async {
    final rows = await _rpc();
    return [
      for (final r in (rows as List<Object?>?) ?? const [])
        Lesson.fromJson((r! as Map).cast<String, Object?>()),
    ];
  }
}

/// A build without server settings: no lessons.
final class UnconfiguredLessonsRepository implements LessonsRepository {
  const UnconfiguredLessonsRepository();

  @override
  Future<List<Lesson>> lessons() async => const [];
}

final lessonsRepositoryProvider = Provider<LessonsRepository>(
  (ref) => const UnconfiguredLessonsRepository(),
  name: 'lessonsRepositoryProvider',
);

/// The published lessons, topics in order.
final lessonsProvider = FutureProvider<List<Lesson>>(
  (ref) => ref.watch(lessonsRepositoryProvider).lessons(),
  name: 'lessonsProvider',
);

/// Opens a link outside the app (the YouTube app, the browser); false when
/// nothing could open it.
typedef LinkOpener = Future<bool> Function(Uri uri);

final linkOpenerProvider = Provider<LinkOpener>(
  (ref) =>
      (uri) => launcher.launchUrl(
        uri,
        mode: launcher.LaunchMode.externalApplication,
      ),
  name: 'linkOpenerProvider',
);
