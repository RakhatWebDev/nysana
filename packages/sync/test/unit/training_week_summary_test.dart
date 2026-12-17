import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/training_fake_server.dart';

const owner = 'u-a';

void main() {
  late ManualClock clock;
  late FakeTrainingServer server;
  late MemoryTrainingStore store;
  late TrainingDiary diary;

  // Четверг, 17 декабря 2026, 18:00 по местному времени; неделя с 14-го.
  final now = DateTime(2026, 12, 17, 18);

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

  /// A finished training at [at]: ends of [target] with [hits] per end and
  /// an optional warm-up.
  Future<String> training(
    DateTime at,
    String target,
    List<int> hits, {
    int warmup = 0,
  }) async {
    clock.time = at;
    final id = await diary.startSession(
      first: warmup > 0
          ? BlockSetup(kind: BlockKind.count, disciplineKey: target)
          : null,
    );
    if (warmup > 0) {
      await diary.addArrows((await diary.session(id))!.current!.id, warmup);
    }
    final block = await diary.addBlock(id, BlockSetup.forTarget(target));
    for (final h in hits) {
      await diary.addEnd(block, hits: h);
    }
    await diary.finish(id);
    clock.time = now;
    return id;
  }

  test('an empty week', () async {
    final w = await diary.weekSummary();
    expect(w.isEmpty, isTrue);
    expect(w.start, DateTime(2026, 12, 14));
    expect(w.lines, isEmpty);
    expect(w.top, isNull);
  });

  test('arrows, trainings and hit % against last week', () async {
    // This week: 6 ends × 5 = 30 arrows, 18 hits (60 %), + 10 warm-up.
    await training(DateTime(2026, 12, 14, 19), 'jamby', [3, 3, 3], warmup: 10);
    await training(DateTime(2026, 12, 16, 19), 'jamby', [3, 3, 3]);
    // Last week (Sunday evening): 30 arrows, 15 hits (50 %).
    await training(DateTime(2026, 12, 13, 21), 'jamby', [2, 3, 2, 3, 2, 3]);
    // Two weeks ago: outside both.
    await training(DateTime(2026, 12, 3, 19), 'jamby', [5, 5, 5, 5]);

    final w = await diary.weekSummary();
    expect(w.arrows, 40);
    expect(w.sessions, 2);
    expect(w.previousArrows, 30);
    final line = w.top!;
    expect(line.key.targetKey, 'jamby');
    expect(line.current.arrows, 30);
    expect(line.current.percent, 60);
    expect(line.previous.percent, 50);
    expect(line.delta, 10);
  });

  test('no delta when a week has too few arrows', () async {
    await training(DateTime(2026, 12, 15, 19), 'jamby', [3, 3, 3, 3, 3]);
    await training(DateTime(2026, 12, 10, 19), 'jamby', [2, 2]); // 10 arrows
    final w = await diary.weekSummary();
    expect(w.top!.previous.arrows, 10);
    expect(w.top!.delta, isNull);
  });

  test('lines by arrows, most first; hidden trainings left out', () async {
    await training(DateTime(2026, 12, 15, 19), 'jamby', [3]);
    await training(DateTime(2026, 12, 15, 20), 'qalqan', [3, 3, 3]);
    final hidden = await training(DateTime(2026, 12, 16, 19), 'puta', [
      1,
      1,
      1,
      1,
    ]);
    await diary.setStatsHidden(hidden, true);
    final w = await diary.weekSummary();
    expect([for (final l in w.lines) l.key.targetKey], ['qalqan', 'jamby']);
  });

  test('finished matches of the week', () async {
    clock.time = DateTime(2026, 12, 15, 19);
    final s = await diary.startSession();
    final m = await diary.addMatch(
      s,
      MatchSetup(
        block: BlockSetup.forTarget('jamby').copyWith(plannedEnds: () => null),
        opponent: OpponentKind.person,
        opponentName: 'Ерлан',
        startDiff: 0,
      ),
    );
    for (final (me, them) in [(4, 2), (3, 3), (5, 1)]) {
      await diary.addMatchEnd(m, hits: me, opponentHits: them);
    }
    await diary.finish(s);
    clock.time = now;
    final w = await diary.weekSummary();
    expect(w.matches, 1);
    expect(w.matchWins, 1);
  });

  group('nextWeeklySummaryAt', () {
    test('Monday before nine: today', () {
      expect(
        nextWeeklySummaryAt(DateTime(2026, 12, 14, 8, 59)),
        DateTime(2026, 12, 14, 9),
      );
    });
    test('Monday at nine or later: next Monday', () {
      expect(
        nextWeeklySummaryAt(DateTime(2026, 12, 14, 9)),
        DateTime(2026, 12, 21, 9),
      );
    });
    test('Sunday night: the next morning', () {
      expect(
        nextWeeklySummaryAt(DateTime(2026, 12, 20, 23, 30)),
        DateTime(2026, 12, 21, 9),
      );
    });
  });
}
