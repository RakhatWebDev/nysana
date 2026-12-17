import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/training_fake_server.dart';

const owner = 'u-a';

void main() {
  late ManualClock clock;
  late FakeTrainingServer server;
  late MemoryTrainingStore store;
  late TrainingDiary diary;

  final now = DateTime(2026, 12, 17, 10);

  setUp(() {
    clock = ManualClock(now);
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
    );
  });
  tearDown(() async {
    await diary.close();
    await store.close();
  });

  Future<String> training(
    int daysAgo,
    String target,
    List<int> hits, {
    double? distanceM,
  }) async {
    clock.time = now.subtract(Duration(days: daysAgo));
    final setup = BlockSetup.forTarget(target);
    final id = await diary.startSession();
    final block = await diary.addBlock(
      id,
      distanceM == null ? setup : setup.copyWith(distanceM: () => distanceM),
    );
    for (final h in hits) {
      await diary.addEnd(block, hits: h);
    }
    await diary.finish(id);
    clock.time = now;
    return id;
  }

  test('the best standard round per target', () async {
    await training(5, 'jamby', [4, 4, 4, 4, 4]); // 20
    final best = await training(3, 'jamby', [5, 5, 4, 4, 4]); // 22
    await training(1, 'jamby', [5, 5, 5, 5, 5, 5]); // 6 ends: not standard
    await training(1, 'jamby', [5, 5, 5, 5, 5], distanceM: 20); // 20 m
    await training(1, 'qalqan', [9, 9]); // short round
    final r = await diary.personalRecords();
    expect(r, hasLength(1));
    expect(r.single.target.key, 'jamby');
    expect(r.single.self?.points, 22);
    expect(r.single.self?.max, 25);
    expect(r.single.self?.sessionId, best);
    expect(r.single.club, isNull);
    expect(r.single.best?.trust, RecordTrust.self);
  });

  test('an equal result later does not take the record', () async {
    final first = await training(4, 'jamby', [5, 5, 4, 4, 4]);
    await training(2, 'jamby', [4, 4, 4, 5, 5]);
    final r = await diary.personalRecords();
    expect(r.single.self?.sessionId, first);
  });

  test('standardRoundMax', () {
    expect(standardRoundMax(targetOf('qalqan_tr')!), 126);
    expect(standardRoundMax(targetOf('orta_asia')!), 315);
  });
}
