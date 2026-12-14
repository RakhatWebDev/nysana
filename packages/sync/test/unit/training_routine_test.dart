import 'package:drift/native.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/training_fake_server.dart';

const owner = 'u-a';

void main() {
  late ManualClock clock;
  late FakeTrainingServer server;
  late TrainingStore store;
  late TrainingDiary diary;
  var n = 0;

  for (final (name, make) in [
    ('memory', () async => MemoryTrainingStore() as TrainingStore),
    ('drift', () async => DriftTrainingStore.open(NativeDatabase.memory())),
  ]) {
    group('$name store', () {
      setUp(() async {
        n = 0;
        clock = ManualClock(DateTime.utc(2026, 12, 16, 5));
        server = FakeTrainingServer(clock);
        store = await make();
        diary = TrainingDiary(
          ownerId: owner,
          store: store,
          channel: TrainingChannel(
            ownerId: owner,
            store: store,
            transport: server,
            clock: clock,
          ),
          autoSync: false,
          clock: clock,
          newId: () => 'id-${(++n).toString().padLeft(3, '0')}',
        );
      });
      tearDown(() async {
        await diary.close();
        await store.close();
      });

      const steps = [
        RoutineStep(title: 'Стойка', seconds: 3),
        RoutineStep(title: 'Хват'),
        RoutineStep(title: 'Дыхание', seconds: 4),
      ];

      test('no routine until one is saved', () async {
        expect(await diary.routine(), isNull);
      });

      test('a saved routine is read back', () async {
        await diary.saveRoutine(steps, '  Одна стрела  ');
        final r = (await diary.routine())!;
        expect(r.steps, steps);
        expect(r.anchorPhrase, 'Одна стрела');
      });

      test('saving again keeps the same row', () async {
        await diary.saveRoutine(steps, null);
        final id = (await diary.routine())!.id;
        clock.advance(const Duration(minutes: 1));
        await diary.saveRoutine(steps.take(2).toList(), 'Дальше');
        final r = (await diary.routine())!;
        expect(r.id, id);
        expect(r.steps, hasLength(2));
        expect(r.anchorPhrase, 'Дальше');
        expect([
          for (final x in await store.rows(owner, TrainingTable.routines)) x,
        ], hasLength(1));
      });

      test('0 or 9 steps, an empty title or 0 s are refused', () async {
        expect(() => diary.saveRoutine(const [], null), throwsArgumentError);
        expect(
          () => diary.saveRoutine([
            for (var i = 1; i <= 9; i++) RoutineStep(title: 'Шаг $i'),
          ], null),
          throwsArgumentError,
        );
        expect(
          () => diary.saveRoutine(const [RoutineStep(title: '  ')], null),
          throwsArgumentError,
        );
        expect(
          () => diary.saveRoutine(const [
            RoutineStep(title: 'Стойка', seconds: 0),
          ], null),
          throwsArgumentError,
        );
        expect(await diary.routine(), isNull);
      });

      test('the routine goes to the server under routines', () async {
        await diary.saveRoutine(steps, 'Одна стрела');
        final id = (await diary.routine())!.id;
        final report = (await diary.sync())!;
        expect(report.rejected, isEmpty);
        final row = server.of(owner)[('routines', id)]!;
        expect(row['anchor_phrase'], 'Одна стрела');
        expect(row['steps'], [
          {'title': 'Стойка', 'seconds': 3},
          {'title': 'Хват', 'seconds': null},
          {'title': 'Дыхание', 'seconds': 4},
        ]);
      });
    });
  }
}
