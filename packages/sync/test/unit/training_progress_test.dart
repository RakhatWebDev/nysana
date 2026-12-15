import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/training_fake_server.dart';

const owner = 'u-a';

void main() {
  late ManualClock clock;
  late FakeTrainingServer server;
  late MemoryTrainingStore store;
  late TrainingDiary diary;

  // Понедельник, 14 декабря 2026, 10:00 по местному времени.
  final now = DateTime(2026, 12, 14, 10);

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

  /// A finished training [daysAgo] days before [now]: ends of [target] at
  /// its distance with [hits] per end, and an optional warm-up.
  Future<String> training(
    int daysAgo,
    String target,
    List<int> hits, {
    int warmup = 0,
    bool beforeCompetition = false,
    double? distanceM,
  }) async {
    clock.time = now.subtract(Duration(days: daysAgo));
    final setup = BlockSetup.forTarget(target);
    final id = await diary.startSession(
      first: warmup > 0
          ? BlockSetup(kind: BlockKind.count, disciplineKey: target)
          : null,
    );
    if (warmup > 0) {
      await diary.addArrows((await diary.session(id))!.current!.id, warmup);
    }
    final block = await diary.addBlock(
      id,
      distanceM == null ? setup : setup.copyWith(distanceM: () => distanceM),
    );
    for (final h in hits) {
      await diary.addEnd(block, hits: h);
    }
    await diary.finish(id, beforeCompetition: beforeCompetition);
    clock.time = now;
    return id;
  }

  test('volume: month, this week, warm-up', () async {
    await training(0, 'jamby', [4, 5], warmup: 10); // сегодня
    await training(2, 'jamby', [3]); // суббота прошлой недели
    await training(20, 'jamby', [5]); // ноябрь
    final p = await diary.progress();
    expect(p.month, DateTime(2026, 12));
    expect(p.monthArrows, 10 + 10 + 5);
    expect(p.monthWarmupArrows, 10);
    expect(p.weekArrows, 20);
    expect(p.weekSessions, 1);
    expect(p.goalShare, isNull);
  });

  test('a line per target and distance, % and change in 4 weeks', () async {
    // Прошлые 4 недели: 100 стрел Жамбы, 60 попаданий.
    await training(40, 'jamby', [for (var i = 0; i < 20; i++) 3]);
    // Последние 4 недели: 100 стрел, 72 попадания.
    await training(3, 'jamby', [for (var i = 0; i < 20; i++) i < 12 ? 4 : 3]);
    // Қалқан на 50 м — мало данных.
    await training(1, 'qalqan', [5, 6]);
    final p = await diary.progress();
    expect(p.lines, hasLength(2));
    final q = p.lines.first;
    expect(q.key.targetKey, 'qalqan');
    expect(q.key.distanceM, 50);
    expect(q.current.arrows, 18);
    expect(q.current.enough, isFalse);
    expect(q.delta, isNull);
    final j = p.lines.last;
    expect(j.key, const ProgressKey(targetKey: 'jamby', distanceM: 30));
    expect(j.current.percent, 72);
    expect(j.previous.percent, 60);
    expect(j.delta, 12);
    // График: 12 недель, текущая последняя.
    expect(j.weeks, hasLength(progressChartWeeks));
    expect(j.weeks.last.start, DateTime(2026, 12, 14));
    expect(j.weeks.last.tally.arrows, 0);
    expect(j.weeks[j.weeks.length - 2].tally.arrows, 100);
  });

  test('the same target at another distance is another line', () async {
    await training(1, 'jamby', [3], distanceM: 20);
    await training(2, 'jamby', [4]);
    final p = await diary.progress();
    expect([for (final l in p.lines) l.key.distanceM], [20, 30]);
  });

  test('Orta Asia: points and hits, and a line per stance', () async {
    clock.time = now.subtract(const Duration(days: 1));
    final id = await diary.startSession(
      first: BlockSetup.forTarget('orta_asia'),
    );
    final block = (await diary.session(id))!.current!.id;
    for (var i = 0; i < 4; i++) {
      await diary.addEnd(block, scores: [5, 4, 0, 0, 1, 2, 3]);
    }
    clock.time = now;
    final line = (await diary.progress()).lines.single;
    expect(line.current.arrows, 28);
    expect(line.current.hits, 20);
    expect(line.current.points, 60);
    expect(
      [for (final s in line.byStance) s.key.stance],
      [Stance.standing, Stance.turning],
    );
    expect(line.byStance.first.current.arrows, 21);
    expect(line.byStance.last.current.arrows, 7);

    // Своё положение у подхода идёт в своё положение.
    final firstEnd = (await diary.session(id))!.current!.ends.first.id;
    await diary.setEndStance(firstEnd, Stance.kneeling);
    final again = (await diary.progress()).lines.single;
    expect([for (final s in again.byStance) s.current.arrows], [14, 7, 7]);
  });

  test('only trainings before a competition', () async {
    await training(1, 'jamby', [5], beforeCompetition: true);
    await training(2, 'qalqan', [5]);
    final p = await diary.progress(filter: ProgressFilter.beforeCompetition);
    expect([for (final l in p.lines) l.key.targetKey], ['jamby']);
    // Объём — по всем.
    expect(p.monthArrows, 14);
  });

  test(
    'month goal: set, read, change, remove; it reaches the server',
    () async {
      await training(0, 'qalqan', [9, 9]);
      await diary.setMonthGoal(now, 3000);
      expect(await diary.monthGoal(DateTime(2026, 12, 31)), 3000);
      expect(await diary.monthGoal(DateTime(2026, 11, 30)), isNull);
      var p = await diary.progress();
      expect(p.monthGoal, 3000);
      expect(p.goalShare, closeTo(18 / 3000, 1e-9));
      await diary.setMonthGoal(now, 2000);
      expect(await diary.monthGoal(now), 2000);
      expect(() => diary.setMonthGoal(now, 0), throwsRangeError);

      final report = (await diary.sync())!;
      expect(report.rejected, isEmpty);

      await diary.setMonthGoal(now, null);
      p = await diary.progress();
      expect(p.monthGoal, isNull);
      // Снятую цель можно поставить снова.
      await diary.setMonthGoal(now, 2500);
      expect(await diary.monthGoal(now), 2500);
      expect((await diary.sync())!.rejected, isEmpty);
    },
  );

  test('repeat the last training: its plan, then its next blocks', () async {
    // Прошлая: разминка, Жамбы 30 м (без плана, 3 подхода), Қалқан 50 м.
    clock.time = now.subtract(const Duration(days: 1));
    final old = await diary.startSession(
      first: const BlockSetup(
        kind: BlockKind.count,
        disciplineKey: 'jamby',
        purpose: BlockPurpose.warmup,
      ),
    );
    await diary.addArrows((await diary.session(old))!.current!.id, 6);
    final j = await diary.addBlock(
      old,
      BlockSetup.forTarget('jamby').copyWith(plannedEnds: () => null),
    );
    for (final h in [3, 4, 5]) {
      await diary.addEnd(j, hits: h);
    }
    final q = await diary.addBlock(old, BlockSetup.forTarget('qalqan'));
    await diary.addEnd(q, hits: 7);
    await diary.finish(old);
    clock.time = now;

    final plan = await diary.lastPlan();
    expect(
      [for (final b in plan) b.kind],
      [BlockKind.count, BlockKind.ends, BlockKind.ends],
    );
    expect(plan[1].plannedEnds, 3);
    expect(plan[2].plannedEnds, 7);

    final id = await diary.startSession(first: plan.first);
    expect(await diary.nextSetup(id), plan[1]);
    await diary.addBlock(id, plan[1]);
    expect(await diary.nextSetup(id), plan[2]);
    await diary.addBlock(id, plan[2]);
    expect(await diary.nextSetup(id), isNull);

    // Сменил дистанцию по-своему — подсказки по плану больше нет.
    final other = await diary.startSession(first: plan.first);
    await diary.addBlock(other, BlockSetup.forTarget('puta'));
    expect(await diary.nextSetup(other), isNull);
  });

  test('grouping from the marked ends of a line', () async {
    clock.time = now.subtract(const Duration(days: 1));
    final id = await diary.startSession(first: BlockSetup.forTarget('jamby'));
    final block = (await diary.session(id))!.current!.id;
    for (var i = 0; i < 3; i++) {
      await diary.addEnd(
        block,
        hits: 4,
        marks: const [
          ArrowMark(-300, -300),
          ArrowMark(-400, -200),
          ArrowMark(-200, -400),
          ArrowMark(-300, -300),
          null,
        ],
      );
    }
    await diary.addEnd(block, hits: 5);
    await diary.finish(id);
    clock.time = now;
    final p = await diary.progress();
    final g = p.lines.single.grouping!;
    expect(g.points, hasLength(12));
    expect(g.misses, 3);
    expect(g.direction, GroupingDirection.downLeft);

    await training(0, 'qalqan', [5]);
    expect((await diary.progress()).lines.first.grouping, isNull);
  });
}
