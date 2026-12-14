import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/training_fake_server.dart';

const owner = 'u-member';

void main() {
  late ManualClock clock;
  late FakeTrainingServer server;
  late TrainingDiary diary;
  var seq = 1000;

  void put(String table, Map<String, Object?> row) {
    server.of(owner)[(table, row['id']! as String)] = {
      ...row,
      'origin_comp_id': 'comp-1',
      'client_updated_at': '2026-12-21T15:00:00.000Z',
      'server_seq': ++seq,
    };
  }

  setUp(() async {
    clock = ManualClock(DateTime.utc(2026, 12, 21, 16));
    server = FakeTrainingServer(clock);
    final store = MemoryTrainingStore();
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
    // The copy the server laid out after «Завершить»: the qualification
    // and a won final.
    put('sessions', {
      'id': 's1',
      'started_at': '2026-12-21T13:00:00.000Z',
      'ended_at': '2026-12-21T15:00:00.000Z',
      'place': 'Жебе',
      'stats_hidden': false,
    });
    put('blocks', {
      'id': 'b1',
      'session_id': 's1',
      'position': 1,
      'kind': 'ends',
      'purpose': 'work',
      'discipline_key': 'jamby',
      'distance_m': 30,
      'scoring': 'hits',
      'arrows_per_end': 5,
      'planned_ends': 1,
    });
    put('ends', {
      'id': 'e1',
      'block_id': 'b1',
      'position': 1,
      'arrows': 5,
      'hits': 4,
    });
    put('blocks', {
      'id': 'b2',
      'session_id': 's1',
      'position': 2,
      'kind': 'match',
      'purpose': 'work',
      'discipline_key': 'jamby',
      'distance_m': 30,
      'scoring': 'hits',
      'arrows_per_end': 5,
      'planned_ends': 3,
      'opponent_kind': 'person',
      'opponent_name': 'Рахат',
      'start_diff': 0,
    });
    for (var i = 1; i <= 3; i++) {
      put('ends', {
        'id': 'm$i',
        'block_id': 'b2',
        'position': i,
        'arrows': 5,
        'hits': 3,
        'opponent_hits': 2,
      });
    }
    await diary.sync();
  });

  test('a copy counts in «Мой прогресс» and «Матчи», read-only', () async {
    final s = (await diary.session('s1'))!;
    expect(s.session.readOnly, isTrue);
    expect(s.session.originCompId, 'comp-1');
    expect((await diary.progress()).monthArrows, 5 + 15);

    final stats = computeMatchStats([
      for (final x in await diary.sessions()) x.view,
    ]);
    expect(stats.wins, 1);

    await expectLater(
      diary.addEnd('b1', hits: 5),
      throwsA(isA<TrainingReadOnly>()),
    );
    await expectLater(
      diary.deleteSession('s1'),
      throwsA(isA<TrainingReadOnly>()),
    );
    expect(await diary.lastPlan(), isEmpty);
  });

  test('«Не учитывать в статистике» hides it from both', () async {
    await diary.setStatsHidden('s1', true);
    expect((await diary.progress()).monthArrows, 0);
    final stats = computeMatchStats([
      for (final x in await diary.sessions()) x.view,
    ]);
    expect(stats.wins, 0);
    await diary.sync();
    expect(server.of(owner)[('sessions', 's1')]!['stats_hidden'], isTrue);
  });
}
