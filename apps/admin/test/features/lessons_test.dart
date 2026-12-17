import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/lessons_repository.dart';
import 'package:nysana_id/testing.dart';

import '../support/fake_lessons_admin.dart';
import '../support/harness.dart';

void main() {
  test('isLessonUrl matches the server check', () {
    expect(isLessonUrl('https://youtu.be/abc'), isTrue);
    expect(isLessonUrl('https://www.youtube.com/watch?v=abc'), isTrue);
    expect(isLessonUrl('https://www.instagram.com/reel/x/'), isTrue);
    expect(isLessonUrl('https://vm.tiktok.com/ZM123/'), isTrue);
    expect(isLessonUrl('http://youtu.be/abc'), isFalse);
    expect(isLessonUrl('https://user@youtube.com/x'), isFalse);
    expect(isLessonUrl('https://evil.example/youtube.com/x'), isFalse);
    expect(isLessonUrl('https://youtube.com/a b'), isFalse);
  });

  testWidgets('the operator adds a lesson; a bad link is refused', (
    tester,
  ) async {
    final repo = FakeLessonsAdminRepository();
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      lessons: repo,
      location: '/lessons',
    );
    expect(find.text('Уроков пока нет'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('lesson-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('lesson-title-ru')),
      'Как надеть тетиву',
    );
    await tester.enterText(
      find.byKey(const ValueKey('lesson-url-ru')),
      'http://youtu.be/abc',
    );
    await tester.tap(find.byKey(const ValueKey('lesson-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lesson-error')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('lesson-url-ru')),
      'https://youtu.be/abc',
    );
    await tester.enterText(find.byKey(const ValueKey('lesson-minutes')), '5');
    await tester.tap(find.byKey(const ValueKey('lesson-save')));
    await tester.pumpAndSettle();

    final saved = (await repo.lessons()).single;
    expect(saved.titleRu, 'Как надеть тетиву');
    expect(saved.titleKk, isNull);
    expect(saved.minutes, 5);
    expect(saved.published, isTrue);
    expect(find.text('Как надеть тетиву'), findsOneWidget);
    expect(find.text('Для новичков'), findsOneWidget);
  });

  testWidgets('order, hide and delete', (tester) async {
    final repo = FakeLessonsAdminRepository(
      lessons: const [
        AdminLesson(
          id: 1,
          topic: 'beginner',
          titleRu: 'Первый',
          urlRu: 'https://youtu.be/a',
          published: true,
          opens30d: 12,
        ),
        AdminLesson(
          id: 2,
          topic: 'beginner',
          titleKk: 'Екінші',
          urlKk: 'https://youtu.be/b',
          published: true,
        ),
      ],
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      lessons: repo,
      location: '/lessons',
    );
    expect(find.text('ru · Открыли: 12'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('lesson-up-2')));
    await tester.pumpAndSettle();
    expect([for (final l in await repo.lessons()) l.id], [2, 1]);

    await tester.tap(find.byKey(const ValueKey('lesson-published-1')));
    await tester.pumpAndSettle();
    expect(
      (await repo.lessons()).firstWhere((l) => l.id == 1).published,
      isFalse,
    );
    expect(find.text('Скрыт'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('lesson-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lesson-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lesson-delete-confirm')));
    await tester.pumpAndSettle();
    expect([for (final l in await repo.lessons()) l.id], [1]);
  });
}
