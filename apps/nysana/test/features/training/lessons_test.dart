import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/shared/lessons.dart';
import 'package:nysana_id/testing.dart';

import '../../support/app_harness.dart';

final class _Lessons implements LessonsRepository {
  _Lessons(this.list);

  final List<Lesson> list;

  @override
  Future<List<Lesson>> lessons() async => list;
}

const _both = Lesson(
  id: 1,
  topic: LessonTopic.beginner,
  titleKk: 'Алғашқы садақ',
  titleRu: 'Первый лук',
  descriptionRu: 'Как выбрать',
  urlKk: 'https://youtu.be/kkVideo01',
  urlRu: 'https://www.youtube.com/watch?v=ruVideo01',
  minutes: 7,
);

const _kkOnly = Lesson(
  id: 2,
  topic: LessonTopic.technique,
  titleKk: 'Сақина ұстау',
  urlKk: 'https://www.instagram.com/reel/abc/',
);

void main() {
  group('Lesson.viewFor', () {
    test('Russian app: the Russian video and title', () {
      final v = _both.viewFor('ru');
      expect(v.title, 'Первый лук');
      expect(v.url, _both.urlRu);
      expect(v.videoLanguage, 'ru');
      expect(v.description, 'Как выбрать');
      expect(
        v.thumbnailUrl,
        'https://img.youtube.com/vi/ruVideo01/hqdefault.jpg',
      );
    });

    test('Kazakh app: the Kazakh video; the description falls back', () {
      final v = _both.viewFor('kk');
      expect(v.title, 'Алғашқы садақ');
      expect(v.url, _both.urlKk);
      expect(v.videoLanguage, 'kk');
      expect(v.description, 'Как выбрать');
    });

    test('only one language: that one, marked', () {
      final v = _kkOnly.viewFor('ru');
      expect(v.title, 'Сақина ұстау');
      expect(v.videoLanguage, 'kk');
      expect(v.thumbnailUrl, isNull);
      expect(_kkOnly.viewFor('en').videoLanguage, 'kk');
    });
  });

  test('youtubeVideoId reads the usual link forms', () {
    expect(youtubeVideoId('https://youtu.be/abcDEF123'), 'abcDEF123');
    expect(youtubeVideoId('https://m.youtube.com/watch?v=abc_-12'), 'abc_-12');
    expect(
      youtubeVideoId('https://www.youtube.com/shorts/xyz98765'),
      'xyz98765',
    );
    expect(youtubeVideoId('https://www.youtube.com/@nysana'), isNull);
    expect(youtubeVideoId('https://www.tiktok.com/@n/video/1'), isNull);
    expect(youtubeVideoId('https://youtu.be/a"b'), isNull);
  });

  testWidgets('no lessons: no card on Home', (tester) async {
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      overrides: [
        lessonsRepositoryProvider.overrideWithValue(_Lessons(const [])),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-lessons')), findsNothing);
  });

  testWidgets('a guest opens a lesson from Home', (tester) async {
    final opened = <Uri>[];
    var works = true;
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(),
      overrides: [
        lessonsRepositoryProvider.overrideWithValue(
          _Lessons(const [_both, _kkOnly]),
        ),
        linkOpenerProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return works;
        }),
      ],
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('home-lessons')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-lessons')));
    await tester.pumpAndSettle();
    expect(app.location, '/lessons');
    expect(find.text('Для новичков'), findsOneWidget);
    expect(find.text('Техника'), findsOneWidget);
    expect(find.text('Первый лук'), findsOneWidget);
    expect(find.text('7 мин'), findsOneWidget);
    // Only a Kazakh video: said so.
    expect(find.text('Видео на казахском'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('lesson-1')));
    await tester.tap(find.byKey(const ValueKey('lesson-1')));
    await tester.pumpAndSettle();
    expect(opened.single, Uri.parse(_both.urlRu!));

    works = false;
    await tester.ensureVisible(find.byKey(const ValueKey('lesson-2')));
    await tester.tap(find.byKey(const ValueKey('lesson-2')));
    await tester.pumpAndSettle();
    expect(opened.last, Uri.parse(_kkOnly.urlKk!));
    expect(find.text('Не получилось открыть видео'), findsOneWidget);
  });
}
