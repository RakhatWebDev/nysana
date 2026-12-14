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
    clock = ManualClock(DateTime.utc(2026, 12, 18, 5));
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
  tearDown(() async {
    await diary.close();
    await store.close();
  });

  BlockSetup jamby() => BlockSetup.forTarget('jamby');

  /// A three-end Жамбы match; [ends] are (mine, theirs) per end.
  Future<String> match(
    String session,
    List<(int, int)> ends, {
    OpponentKind opponent = OpponentKind.person,
    int startDiff = 0,
    MatchSide? shootoff,
  }) async {
    final m = await diary.addMatch(
      session,
      MatchSetup(
        block: jamby().copyWith(plannedEnds: () => null),
        opponent: opponent,
        opponentName: opponent == OpponentKind.person ? 'Ерлан' : null,
        scenario: opponent == OpponentKind.virtual ? MatchScenario.even : null,
        level: opponent == OpponentKind.virtual ? 0.6 : null,
        startDiff: startDiff,
      ),
    );
    for (final (me, them) in ends) {
      await diary.addMatchEnd(m, hits: me, opponentHits: them);
    }
    if (shootoff != null) await diary.setShootoffWinner(m, shootoff);
    return m;
  }

  group('mood 1–5', () {
    test('before at the start, after at the finish', () async {
      final s = await diary.startSession(first: jamby(), moodBefore: 3);
      var info = (await diary.session(s))!.session;
      expect(info.moodBefore, 3);
      expect(info.moodAfter, isNull);

      await diary.setMoodBefore(s, 4);
      await diary.finish(s, moodAfter: 5);
      info = (await diary.session(s))!.session;
      expect(info.moodBefore, 4);
      expect(info.moodAfter, 5);
      expect(info.row.data.containsKey('mood'), isFalse);

      await diary.sync();
      expect(server.of(owner)[('sessions', s)]!['mood_before'], 4);
      expect(server.of(owner)[('sessions', s)]!['mood_after'], 5);
    });

    test('an old session with mood bad reads as 2 after', () async {
      await store.writeLocal(
        owner,
        TrainingRow(
          table: TrainingTable.sessions,
          data: {
            'id': 'old',
            'started_at': '2026-12-12T05:00:00Z',
            'ended_at': '2026-12-12T06:00:00Z',
            'mood': 'bad',
            'client_updated_at': '2026-12-12T06:00:00Z',
          },
        ),
      );
      final info = (await diary.session('old'))!.session;
      expect(info.moodAfter, 2);
      expect(info.moodBefore, isNull);
      expect(info.mood, Mood.bad);
    });

    test('outside 1..5 is refused', () async {
      expect(() => diary.startSession(moodBefore: 0), throwsRangeError);
      final s = await diary.startSession();
      expect(() => diary.setMoodBefore(s, 6), throwsRangeError);
      expect(() => diary.finish(s, moodAfter: 0), throwsRangeError);
      await diary.setMoodBefore(s, null);
      expect((await diary.session(s))!.session.moodBefore, isNull);
    });
  });

  test('a training cannot start with a bare match block', () async {
    await expectLater(
      diary.startSession(first: jamby().copyWith(kind: BlockKind.match)),
      throwsArgumentError,
    );
    expect(await diary.sessions(), isEmpty);
  });

  group('the shoot-off after edits', () {
    Future<TrainingBlockInfo> block(String s) async =>
        (await diary.session(s))!.blocks.single;

    test('broken then restored tie asks again', () async {
      final s = await diary.startSession();
      final m = await match(s, [(4, 5), (5, 3), (3, 4)]); // 12:12
      await diary.setShootoffWinner(m, MatchSide.me);
      expect(matchScore(await block(s)).winner, MatchSide.me);
      final first = (await block(s)).ends.first.id;

      await diary.updateEnd(first, hits: 5); // 13:12
      expect((await block(s)).shootoffWinner, isNull);
      await diary.updateEnd(first, hits: 4); // 12:12 again
      final score = matchScore(await block(s));
      expect(score.needsShootoff, isTrue);
      expect(score.winner, isNull);
    });

    test('an edit that keeps the tie keeps the decision', () async {
      final s = await diary.startSession();
      final m = await match(s, [(4, 5), (5, 3), (3, 4)]);
      await diary.setShootoffWinner(m, MatchSide.opponent);
      final first = (await block(s)).ends.first.id;
      await diary.updateEnd(first, hits: 3, opponentHits: 4); // 11:11
      expect(matchScore(await block(s)).winner, MatchSide.opponent);
    });

    test('deleting an end drops the decision', () async {
      final s = await diary.startSession();
      final m = await match(s, [(4, 5), (5, 3), (3, 4)]);
      await diary.setShootoffWinner(m, MatchSide.me);
      await diary.deleteEnd((await block(s)).ends.last.id);
      expect((await block(s)).shootoffWinner, isNull);
    });
  });

  group('match reflection', () {
    test('tags, routine and a note are kept', () async {
      final s = await diary.startSession();
      final m = await match(s, [(4, 5), (5, 3), (5, 4)]);
      await diary.setMatchReflection(
        m,
        tags: ['trailing', 'target_panic'],
        routineHelped: RoutineHelped.yes,
        note: '  дрожали руки  ',
      );
      final b = (await diary.session(s))!.blocks.single;
      expect(b.reflectionTags, ['trailing', 'target_panic']);
      expect(b.routineHelped, RoutineHelped.yes);
      expect(b.reflectionNote, 'дрожали руки');
    });

    test('an unknown tag or a plain block is refused', () async {
      final s = await diary.startSession(first: jamby());
      final m = await match(s, [(4, 5)]);
      expect(
        () => diary.setMatchReflection(m, tags: ['tired']),
        throwsArgumentError,
      );
      final plain = (await diary.session(s))!.blocks.first.id;
      expect(() => diary.setMatchReflection(plain), throwsStateError);
    });
  });

  group('match stats', () {
    test('comebacks, held leads, live and virtual apart', () async {
      final s = await diary.startSession();
      // 1. Behind after the first end (4:5), won 14:12: a comeback.
      final m1 = await match(s, [(4, 5), (5, 3), (5, 4)]);
      // 2. Behind after the first end, lost: no comeback.
      await match(s, [(2, 5), (4, 4), (5, 3)]);
      // 3. Virtual, starting −3: 5:4 in the first end is still −2 behind;
      //    won 14:10 → +1: a comeback.
      final m3 = await match(
        s,
        [(5, 4), (4, 3), (5, 3)],
        opponent: OpponentKind.virtual,
        startDiff: -3,
      );
      // 4. Ahead after the first end (5:3), level after three, lost the
      //    shoot-off: a lead not held.
      await match(s, [(5, 3), (3, 4), (4, 5)], shootoff: MatchSide.opponent);
      // 5. Ahead after the first end, won: a lead held.
      await match(s, [(5, 2), (4, 4), (4, 4)]);
      // 6. Unfinished: not counted.
      await match(s, [(1, 5)]);
      await diary.setMatchReflection(m1, tags: ['trailing']);
      await diary.setMatchReflection(m3, tags: ['trailing', 'pressure']);

      final stats = computeMatchStats([
        for (final x in await diary.sessions()) x.view,
      ]);
      expect(stats.matches, 5);
      expect(stats.wins, 3);
      expect(stats.losses, 2);
      expect(stats.trailedAfterFirst, 3);
      expect(stats.comebacks, 2);
      expect(stats.ledAfterFirst, 2);
      expect(stats.heldLeads, 1);
      expect(stats.topTag, 'trailing');
      expect(stats.live.matches, 4);
      expect(stats.live.comebacks, 1);
      expect(stats.virtual.matches, 1);
      expect(stats.virtual.wins, 1);
      expect(stats.virtual.comebacks, 1);
    });

    test('no matches: zeros and no top tag', () {
      final stats = computeMatchStats(const []);
      expect(stats.matches, 0);
      expect(stats.topTag, isNull);
    });
  });

  test('the journal: trainings, matches and drills, newest first', () async {
    final s1 = await diary.startSession(first: jamby(), moodBefore: 3);
    await diary.addEnd((await diary.session(s1))!.blocks.single.id, hits: 4);
    await diary.finish(s1, moodAfter: 4);
    clock.advance(const Duration(days: 1));
    await diary.logDrill('box_breathing');
    clock.advance(const Duration(hours: 2));
    final s2 = await diary.startSession();
    final m = await match(s2, [(4, 5), (5, 3), (5, 4)]);

    final entries = journalEntries([
      for (final x in await diary.sessions()) x.view,
    ], await diary.drillLog());
    expect(entries.map((e) => e.runtimeType).toList(), [
      JournalSession,
      JournalMatch,
      JournalDrill,
      JournalSession,
    ]);
    expect((entries[0] as JournalSession).view.session.id, s2);
    expect((entries[1] as JournalMatch).block.id, m);
    expect((entries[2] as JournalDrill).drill.drillId, 'box_breathing');
    expect((entries[3] as JournalSession).view.session.moodAfter, 4);
  });
}
