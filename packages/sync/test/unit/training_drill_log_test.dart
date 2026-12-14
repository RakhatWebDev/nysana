import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/training_fake_server.dart';

const owner = 'u-a';

void main() {
  late ManualClock clock;
  late FakeTrainingServer server;
  late MemoryTrainingStore store;
  late TrainingDiary diary;
  var n = 0;

  setUp(() {
    n = 0;
    clock = ManualClock(DateTime(2026, 12, 17, 10));
    server = FakeTrainingServer(clock);
    store = MemoryTrainingStore();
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
  tearDown(() => diary.close());

  test('«Сделал» is kept with the day and the training', () async {
    final s = await diary.startSession();
    await diary.logDrill('box_breathing');
    clock.advance(const Duration(days: 1));
    await diary.logDrill('pyramid', sessionId: s);
    final log = await diary.drillLog();
    expect([for (final e in log) e.drillId], ['pyramid', 'box_breathing']);
    expect(log.first.sessionId, s);
    expect(log.first.doneOn, DateTime(2026, 12, 18));
    expect(log.last.sessionId, isNull);
  });

  test('since a day', () async {
    await diary.logDrill('box_breathing');
    clock.advance(const Duration(days: 3));
    await diary.logDrill('pyramid');
    final log = await diary.drillLog(since: DateTime(2026, 12, 19));
    expect([for (final e in log) e.drillId], ['pyramid']);
  });

  test('a bad drill id is refused on the phone', () async {
    expect(() => diary.logDrill('Box Breathing'), throwsArgumentError);
    expect(await diary.drillLog(), isEmpty);
  });

  test('it goes to the server under drill_log', () async {
    final id = await diary.logDrill('reset_30');
    expect((await diary.sync())!.rejected, isEmpty);
    final row = server.of(owner)[('drill_log', id)]!;
    expect(row['drill_id'], 'reset_30');
    expect(row['done_on'], '2026-12-17');
  });
}
