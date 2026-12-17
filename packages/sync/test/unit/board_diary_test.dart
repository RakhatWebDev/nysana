import 'package:drift/native.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/training_fake_server.dart';

const owner = 'u-member';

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

  BoardSetup three({int ends = 3, String target = 'jamby'}) => BoardSetup(
    clubId: 'club-1',
    targetKey: target,
    ends: ends,
    arrows: 5,
    entrants: const [
      CompEntrant(displayName: 'Ерлан', memberUserId: 'm1'),
      CompEntrant(displayName: 'Дамир', memberUserId: 'm2'),
      CompEntrant(displayName: 'Айбек'),
    ],
  );

  Future<Map<String, String>> ids(String b) async => {
    for (final e in (await diary.board(b))!.entries) e.name: e.id,
  };

  Matcher boardError(BoardErrorKind k) =>
      throwsA(isA<BoardError>().having((e) => e.kind, 'kind', k));

  for (final (name, make) in [
    ('memory', () async => MemoryTrainingStore() as TrainingStore),
    ('drift', () async => DriftTrainingStore.open(NativeDatabase.memory())),
  ]) {
    group('$name store', () {
      setUp(() async {
        n = 0;
        clock = ManualClock(DateTime.utc(2026, 12, 20, 13));
        server = FakeTrainingServer(clock);
        store = await make();
        diary = open(store);
      });

      test('an open round board: standard 5x5, this week, fixed', () async {
        // 2026-12-20 13:00 UTC = воскресенье 18:00 в Казахстане.
        final b = await diary.startBoard(
          const BoardSetup(
            clubId: 'club-1',
            openRound: true,
            ends: 9,
            targetKey: 'qalqan',
            entrants: [CompEntrant(displayName: 'Ерлан', memberUserId: 'm1')],
          ),
        );
        final v = (await diary.board(b))!;
        expect(v.openWeek, DateTime.utc(2026, 12, 14));
        expect(v.openRound, isTrue);
        expect((v.targetKey, v.distanceM, v.ends, v.arrows, v.rounds), (
          'jamby',
          30.0,
          5,
          5,
          1,
        ));
        expect(v.row.data['open_week'], '2026-12-14');
        await expectLater(
          diary.addBoardSeries(b),
          boardError(BoardErrorKind.openRound),
        );
        await expectLater(
          diary.newBoardRound(b),
          boardError(BoardErrorKind.openRound),
        );
        await expectLater(
          diary.playBoardBracket(b),
          boardError(BoardErrorKind.openRound),
        );
        expect((await diary.board(b))!.ends, 5);
      });

      test('the open round week turns over at Monday 00:00 in Kazakhstan', () {
        expect(
          openRoundWeekOf(DateTime.utc(2026, 12, 20, 18, 59)),
          DateTime.utc(2026, 12, 14),
        );
        expect(
          openRoundWeekOf(DateTime.utc(2026, 12, 20, 19)),
          DateTime.utc(2026, 12, 21),
        );
        expect(
          openRoundWeekEnd(DateTime.utc(2026, 12, 14)),
          DateTime.utc(2026, 12, 20, 19),
        );
      });

      test('a normal group training: totals, places, another round', () async {
        final b = await diary.startBoard(three());
        final id = await ids(b);
        // Серия 1 и 2 первого круга.
        await diary.setBoardEnd(id['Ерлан']!, 1, hits: 4);
        await diary.setBoardEnd(id['Дамир']!, 1, hits: 3);
        await diary.setBoardEnd(id['Айбек']!, 1, hits: 2);
        var v = (await diary.board(b))!;
        expect(v.nextEnd, 2);
        await diary.setBoardEnd(id['Ерлан']!, 2, hits: 3);
        await diary.setBoardEnd(id['Дамир']!, 2, hits: 4);
        await diary.setBoardEnd(id['Айбек']!, 2, hits: 5);
        v = (await diary.board(b))!;
        expect(v.entries.map((e) => e.name), ['Айбек', 'Дамир', 'Ерлан']);
        expect(v.entries.map((e) => e.total), [7, 7, 7]);
        expect(v.places().map((s) => s.place), [1, 1, 1]);

        await diary.setBoardEnd(id['Ерлан']!, 3, hits: 5);
        v = (await diary.board(b))!;
        expect(v.places(1).first.entryId, id['Ерлан']);
        expect(v.entry(id['Ерлан']!)!.roundTotal(1), 12);

        // «Ещё одна серия», потом «Ещё круг».
        await diary.addBoardSeries(b);
        expect((await diary.board(b))!.ends, 4);
        await diary.newBoardRound(b);
        v = (await diary.board(b))!;
        expect(v.rounds, 2);
        expect(v.ends, 4);
        // Лишнюю серию никто не стрелял: в прошлом круге их три.
        expect(v.endsIn(1), 3);
        await expectLater(
          diary.newBoardRound(b),
          boardError(BoardErrorKind.roundEmpty),
        );
        await diary.setBoardEnd(id['Дамир']!, 1, hits: 5);
        v = (await diary.board(b))!;
        expect(v.entry(id['Дамир']!)!.roundTotal(2), 5);
        expect(v.entry(id['Дамир']!)!.total, 12);
        // Прошлый круг правится по номеру круга.
        await diary.setBoardEnd(id['Айбек']!, 3, round: 1, hits: 1);
        v = (await diary.board(b))!;
        expect(v.entry(id['Айбек']!)!.roundTotal(1), 8);

        await diary.finishBoard(b);
        v = (await diary.board(b))!;
        expect(v.finished, isTrue);
        expect(v.rounds, 2);
        await expectLater(
          diary.addBoardEntrant(b, const CompEntrant(displayName: 'Нурлан')),
          boardError(BoardErrorKind.finished),
        );
        // Ведущий правит и после завершения.
        await diary.setBoardEnd(id['Айбек']!, 3, round: 1, hits: 2);
        expect((await diary.board(b))!.entry(id['Айбек']!)!.total, 9);
      });

      test(
        'boards are not competitions and travel with kind and round',
        () async {
          final b = await diary.startBoard(three());
          final id = await ids(b);
          await diary.setBoardEnd(id['Ерлан']!, 1, hits: 4);
          expect(await diary.comp(b), isNull);
          expect(await diary.comps(clubId: 'club-1'), isEmpty);
          expect((await diary.boards(clubId: 'club-1')).single.id, b);

          await diary.sync();
          final rows = server.of(owner);
          expect(rows[('comps', b)]!['kind'], 'board');
          expect(rows[('comps', b)]!['bracket_size'], isNull);
          final end = rows.entries.singleWhere((e) => e.key.$1 == 'comp_ends');
          expect(end.value['round_no'], 1);
        },
      );

      test('people come and go; a member is not added twice', () async {
        final b = await diary.startBoard(three());
        final again = await diary.addBoardEntrant(
          b,
          const CompEntrant(displayName: 'Ерлан', memberUserId: 'm1'),
        );
        expect(again, (await ids(b))['Ерлан']);
        final late = await diary.addBoardEntrant(
          b,
          const CompEntrant(displayName: 'Нурлан'),
        );
        await diary.setBoardEnd(late, 1, hits: 2);
        await diary.removeBoardEntrant(late);
        final v = (await diary.board(b))!;
        expect(v.entries.map((e) => e.name), ['Айбек', 'Дамир', 'Ерлан']);
        expect(v.hasEnds, isFalse);
        await expectLater(
          diary.finishBoard(b),
          boardError(BoardErrorKind.empty),
        );
      });

      test('an empty last round is dropped on finish', () async {
        final b = await diary.startBoard(three(ends: 1));
        final id = await ids(b);
        await diary.setBoardEnd(id['Ерлан']!, 1, hits: 4);
        await diary.newBoardRound(b);
        await diary.finishBoard(b);
        expect((await diary.board(b))!.rounds, 1);
      });

      test('zones: scores per arrow, checked against the target', () async {
        final b = await diary.startBoard(three(ends: 1, target: 'orta_asia'));
        final id = await ids(b);
        final v = (await diary.board(b))!;
        expect(v.scoring, Scoring.zones);
        final zones = v.target!.zones;
        final top = zones.reduce((a, x) => a > x ? a : x);
        await diary.setBoardEnd(id['Ерлан']!, 1, scores: List.filled(5, top));
        expect((await diary.board(b))!.entry(id['Ерлан']!)!.total, top * 5);
        await expectLater(
          diary.setBoardEnd(id['Ерлан']!, 1, hits: 3),
          throwsArgumentError,
        );
      });

      test(
        'play a bracket: the last round becomes the qualification',
        () async {
          final b = await diary.startBoard(three(ends: 2));
          final id = await ids(b);
          for (final (who, h) in [('Ерлан', 4), ('Дамир', 3), ('Айбек', 2)]) {
            await diary.setBoardEnd(id[who]!, 1, hits: h);
            await diary.setBoardEnd(id[who]!, 2, hits: h);
          }
          await diary.newBoardRound(b);
          for (final (who, h) in [('Ерлан', 1), ('Дамир', 5)]) {
            await diary.setBoardEnd(id[who]!, 1, hits: h);
            await diary.setBoardEnd(id[who]!, 2, hits: h);
          }
          final c = await diary.playBoardBracket(b);
          final comp = (await diary.comp(c))!;
          expect(comp.row.data['origin_board_id'], b);
          expect(comp.entries.map((e) => e.name).toSet(), {'Ерлан', 'Дамир'});
          expect(comp.qualDone, isTrue);
          expect(comp.table.first.total, 10);
          expect(comp.ends, 2);

          final left = (await diary.board(b))!;
          expect(left.finished, isTrue);
          expect(left.rounds, 1);
          expect(left.entry(id['Дамир']!)!.total, 6);
        },
      );

      test('play a bracket from a one-round board removes the board', () async {
        final b = await diary.startBoard(three(ends: 1));
        final id = await ids(b);
        await diary.setBoardEnd(id['Ерлан']!, 1, hits: 4);
        await expectLater(
          diary.playBoardBracket(b),
          boardError(BoardErrorKind.needTwo),
        );
        await diary.setBoardEnd(id['Дамир']!, 1, hits: 2);
        final c = await diary.playBoardBracket(b, bracket: BracketSize.semi);
        expect(await diary.board(b), isNull);
        expect((await diary.comp(c))!.entries, hasLength(2));
      });
    });
  }
}
