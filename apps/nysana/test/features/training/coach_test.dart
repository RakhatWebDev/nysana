import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/training/coach/task_progress.dart';
import 'package:nysana_club/coach_testing.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_club/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';

import '../../support/app_harness.dart';

FakeIdRepository _signedIn() => FakeIdRepository(
  const SignedInSession(userId: 'u1', profile: ProfileNone()),
);

final class _Offline implements TrainingTransport {
  @override
  Future<Map<String, Object?>> pull(String ownerId, int after, int limit) =>
      throw const TransportUnavailable('offline');

  @override
  Future<Map<String, Object?>> push(
    String ownerId,
    Map<String, List<Map<String, Object?>>> changes,
  ) => throw const TransportUnavailable('offline');
}

TrainingDiary _diary(MemoryTrainingStore store, String owner) => TrainingDiary(
  ownerId: owner,
  store: store,
  channel: TrainingChannel(ownerId: owner, store: store, transport: _Offline()),
  autoSync: false,
);

/// A student's today: Жамбы, 20 ends of 3 hits out of 5 (100 arrows, 60 %),
/// as the server would send them to the coach.
Future<List<Map<String, Object?>>> _studentRows() async {
  final store = MemoryTrainingStore();
  final d = _diary(store, 's1');
  final id = await d.startSession(first: BlockSetup.forTarget('jamby'));
  final block = (await d.session(id))!.current!.id;
  for (var i = 0; i < 20; i++) {
    await d.addEnd(block, hits: 3);
  }
  await d.finish(id);
  await d.close();
  var seq = 0;
  return [
    for (final t in [
      TrainingTable.sessions,
      TrainingTable.blocks,
      TrainingTable.ends,
    ])
      for (final r in await store.rows('s1', t))
        {
          'table': t.wire,
          'row': {...r.data, 'server_seq': ++seq},
        },
  ];
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f.last);
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

