import 'package:drift/native.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/training_fake_server.dart';

const owner = 'u-a';

void main() {
  group('gearVerdict', () {
    test('fewer than 300 arrows on a side is too few', () {
      expect(
        gearVerdict(
          const ProgressTally(arrows: 299, hits: 290),
          const ProgressTally(arrows: 1000, hits: 100),
        ),
        GearVerdict.tooFew,
      );
    });

    test('58% vs 61% on 640 and 400 arrows is no visible difference', () {
      expect(
        gearVerdict(
          const ProgressTally(arrows: 640, hits: 371),
          const ProgressTally(arrows: 400, hits: 244),
        ),
        GearVerdict.same,
      );
    });

    test('50% vs 65% on 400 arrows each is a real difference', () {
      expect(
        gearVerdict(
          const ProgressTally(arrows: 400, hits: 200),
          const ProgressTally(arrows: 400, hits: 260),
        ),
        GearVerdict.bBetter,
      );
      expect(
        gearVerdict(
          const ProgressTally(arrows: 400, hits: 260),
          const ProgressTally(arrows: 400, hits: 200),
        ),
        GearVerdict.aBetter,
      );
    });
  });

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
        clock = ManualClock(DateTime.utc(2026, 12, 1, 5));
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

      /// Тренировка на Жамбы 30 м: [ends] подходов по 5 стрел, [hits]
      /// попаданий в каждом. Отвечает id блока.
      Future<String> shoot(int ends, int hits) async {
        final s = await diary.startSession(
          first: BlockSetup.forTarget('jamby'),
        );
        final b = (await diary.session(s))!.current!.id;
        for (var i = 0; i < ends; i++) {
          await diary.addEnd(b, hits: hits);
        }
        await diary.finish(s);
        clock.advance(const Duration(days: 1));
        return b;
      }

      test('bows and sets are saved, sorted and archived', () async {
        final b1 = await diary.saveBow(
          name: '  Турецкий ',
          type: BowType.turkish,
          drawLbs: 35.04,
        );
        await diary.saveBow(name: 'Ақ садақ', type: BowType.kazakh);
        await diary.saveArrowSet(name: 'Бамбук 12', arrowCount: 12);
        expect(
          [for (final b in await diary.bows()) b.name],
          ['Ақ садақ', 'Турецкий'],
        );
        final bow = (await diary.bows()).firstWhere((b) => b.id == b1);
        expect(bow.drawLbs, 35.0);
        expect(bow.type, BowType.turkish);
        await diary.saveBow(id: b1, name: 'Турецкий', archived: true);
        expect([for (final b in await diary.bows()) b.name], ['Ақ садақ']);
        expect(await diary.bows(archived: true), hasLength(2));
      });

      test('an empty name or 0 arrows are refused', () async {
        expect(() => diary.saveBow(name: '  '), throwsArgumentError);
        expect(
          () => diary.saveArrowSet(name: 'Набор', arrowCount: 0),
          throwsRangeError,
        );
        expect(await diary.arrowSets(), isEmpty);
      });

      test('a single bow and set go on new blocks by themselves', () async {
        final bow = await diary.saveBow(name: 'Лук');
        final set = await diary.saveArrowSet(name: 'Набор', arrowCount: 6);
        final b = await shoot(1, 3);
        final s = (await diary.sessions()).first.view.blocks.single;
        expect(s.id, b);
        expect((s.bowId, s.arrowSetId), (bow, set));
      });

      test('the next block takes the gear of the last one', () async {
        final b1 = await diary.saveBow(name: 'Первый');
        await diary.saveBow(name: 'Второй');
        final block = await shoot(1, 3);
        expect((await diary.sessions()).first.view.blocks.single.bowId, isNull);
        await diary.setBlockGear(block, bowId: b1);
        await shoot(1, 3);
        expect((await diary.sessions()).first.view.blocks.single.bowId, b1);
        // В архиве — больше не предлагается.
        await diary.saveBow(id: b1, name: 'Первый', archived: true);
        await shoot(1, 3);
        expect((await diary.sessions()).first.view.blocks.single.bowId, isNull);
      });

      test('gear goes to the server before the blocks that use it', () async {
        final bow = await diary.saveBow(name: 'Лук');
        final b = await shoot(1, 3);
        await diary.saveBowChange(
          bowId: bow,
          changedOn: DateTime(2026, 12, 2),
          param: BowParam.braceHeight,
          value: '19 см',
        );
        final report = (await diary.sync())!;
        expect(report.rejected, isEmpty);
        expect(server.of(owner)[('bows', bow)]!['name'], 'Лук');
        expect(server.of(owner)[('blocks', b)]!['bow_id'], bow);
        final change = server
            .of(owner)
            .entries
            .singleWhere((e) => e.key.$1 == 'bow_changes')
            .value;
        expect(change['changed_on'], '2026-12-02');
        expect(change['param'], 'brace_height');
      });

      test('two sets are compared only where both were shot', () async {
        final a = await diary.saveArrowSet(name: 'Бамбук', arrowCount: 12);
        final c = await diary.saveArrowSet(name: 'Карбон', arrowCount: 6);
        // Бамбук: 80 подходов × 5 = 400 стрел, 2 попадания (40%).
        final ba = await shoot(80, 2);
        await diary.setBlockGear(ba, arrowSetId: a);
        // Карбон: 400 стрел, 3 попадания (60%).
        final bc = await shoot(80, 3);
        await diary.setBlockGear(bc, arrowSetId: c);
        final lines = await diary.compare(arrowSetSide(a), arrowSetSide(c));
        expect(lines, hasLength(1));
        final l = lines.single;
        expect(l.key.targetKey, 'jamby');
        expect(
          (l.a.arrows, l.a.hits, l.b.arrows, l.b.hits),
          (400, 160, 400, 240),
        );
        expect(l.verdict, GearVerdict.bBetter);
        expect(l.diffPoints, closeTo(-20, 1e-9));
      });

      test(
        'a tuning change shows the arrows before and after its day',
        () async {
          final bow = await diary.saveBow(name: 'Лук');
          await shoot(70, 2); // 1–70 декабря... до изменения: 350 стрел, 40%
          final day = clock.now().toLocal();
          final change = await diary.saveBowChange(
            bowId: bow,
            changedOn: day,
            param: BowParam.nockPoint,
          );
          await shoot(70, 4); // после: 350 стрел, 80%
          final info = (await diary.bowChanges(bow)).single;
          expect(info.id, change);
          final l = (await diary.tuningEffect(info)).single;
          expect((l.b.arrows, l.b.hits), (300, 120));
          expect((l.a.arrows, l.a.hits), (300, 240));
          expect(l.verdict, GearVerdict.aBetter);
        },
      );

      test('the copy of a club competition takes gear', () async {
        final bow = await diary.saveBow(name: 'Лук');
        final b = await shoot(1, 3);
        await diary.sync();
        // Сервер пометил блок копией клубного соревнования.
        final row = server.of(owner)[('blocks', b)]!;
        server.of(owner)[('blocks', b)] = {
          ...row,
          'origin_comp_id': 'comp-1',
          'client_updated_at': clock
              .now()
              .add(const Duration(hours: 1))
              .toIso8601String(),
          'server_seq': 100000,
        };
        await diary.sync();
        await diary.setBlockGear(b, bowId: bow);
        final blk = (await diary.sessions()).first.view.blocks.single;
        expect(blk.bowId, bow);
        expect(
          () => diary.addEnd(b, hits: 1),
          throwsA(isA<TrainingReadOnly>()),
        );
      });
    });
  }
}
