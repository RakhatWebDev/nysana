// «Уроки» for the operator: the operator functions of migration
// 20270105000100_lessons.sql — video lessons in Kazakh and Russian, their
// order inside a topic, and how often the app opened each one.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient;

/// The topics, in the order the app shows them.
const lessonTopics = ['beginner', 'technique', 'gear', 'rules', 'other'];

/// One lesson, published or hidden.
@immutable
class AdminLesson {
  const AdminLesson({
    required this.id,
    required this.topic,
    this.titleKk,
    this.titleRu,
    this.descriptionKk,
    this.descriptionRu,
    this.urlKk,
    this.urlRu,
    this.minutes,
    this.published = false,
    this.opens30d = 0,
  });

  factory AdminLesson.fromJson(Map<String, dynamic> j) => AdminLesson(
    id: (j['id'] as num).toInt(),
    topic: j['topic'] as String,
    titleKk: j['title_kk'] as String?,
    titleRu: j['title_ru'] as String?,
    descriptionKk: j['description_kk'] as String?,
    descriptionRu: j['description_ru'] as String?,
    urlKk: j['url_kk'] as String?,
    urlRu: j['url_ru'] as String?,
    minutes: (j['minutes'] as num?)?.toInt(),
    published: j['published'] as bool? ?? false,
    opens30d: (j['opens_30d'] as num?)?.toInt() ?? 0,
  );

  final int id;

  /// One of [lessonTopics].
  final String topic;
  final String? titleKk;
  final String? titleRu;
  final String? descriptionKk;
  final String? descriptionRu;
  final String? urlKk;
  final String? urlRu;
  final int? minutes;
  final bool published;

  /// How many times the app opened it in the last 30 days.
  final int opens30d;
}

/// The fields of the form: blank strings mean «none».
@immutable
class LessonDraft {
  const LessonDraft({
    required this.topic,
    this.titleKk = '',
    this.titleRu = '',
    this.descriptionKk = '',
    this.descriptionRu = '',
    this.urlKk = '',
    this.urlRu = '',
    this.minutes,
    this.published = false,
  });

  final String topic;
  final String titleKk;
  final String titleRu;
  final String descriptionKk;
  final String descriptionRu;
  final String urlKk;
  final String urlRu;
  final int? minutes;
  final bool published;
}

/// The same check as the server's `lesson_url_ok`: https on YouTube,
/// Instagram or TikTok, the host right after `https://`.
bool isLessonUrl(String url) =>
    url.length <= 500 &&
    RegExp(
      r'^https://((www|m|vm|vt)\.)?(youtube\.com|youtu\.be|instagram\.com|tiktok\.com)/[^\s\\]*$',
    ).hasMatch(url);

/// A failed call: [code] is the server's (`lesson_invalid`, `lesson_url`,
/// `unknown_lesson`, `not_authorized`) or `network`.
final class LessonsAdminError implements Exception {
  const LessonsAdminError(this.code);

  final String code;

  @override
  String toString() => 'LessonsAdminError($code)';
}

abstract interface class LessonsAdminRepository {
  Future<List<AdminLesson>> lessons();

  /// Adds ([id] null) or changes a lesson; returns its id.
  Future<int> save(LessonDraft draft, {int? id});

  /// Swaps the lesson with its neighbour inside the topic.
  Future<void> move(int id, {required bool up});

  Future<void> delete(int id);
}

final lessonsAdminRepositoryProvider = Provider<LessonsAdminRepository>(
  (ref) => const UnconfiguredLessonsAdminRepository(),
  name: 'lessonsAdminRepositoryProvider',
);

final adminLessonsProvider = FutureProvider.autoDispose<List<AdminLesson>>(
  (ref) => ref.watch(lessonsAdminRepositoryProvider).lessons(),
  name: 'adminLessonsProvider',
);

/// [LessonsAdminRepository] over Supabase RPC.
final class SupabaseLessonsAdminRepository implements LessonsAdminRepository {
  SupabaseLessonsAdminRepository(
    SupabaseClient client, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _client = client,
       _onError = onError;

  final SupabaseClient _client;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PostgrestException catch (e, st) {
      _onError?.call(e, st);
      throw LessonsAdminError(e.message);
    } on Object catch (e, st) {
      _onError?.call(e, st);
      throw const LessonsAdminError('network');
    }
  }

  @override
  Future<List<AdminLesson>> lessons() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('operator_lessons');
    return [
      for (final r in rows) AdminLesson.fromJson(r as Map<String, dynamic>),
    ];
  });

  @override
  Future<int> save(LessonDraft d, {int? id}) => _guard(
    () => _client.rpc<int>(
      'operator_lesson_save',
      params: {
        'p_id': id,
        'p_topic': d.topic,
        'p_title_kk': d.titleKk,
        'p_title_ru': d.titleRu,
        'p_description_kk': d.descriptionKk,
        'p_description_ru': d.descriptionRu,
        'p_url_kk': d.urlKk,
        'p_url_ru': d.urlRu,
        'p_minutes': d.minutes,
        'p_published': d.published,
      },
    ),
  );

  @override
  Future<void> move(int id, {required bool up}) => _guard(
    () => _client.rpc<void>(
      'operator_lesson_move',
      params: {'p_id': id, 'p_up': up},
    ),
  );

  @override
  Future<void> delete(int id) => _guard(
    () => _client.rpc<void>('operator_lesson_delete', params: {'p_id': id}),
  );
}

/// A build without server settings: every call fails as not authorized.
final class UnconfiguredLessonsAdminRepository
    implements LessonsAdminRepository {
  const UnconfiguredLessonsAdminRepository();

  static const _no = LessonsAdminError('not_authorized');

  @override
  Future<List<AdminLesson>> lessons() async => throw _no;

  @override
  Future<int> save(LessonDraft draft, {int? id}) async => throw _no;

  @override
  Future<void> move(int id, {required bool up}) async => throw _no;

  @override
  Future<void> delete(int id) async => throw _no;
}