Future<void> _tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  test('task progress: volume, result, drill, free, missed', () {
    final day = DateTime(2026, 12, 17);
    CoachTask task(CoachTaskKind k, {int? arrows, int? percent, int? times}) =>
        CoachTask(
          id: 't',
          clubId: 'c',
          studentId: 's',
          kind: k,
          arrows: arrows,
          percent: percent,
          targetKey: 'jamby',
          drillId: 'breath',
          times: times,
          title: 'x',
          startsOn: day,
          dueOn: day.add(const Duration(days: 7)),
        );
    final drills = [
      DrillLogEntry(id: 'a', drillId: 'breath', doneOn: day),
      DrillLogEntry(
        id: 'b',
        drillId: 'breath',
        doneOn: day.subtract(const Duration(days: 1)),
      ),
    ];
    final now = day.add(const Duration(days: 1));
    expect(
      taskProgress(task(CoachTaskKind.drill, times: 2), [], drills, now).value,
      1,
    );
    expect(
      taskProgress(task(CoachTaskKind.drill, times: 1), [], drills, now).state,
      TaskState.done,
    );
    expect(
      taskProgress(
        task(CoachTaskKind.volume, arrows: 300),
        [],
        drills,
        day.add(const Duration(days: 8)),
      ).state,
      TaskState.missed,
    );
    final free = task(CoachTaskKind.free);
    expect(taskProgress(free, [], [], now).state, TaskState.open);
    expect(taskProgress(free.withDone(now), [], [], now).state, TaskState.done);
  });

  testWidgets('a member shows trainings to the coaches, then notes too', (
    tester,
  ) async {
    await _tall(tester);
    final club = FakeClubRepository();
    final id = club.seed(
      name: 'Жебе',
      members: {
        'c1': ('Тренер', {ClubRole.head, ClubRole.coach}, MemberStatus.active),
        'u1': ('Я', {}, MemberStatus.active),
      },
    );
    final coach = FakeCoachRepository();
    await pumpApp(
      tester,
      id: _signedIn(),
      club: club,
      coach: coach,
      location: '/training/club/$id',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('coach-students')), findsNothing);
    await _tapKey(tester, 'coach-share');
    expect(coach.calls, ['setShare($id, true, false)']);
    await _tapKey(tester, 'coach-share-notes');
    expect(coach.calls.last, 'setShare($id, true, true)');
    await _tapKey(tester, 'coach-share');
    expect(coach.calls.last, 'setShare($id, false, false)');
    expect(find.byKey(const ValueKey('coach-share-notes')), findsNothing);
  });

  testWidgets('a coach opens a student, sees the week and gives a task', (
    tester,
  ) async {
    await _tall(tester);
    final club = FakeClubRepository();
    final id = club.seed(
      name: 'Жебе',
      members: {
        'u1': ('Тренер', {ClubRole.head, ClubRole.coach}, MemberStatus.active),
        's1': ('Айгерим', {}, MemberStatus.active),
      },
    );
    final coach = FakeCoachRepository()
      ..studentsOf[id] = [
        const CoachStudent(
          userId: 's1',
          nysanaNo: 'KZ-10002',
          displayName: 'Айгерим',
        ),
      ]
      ..rowsOf['s1'] = await tester.runAsync(_studentRows) ?? const [];
    final app = await pumpApp(
      tester,
      id: _signedIn(),
      club: club,
      coach: coach,
      location: '/training/club/$id',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'coach-students');
    expect(app.location, '/training/club/$id/students');
    expect(find.text('Айгерим'), findsOneWidget);

    await _tapKey(tester, 'coach-student-s1');
    expect(app.location, '/training/club/$id/student/s1');
    expect(find.textContaining('100 стрел'), findsWidgets);
    expect(find.text('60 %'), findsWidgets);

    await _tapKey(tester, 'coach-add-task');
    await _tapKey(tester, 'coach-kind-result');
    await tester.enterText(
      find.byKey(const ValueKey('coach-task-percent')),
      '50',
    );
    await tester.enterText(
      find.byKey(const ValueKey('coach-task-arrows')),
      '60',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'coach-task-save');
    expect(coach.calls, ['saveTask(result)']);
    final task = coach.allTasks.single;
    expect(task.percent, 50);
    expect(task.targetKey, 'jamby');
    // Today's 100 arrows at 60 % already meet it.
    expect(
      tester
          .widget<Text>(find.byKey(ValueKey('task-progress-${task.id}')))
          .data,
      contains('Выполнено'),
    );

    // The student closes the access: the card says so.
    coach.studentsOf[id] = [];
    await pumpApp(
      tester,
      id: _signedIn(),
      club: club,
      coach: coach,
      location: '/training/club/$id/student/s1',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('coach-error')), findsOneWidget);
    expect(find.text('Ученик закрыл доступ к тренировкам.'), findsOneWidget);
  });

  testWidgets('the student sees the task and its progress', (tester) async {
    await _tall(tester);
    final store = MemoryTrainingStore();
    final d = _diary(store, 'u1');
    final s = await d.startSession(first: BlockSetup.forTarget('jamby'));
    final block = (await d.session(s))!.current!.id;
    for (var i = 0; i < 10; i++) {
      await d.addEnd(block, hits: 2);
    }
    await d.close();
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day);
    final coach = FakeCoachRepository()
      ..allTasks.addAll([
        CoachTask(
          id: 'v',
          clubId: 'club0',
          studentId: 'u1',
          coachName: 'Тренер',
          clubName: 'Жебе',
          kind: CoachTaskKind.volume,
          arrows: 300,
          comment: 'Спокойно, без спешки',
          startsOn: start,
          dueOn: start.add(const Duration(days: 7)),
        ),
        CoachTask(
          id: 'f',
          clubId: 'club0',
          studentId: 'u1',
          kind: CoachTaskKind.free,
          title: 'Растяжка каждый день',
          startsOn: start,
          dueOn: start.add(const Duration(days: 7)),
        ),
      ]);
    final app = await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      coach: coach,
      location: '/training',
    );
    await tester.pumpAndSettle();
    expect(find.text('2 открыто'), findsOneWidget);
    await _tapKey(tester, 'training-tasks');
    expect(app.location, '/training/tasks');
    expect(find.text('Спокойно, без спешки'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('task-progress-v'))).data,
      startsWith('50 из 300'),
    );
    await _tapKey(tester, 'task-done-f');
    expect(coach.calls, ['setTaskDone(f, true)']);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('task-progress-f'))).data,
      'Выполнено',
    );
  });
}
