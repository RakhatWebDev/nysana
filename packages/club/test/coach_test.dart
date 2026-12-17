import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

void main() {
  test('a P0001 code becomes a CoachError', () async {
    final repo = CoachRpcRepository(
      (fn, p) async => throw const PostgrestException(
        message: 'coach_not_shared',
        code: 'P0001',
      ),
    );
    await expectLater(repo.tasks('c', 's'), throwsA(CoachError.notShared));
  });

  test('a task goes out and comes back the same', () async {
    Map<String, Object?>? sent;
    final repo = CoachRpcRepository((fn, p) async {
      if (fn == 'coach_task_save') {
        sent = (p['p_task']! as Map).cast();
        return 'id';
      }
      return [
        {
          ...sent!,
          'coach_id': 'c1',
          'coach_name': 'Тренер',
          'club_name': 'Жебе',
          'done_at': null,
        },
      ];
    });
    final task = CoachTask(
      id: 't1',
      clubId: 'club',
      studentId: 's1',
      kind: CoachTaskKind.result,
      arrows: 60,
      percent: 70,
      targetKey: 'jamby',
      comment: 'Без спешки',
      startsOn: DateTime(2026, 12, 17),
      dueOn: DateTime(2026, 12, 24),
    );
    await repo.saveTask(task);
    expect(sent!['starts_on'], '2026-12-17');
    expect(sent!['due_on'], '2026-12-24');
    final back = (await repo.myTasks()).single;
    expect(back.kind, CoachTaskKind.result);
    expect(back.percent, 70);
    expect(back.targetKey, 'jamby');
    expect(back.dueOn, DateTime(2026, 12, 24));
    expect(back.coachName, 'Тренер');
  });

  test('shares and students read their rows', () async {
    final repo = CoachRpcRepository(
      (fn, p) async => switch (fn) {
        'my_coach_shares' => [
          {'club_id': 'c', 'with_notes': true},
        ],
        _ => [
          {
            'user_id': 's1',
            'nysana_no': 'KZ-10002',
            'display_name': null,
            'with_notes': false,
          },
        ],
      },
    );
    expect(await repo.myShares(), {'c': true});
    final s = (await repo.students('c')).single;
    expect(s.label, 'KZ-10002');
  });
}
