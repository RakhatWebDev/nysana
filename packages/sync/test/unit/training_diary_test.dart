import 'dart:async';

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

  TrainingDiary open(TrainingStore s) => TrainingDiary(
    ownerId: owner,
    store: s,
    channel: TrainingChannel(
      ownerId: owner,
      store: s,
      transport: server,
      clock: clock,
    ),
    autoSync: false,
    clock: clock,
    newId: () => 'id-${(++n).toString().padLeft(3, '0')}',
  );

  for (final (name, make) in [
    ('memory', () async => MemoryTrainingStore() as TrainingStore),
    ('drift', () async => DriftTrainingStore.open(NativeDatabase.memory())),
  ]) {
    group('$name store', () {
      setUp(() async {
        n = 0;
        clock = ManualClock(DateTime.utc(2026, 12, 12, 5));
        server = FakeTrainingServer(clock);
        store = await make();
        diary = open(store);
      });
      tearDown(() async {
        await diary.close();
        await store.close();
      });

      test('Rakhat\'s example: warm-up, Jamby 30 m 5×5, Qalqan 50 m', () async {
        final id = await diary.startSession(
          first: const BlockSetup(
            kind: BlockKind.count,
            disciplineKey: 'jamby',
            distanceM: 30,
            purpose: BlockPurpose.warmup,
          ),
        );
        var view = (await diary.session(id))!;
        final warm = view.current!;
        await diary.addArrows(warm.id, 5);
        await diary.addArrows(warm.id, 5);
        await diary.addArrows(warm.id, 2);

        final jamby = await diary.addBlock(
          id,
          const BlockSetup(
            kind: BlockKind.ends,
            disciplineKey: 'jamby',
            distanceM: 30,
            arrowsPerEnd: 5,
            plannedEnds: 5,
          ),
        );
        for (final h in [4, 3, 5, 4, 4]) {
          await diary.addEnd(jamby, hits: h);
        }
        final qalqan = await diary.addBlock(
          id,
          const BlockSetup(
            kind: BlockKind.ends,
            disciplineKey: 'qalqan',
            distanceM: 50,
            arrowsPerEnd: 9,
            plannedEnds: 5,
          ),
        );
        for (final h in [6, 7, 5]) {
          await diary.addEnd(qalqan, hits: h);
        }

        view = (await diary.session(id))!;
        expect(view.blocks.map((b) => b.position), [1, 2, 3]);
        expect(view.blocks[0].arrows, 12);
        expect(view.blocks[1].points, 20);
        expect(view.blocks[1].maxPoints, 25);
        expect(view.blocks[2].ends.map((e) => e.hits), [6, 7, 5]);
        expect(view.arrows, 12 + 25 + 27);
        expect(view.session.active, isTrue);
        expect((await diary.activeSession())!.id, id);

        clock.advance(const Duration(hours: 2));
        await diary.finish(id, moodAfter: 4, note: '  50 м ровнее  ');
        view = (await diary.session(id))!;
        expect(view.session.active, isFalse);
        expect(view.session.endedAt, DateTime.utc(2026, 12, 12, 7));
        expect(view.session.moodAfter, 4);
        expect(view.session.note, '50 м ровнее');
        expect(await diary.activeSession(), isNull);

        // Всё уходит на сервер одной отправкой.
        final report = (await diary.sync())!;
        expect(report.rejected, isEmpty);
        expect(report.pushed, 1 + 3 + 8);
        expect(diary.syncState.pending, 0);
      });

      test('«Повторить» sends the rejected rows again', () async {
        await diary.startSession();
        server.rejectTables[TrainingTable.sessions.wire] = 'training_invalid';
        await diary.sync();
        expect(diary.syncState.rejected, 1);
        expect(diary.syncState.allSent, isFalse);
        server.rejectTables.clear();
        await diary.sync();
        expect(diary.syncState.rejected, 1, reason: 'not sent by itself');
        await diary.retryRejected();
        expect(diary.syncState.rejected, 0);
        expect(diary.syncState.allSent, isTrue);
      });

      test('without a profile the diary waits and says why', () async {
        await diary.startSession();
        server.pushError = const TrainingNeedsProfile();
        await diary.sync();
        expect(diary.syncState.needsProfile, isTrue);
        expect(diary.syncState.pending, 1);
        server.pushError = null;
        await diary.sync(now: true);
        expect(diary.syncState.needsProfile, isFalse);
        expect(diary.syncState.allSent, isTrue);
      });

      test('an unexpected server error is retried, not thrown', () async {
        await diary.startSession();
        server.pushError = const FormatException('surprise');
        final r = (await diary.sync())!;
        expect(r.offline, isTrue);
        expect(r.error!.$1, isFormatException);
        expect(diary.syncState.syncing, isFalse);
        server.pushError = null;
        await diary.sync(now: true);
        expect(diary.syncState.allSent, isTrue);
      });

      test('«now» does not wait after a failure', () async {
        await diary.startSession();
        server.offline = true;
        await diary.sync();
        expect(diary.syncState.offline, isTrue);
        server.offline = false;
        expect((await diary.sync())!.offline, isTrue);
        expect((await diary.sync(now: true))!.offline, isFalse);
        expect(diary.syncState.allSent, isTrue);
      });

      test('zones: scores per arrow, fix an end, delete an end', () async {
        final id = await diary.startSession(
          first: const BlockSetup(
            kind: BlockKind.ends,
            distanceM: 18,
            scoring: Scoring.zones,
            arrowsPerEnd: 3,
          ),
        );
        final block = (await diary.session(id))!.current!.id;
        final e1 = await diary.addEnd(block, scores: [10, 9, 0]);
        final e2 = await diary.addEnd(block, scores: [8, 8, 7]);
        await diary.updateEnd(e1, scores: [10, 9, 9]);
        await diary.deleteEnd(e2);
        final b = (await diary.session(id))!.current!;
        expect(b.ends.single.scores, [10, 9, 9]);
        expect(b.points, 28);
        expect(b.maxPoints, 30);
        expect(() => diary.addEnd(block, hits: 2), throwsArgumentError);
        expect(() => diary.addEnd(block, scores: [11]), throwsArgumentError);
      });

      test(
        'Turkish Qalqan: the setup comes from the target, zones 0-2',
        () async {
          final id = await diary.startSession(
            first: BlockSetup.forTarget('qalqan_tr'),
          );
          final b0 = (await diary.session(id))!.current!;
          expect(b0.scoring, Scoring.zones);
          expect(b0.arrowsPerEnd, 9);
          expect(b0.distanceM, 50);
          expect(b0.plannedEnds, 7);
          expect(b0.zones, [0, 1, 2]);
          await diary.addEnd(b0.id, scores: [2, 1, 0, 2, 2, 1, 1, 0, 2]);
          final b = (await diary.session(id))!.current!;
          expect(b.points, 11);
          expect(b.hits, 7);
          expect(b.maxPoints, 18);
          expect(b.scored, isTrue);
          expect(
            () => diary.addEnd(b.id, scores: [3, 1, 0, 2, 2, 1, 1, 0, 2]),
            throwsArgumentError,
          );
        },
      );

      test('Orta Asia: zones 0-5, stances by three ends', () async {
        final id = await diary.startSession(
          first: BlockSetup.forTarget('orta_asia'),
        );
        final b0 = (await diary.session(id))!.current!;
        expect(b0.arrowsPerEnd, 7);
        expect(b0.distanceM, 40);
        expect(b0.plannedEnds, 9);
        expect(b0.maxPoints, 0);
        await diary.addEnd(b0.id, scores: [5, 5, 4, 0, 3, 2, 1]);
        final b = (await diary.session(id))!.current!;
        expect(b.points, 20);
        expect(b.hits, 6);
        expect(b.maxPoints, 35);
        expect(
          [for (var i = 1; i <= 10; i++) b.stanceAt(i)],
          [
            Stance.standing,
            Stance.standing,
            Stance.standing,
            Stance.turning,
            Stance.turning,
            Stance.turning,
            Stance.kneeling,
            Stance.kneeling,
            Stance.kneeling,
            Stance.standing,
          ],
        );
        expect(() => diary.addEnd(b.id, scores: [6]), throwsArgumentError);
      });

      test('Orta Asia: an own stance sticks until changed', () async {
        final id = await diary.startSession(
          first: BlockSetup.forTarget('orta_asia'),
        );
        final block = (await diary.session(id))!.current!.id;
        final e1 = await diary.addEnd(block, scores: [1]);
        var b = (await diary.session(id))!.current!;
        expect(b.ends.single.stance, isNull);
        expect(b.stanceOf(b.ends.single), Stance.standing);
        expect(b.nextStance, Stance.standing);

        // Тренирует только разворот: выбранное держится.
        await diary.addEnd(block, scores: [2], stance: Stance.turning);
        b = (await diary.session(id))!.current!;
        expect(b.stanceOf(b.ends.last), Stance.turning);
        expect(b.nextStance, Stance.turning);

        // Правка положения записанного подхода и сброс к шаблону.
        await diary.setEndStance(e1, Stance.kneeling);
        b = (await diary.session(id))!.current!;
        expect(b.stanceOf(b.ends.first), Stance.kneeling);
        await diary.setEndStance(e1, null);
        b = (await diary.session(id))!.current!;
        expect(b.stanceOf(b.ends.first), Stance.standing);
        expect(b.ends.first.scores, [1]);

        final report = (await diary.sync())!;
        expect(report.rejected, isEmpty);
      });

      test('marks: optional, kept on edits, trimmed to the arrows', () async {
        final id = await diary.startSession(
          first: BlockSetup.forTarget('jamby'),
        );
        final block = (await diary.session(id))!.current!.id;
        final e1 = await diary.addEnd(
          block,
          hits: 3,
          marks: const [ArrowMark(0, 0), null, ArrowMark(120, -340)],
        );
        final e2 = await diary.addEnd(block, hits: 5);
        var b = (await diary.session(id))!.current!;
        expect(b.ends.first.marks, const [
          ArrowMark(0, 0),
          null,
          ArrowMark(120, -340),
        ]);
        expect(b.ends.first.hits, 3);
        expect(b.ends.last.marks, isNull);

        // A fixed score keeps the marks; marks added to an end later.
        await diary.updateEnd(e1, hits: 4);
        await diary.setEndMarks(e2, [
          for (var i = 0; i < 7; i++) ArrowMark(i, i),
        ]);
        b = (await diary.session(id))!.current!;
        expect(b.ends.first.marks, hasLength(3));
        expect(b.ends.first.hits, 4);
        expect(b.ends.last.marks, hasLength(5));

        await diary.setEndMarks(e1, null);
        b = (await diary.session(id))!.current!;
        expect(b.ends.first.marks, isNull);
        expect((await diary.sync())!.rejected, isEmpty);
      });

      test('no stance on targets without stances', () async {
        final id = await diary.startSession(
          first: BlockSetup.forTarget('jamby'),
        );
        final b = (await diary.session(id))!.current!;
        expect(b.nextStance, isNull);
      });

      test('a catalogue target overrides the chosen scoring', () async {
        final id = await diary.startSession(
          first: const BlockSetup(
            kind: BlockKind.ends,
            disciplineKey: 'puta',
            scoring: Scoring.zones,
            arrowsPerEnd: 9,
          ),
        );
        final b = (await diary.session(id))!.current!;
        expect(b.scoring, Scoring.hits);
        expect(b.stanceAt(1), isNull);
      });

      test('own target: a name, hits only by default', () async {
        final id = await diary.startSession(
          first: const BlockSetup(
            kind: BlockKind.ends,
            disciplineLabel: '  Щит 1 м  ',
            distanceM: 20,
          ),
        );
        final b = (await diary.session(id))!.current!;
        expect(b.disciplineKey, isNull);
        expect(b.disciplineLabel, 'Щит 1 м');
        expect(b.setup.disciplineLabel, 'Щит 1 м');
        expect(b.scoring, Scoring.hits);
        expect(
          BlockSetup(kind: BlockKind.ends, disciplineLabel: 'x' * 101).error,
          'label',
        );
      });

      test('old zones blocks on a hits target keep scores 0-10', () async {
        // Как писал T15: Жамбы со счётом «очки 1–10».
        final id = await diary.startSession();
        await store.writeLocal(
          owner,
          TrainingRow(
            table: TrainingTable.blocks,
            data: {
              'id': 'old-block',
              'session_id': id,
              'position': 1,
              'kind': 'ends',
              'purpose': 'work',
              'discipline_key': 'jamby',
              'scoring': 'zones',
              'arrows_per_end': 3,
              'client_updated_at': '2026-12-12T05:00:00.000Z',
            },
          ),
        );
        await diary.addEnd('old-block', scores: [10, 7, 0]);
        final b = (await diary.session(id))!.current!;
        expect(b.zones, legacyZones);
        expect(b.points, 17);
        expect(b.maxPoints, 30);
        // «Как в прошлый раз» с такого блока даёт уже попадания.
        final next = await diary.addBlock(id, b.setup);
        final nb = (await diary.session(
          id,
        ))!.blocks.firstWhere((x) => x.id == next);
        expect(nb.scoring, Scoring.hits);
      });

      test('hits are bounded by the arrows of the end', () async {
        final id = await diary.startSession(
          first: const BlockSetup(kind: BlockKind.ends, arrowsPerEnd: 5),
        );
        final block = (await diary.session(id))!.current!.id;
        expect(() => diary.addEnd(block, hits: 6), throwsRangeError);
        expect(() => diary.addEnd(block, scores: [1]), throwsArgumentError);
      });

      test('count blocks never go below zero', () async {
        final id = await diary.startSession(
          first: const BlockSetup(kind: BlockKind.count),
        );
        final block = (await diary.session(id))!.current!.id;
        await diary.addArrows(block, 3);
        await diary.addArrows(block, -10);
        expect((await diary.session(id))!.current!.arrows, 0);
      });

      test('finish drops blocks with no arrows and keeps the rest', () async {
        final id = await diary.startSession(
          first: const BlockSetup(kind: BlockKind.ends, plannedEnds: 10),
        );
        final first = (await diary.session(id))!.current!.id;
        await diary.addEnd(first, hits: 3);
        await diary.addBlock(id, const BlockSetup(kind: BlockKind.ends));
        await diary.finish(
          id,
          beforeCompetition: true,
          competitionLabel: 'ALTYN ORDA',
        );
        final view = (await diary.session(id))!;
        expect(view.blocks.map((b) => b.id), [first]);
        expect(view.session.beforeCompetition, isTrue);
        expect(view.session.competitionLabel, 'ALTYN ORDA');
        expect((await diary.sync())!.rejected, isEmpty);
      });

      test('no competition label without «before competition»', () async {
        final id = await diary.startSession();
        await diary.finish(id, competitionLabel: 'x');
        expect((await diary.session(id))!.session.competitionLabel, isNull);
      });

      test(
        'sessions are newest first; delete removes one with its rows',
        () async {
          final a = await diary.startSession(
            first: const BlockSetup(kind: BlockKind.ends),
          );
          await diary.addEnd((await diary.session(a))!.current!.id, hits: 1);
          clock.advance(const Duration(hours: 6));
          final b = await diary.startSession();
          expect((await diary.sessions()).map((s) => s.session.id), [b, a]);
          await diary.deleteSession(a);
          expect((await diary.sessions()).map((s) => s.session.id), [b]);
          expect(await diary.session(a), isNull);
          expect(await store.rows(owner, TrainingTable.ends), isEmpty);
        },
      );

      test('last setup prefers the latest block with ends', () async {
        expect(await diary.lastSetup(), isNull);
        final id = await diary.startSession(
          first: const BlockSetup(
            kind: BlockKind.ends,
            disciplineKey: 'qalqan',
            distanceM: 50,
            arrowsPerEnd: 9,
            plannedEnds: 5,
          ),
        );
        await diary.addBlock(
          id,
          const BlockSetup(
            kind: BlockKind.count,
            purpose: BlockPurpose.technique,
          ),
        );
        expect(
          await diary.lastSetup(),
          const BlockSetup(
            kind: BlockKind.ends,
            disciplineKey: 'qalqan',
            distanceM: 50,
            arrowsPerEnd: 9,
            purpose: BlockPurpose.work,
          ),
        );
      });

      test(
        'offline: nothing is lost, sent later; changes are announced',
        () async {
          var events = 0;
          final sub = diary.changes.listen((_) => events++);
          server.offline = true;
          final id = await diary.startSession(
            first: const BlockSetup(kind: BlockKind.ends),
          );
          await diary.addEnd((await diary.session(id))!.current!.id, hits: 2);
          final r1 = (await diary.sync())!;
          expect(r1.offline, isTrue);
          expect(diary.syncState.offline, isTrue);
          expect(diary.syncState.pending, 3);

          server.offline = false;
          clock.advance(const Duration(minutes: 1));
          final r2 = (await diary.sync())!;
          expect(r2.pushed, 3);
          expect(diary.syncState.pending, 0);
          expect(diary.syncState.offline, isFalse);
          await Future<void>.delayed(Duration.zero);
          expect(events, greaterThanOrEqualTo(2));
          await sub.cancel();

          // Второй телефон того же владельца получает тренировку целиком.
          final phone2 = MemoryTrainingStore();
          final diary2 = open(phone2);
          await diary2.sync();
          final got = (await diary2.session(id))!;
          expect(got.current!.ends.single.hits, 2);
          await diary2.close();
        },
      );

      test('a bad setup is refused before anything is written', () {
        expect(
          () => diary.startSession(
            first: const BlockSetup(kind: BlockKind.ends, arrowsPerEnd: 37),
          ),
          throwsArgumentError,
        );
        expect(
          const BlockSetup(kind: BlockKind.count, distanceM: 151).error,
          'distance',
        );
      });
    });
  }

  test('an edit made while a sync runs goes out by itself', () async {
    final clock = ManualClock(DateTime.utc(2026, 12, 12, 5));
    final server = FakeTrainingServer(clock);
    final slow = _SlowPull(server);
    final store = MemoryTrainingStore();
    final diary = TrainingDiary(
      ownerId: owner,
      store: store,
      channel: TrainingChannel(
        ownerId: owner,
        store: store,
        transport: slow,
        clock: clock,
      ),
      syncDelay: const Duration(milliseconds: 10),
      clock: clock,
    );
    addTearDown(diary.close);
    final running = diary.sync();
    await slow.started.future;
    await diary.startSession();
    // The edit's own timer fires while the sync still runs.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(server.pushCalls, 0);
    slow.go.complete();
    await running;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(server.pushCalls, 1);
    expect(diary.syncState.allSent, isTrue);
  });
}

/// Holds the first pull until [go].
final class _SlowPull implements TrainingTransport {
  _SlowPull(this.server);

  final FakeTrainingServer server;
  final started = Completer<void>();
  final go = Completer<void>();

  @override
  Future<Map<String, Object?>> pull(String o, int after, int limit) async {
    if (!started.isCompleted) started.complete();
    await go.future;
    return server.pull(o, after, limit);
  }

  @override
  Future<Map<String, Object?>> push(
    String o,
    Map<String, List<Map<String, Object?>>> changes,
  ) => server.push(o, changes);
}
