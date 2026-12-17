import 'package:nysana_admin/data/lessons_repository.dart';

/// In memory, with the server's checks and order.
final class FakeLessonsAdminRepository implements LessonsAdminRepository {
  FakeLessonsAdminRepository({List<AdminLesson> lessons = const []})
    : _lessons = [...lessons];

  final List<AdminLesson> _lessons;
  var _n = 100;

  String? _blank(String s) => s.trim().isEmpty ? null : s.trim();

  @override
  Future<List<AdminLesson>> lessons() async => [
    for (final t in lessonTopics)
      for (final l in _lessons)
        if (l.topic == t) l,
  ];

  @override
  Future<int> save(LessonDraft d, {int? id}) async {
    if (_blank(d.titleKk) == null && _blank(d.titleRu) == null) {
      throw const LessonsAdminError('lesson_invalid');
    }
    final kk = _blank(d.urlKk);
    final ru = _blank(d.urlRu);
    if ((kk == null && ru == null) ||
        (kk != null && !isLessonUrl(kk)) ||
        (ru != null && !isLessonUrl(ru))) {
      throw const LessonsAdminError('lesson_url');
    }
    final lesson = AdminLesson(
      id: id ?? ++_n,
      topic: d.topic,
      titleKk: _blank(d.titleKk),
      titleRu: _blank(d.titleRu),
      descriptionKk: _blank(d.descriptionKk),
      descriptionRu: _blank(d.descriptionRu),
      urlKk: kk,
      urlRu: ru,
      minutes: d.minutes,
      published: d.published,
    );
    final i = _lessons.indexWhere((l) => l.id == id);
    if (id != null && i < 0) throw const LessonsAdminError('unknown_lesson');
    if (i >= 0 && _lessons[i].topic == d.topic) {
      _lessons[i] = lesson;
    } else {
      if (i >= 0) _lessons.removeAt(i);
      _lessons.add(lesson);
    }
    return lesson.id;
  }

  @override
  Future<void> move(int id, {required bool up}) async {
    final me = _lessons.indexWhere((l) => l.id == id);
    final topic = _lessons[me].topic;
    final same = [
      for (var i = 0; i < _lessons.length; i++)
        if (_lessons[i].topic == topic) i,
    ];
    final at = same.indexOf(me);
    final other = up ? at - 1 : at + 1;
    if (other < 0 || other >= same.length) return;
    final a = _lessons[me];
    _lessons[me] = _lessons[same[other]];
    _lessons[same[other]] = a;
  }

  @override
  Future<void> delete(int id) async => _lessons.removeWhere((l) => l.id == id);
}
