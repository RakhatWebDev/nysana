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
        clock = ManualClock(DateTime.utc(2026, 12, 15, 5));
        server = FakeTrainingServer(clock);
        store = await make();
        diary = open(store);
      });
      tearDown(() async {
        await diary.close();
        await store.close();
      });

      Future<(String, String)> jambyMatch({
        OpponentKind opponent = OpponentKind.person,
        int startDiff = 0,
        MatchScenario? scenario,
      }) async {
        final s = await diary.startSession();
        final m = await diary.addMatch(
          s,
          MatchSetup(
            // План мишени (5 подходов) не берётся: у матча по умолчанию 3.
            block: BlockSetup.forTarget(
              'jamby',
            ).copyWith(plannedEnds: () => null),
            opponent: opponent,
            opponentName: opponent == OpponentKind.person ? 'Ерлан' : null,
            scenario: scenario,
            level: scenario == null ? null : 0.6,
            startDiff: startDiff,
          ),
        );
        return (s, m);
      }

      Future<TrainingBlockInfo> block(String s, String id) async =>
          (await diary.session(s))!.blocks.firstWhere((b) => b.id == id);

      test('a match is a block of three ends with the opponent', () async {
        final (s, m) = await jambyMatch();
        final b = await block(s, m);
        expect(b.kind, BlockKind.match);
        expect(b.isScored, isTrue);
        expect(b.plannedEnds, 3);
        expect(b.arrowsPerEnd, 5);
        expect(b.opponentKind, OpponentKind.person);
        expect(b.opponentName, 'Ерлан');
        expect(server.of(owner), isEmpty);
        await diary.sync();
        expect(server.of(owner)[('blocks', m)]!['kind'], 'match');
      });

      test(
        'a tie after three ends asks who was closer to the centre',
        () async {
          final (s, m) = await jambyMatch();
          await diary.addMatchEnd(m, hits: 4, opponentHits: 5);
          await diary.addMatchEnd(m, hits: 3, opponentHits: 4);
          await diary.addMatchEnd(m, hits: 5, opponentHits: 3);
          var score = matchScore(await block(s, m));
          expect(score.me, 12);
          expect(score.opponent, 12);
          expect(score.diff, 0);
          expect(score.endsShot, 3);
          expect(score.needsShootoff, isTrue);
          expect(score.finished, isFalse);
          expect(score.winner, isNull);

          await diary.setShootoffWinner(m, MatchSide.me);
          score = matchScore(await block(s, m));
          expect(score.needsShootoff, isFalse);
          expect(score.finished, isTrue);
          expect(score.winner, MatchSide.me);
        },
      );

      test('the starting difference counts in the score', () async {
        final (s, m) = await jambyMatch(
          opponent: OpponentKind.virtual,
          scenario: MatchScenario.catchUp,
          startDiff: -3,
        );
        expect(matchScore(await block(s, m)).diff, -3);
        await diary.addMatchEnd(m, hits: 5, opponentHits: 3);
        final score = matchScore(await block(s, m));
        expect(score.diff, -1);
        final b = await block(s, m);
        expect(b.scenario, MatchScenario.catchUp);
        expect(b.level, 0.6);
        expect(b.startDiff, -3);
      });

      test('the opponent cannot hit more arrows than shot', () async {
        final (_, m) = await jambyMatch();
        expect(
          () => diary.addMatchEnd(m, hits: 3, opponentHits: 6),
          throwsRangeError,
        );
        expect(() => diary.addMatchEnd(m, hits: 3), throwsArgumentError);
      });

      test('the opponent on a zones target scores by its zones', () async {
        final s = await diary.startSession();
        final m = await diary.addMatch(
          s,
          MatchSetup(
            block: BlockSetup.forTarget('qalqan_tr'),
            opponent: OpponentKind.person,
            opponentName: 'Бақыт',
          ),
        );
        await diary.addMatchEnd(
          m,
          scores: [2, 1, 0, 1, 1, 0, 0, 2, 1],
          opponentScores: [1, 1, 1, 0, 2, 0, 0, 0, 1],
        );
        final e = (await block(s, m)).ends.single;
        expect(e.opponentScores, [1, 1, 1, 0, 2, 0, 0, 0, 1]);
        expect(e.opponentPoints, 6);
        expect(
          () => diary.addMatchEnd(
            m,
            scores: [1, 1, 1, 1, 1, 1, 1, 1, 1],
            opponentScores: [3, 1, 1, 1, 1, 1, 1, 1, 1],
          ),
          throwsArgumentError,
        );
      });

      test('fixing an earlier end of the opponent changes the score', () async {
        final (s, m) = await jambyMatch();
        final e1 = await diary.addMatchEnd(m, hits: 4, opponentHits: 5);
        await diary.addMatchEnd(m, hits: 3, opponentHits: 3);
        expect(matchScore(await block(s, m)).diff, -1);
        await diary.updateEnd(e1, hits: 4, opponentHits: 3);
        expect(matchScore(await block(s, m)).diff, 1);
      });

      test('a match cut short stays, unfinished', () async {
        final (s, m) = await jambyMatch();
        await diary.addMatchEnd(m, hits: 4, opponentHits: 5);
        await diary.addMatchEnd(m, hits: 3, opponentHits: 3);
        await diary.finish(s);
        final b = await block(s, m);
        expect(b.ends, hasLength(2));
        final score = matchScore(b);
        expect(score.finished, isFalse);
        expect(score.needsShootoff, isFalse);
        expect(score.winner, isNull);
      });

      test(
        'my arrows of a match count in progress, the opponent\'s do not',
        () async {
          final (_, m) = await jambyMatch();
          await diary.addMatchEnd(m, hits: 4, opponentHits: 5);
          final p = await diary.progress();
          expect(p.monthArrows, 5);
          expect(p.lines.single.current.hits, 4);
        },
      );

      test('recent opponents: newest first, no repeats', () async {
        await jambyMatch();
        final s = await diary.startSession();
        await diary.addMatch(
          s,
          MatchSetup(
            block: BlockSetup.forTarget('jamby'),
            opponent: OpponentKind.person,
            opponentName: 'Бақыт',
          ),
        );
        await diary.addMatch(
          s,
          MatchSetup(
            block: BlockSetup.forTarget('jamby'),
            opponent: OpponentKind.person,
            opponentName: 'Ерлан',
          ),
        );
        await diary.addMatch(
          s,
          MatchSetup(
            block: BlockSetup.forTarget('jamby'),
            opponent: OpponentKind.virtual,
            scenario: MatchScenario.even,
            level: 0.5,
          ),
        );
        expect(await diary.recentOpponents(), ['Ерлан', 'Бақыт']);
      });

      test('fields this client does not know survive an edit', () async {
        final (s, m) = await jambyMatch();
        final row = (await store.row(owner, TrainingTable.blocks, m))!;
        await store.applyRemote(owner, [
          row.copyWith(data: {...row.data, 'x_future': 7}),
        ], await store.cursor(owner));
        await diary.setShootoffWinner(m, MatchSide.opponent);
        final after = (await store.row(owner, TrainingTable.blocks, m))!;
        expect(after.data['x_future'], 7);
        expect(after.data['shootoff_winner'], 'opponent');
        expect(s, isNotEmpty);
      });
    });
  }
}
