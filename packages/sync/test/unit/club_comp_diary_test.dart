import 'package:drift/native.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/training_fake_server.dart';

const owner = 'u-lead';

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

  CompSetup six({BracketSize? bracket = BracketSize.semi}) => CompSetup(
    clubId: 'club-1',
    targetKey: 'jamby',
    ends: 2,
    arrows: 5,
    bracket: bracket,
    entrants: const [
      CompEntrant(displayName: 'Ерлан', memberUserId: 'm1'),
      CompEntrant(displayName: 'Арман', memberUserId: 'm2'),
      CompEntrant(displayName: 'Данияр', memberUserId: 'm3'),
      CompEntrant(displayName: 'Нурлан', memberUserId: 'm4'),
      CompEntrant(displayName: 'Бауыржан', memberUserId: 'm5'),
      CompEntrant(displayName: 'Гость Асет'),
    ],
  );

  Future<Map<String, String>> ids(String compId) async => {
    for (final e in (await diary.comp(compId))!.entries) e.name: e.id,
  };

  /// Квалификация: два подхода, итоги [totals] по порядку участников.
  Future<void> qualify(String compId, Map<String, int> totals) async {
    final id = await ids(compId);
    for (final MapEntry(:key, :value) in totals.entries) {
      await diary.setCompEnd(id[key]!, 1, hits: value ~/ 2);
      await diary.setCompEnd(id[key]!, 2, hits: value - value ~/ 2);
    }
  }

  Future<void> play(String c, int round, int slot, int a, int b) async {
    for (var e = 1; e <= 3; e++) {
      await diary.setMatchEnd(c, round, slot, e, 'a', hits: a);
      await diary.setMatchEnd(c, round, slot, e, 'b', hits: b);
    }
  }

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

      test('a whole evening: 6 people, a guest, 1/2 and a bronze', () async {
        final c = await diary.startComp(six());
        await qualify(c, {
          'Ерлан': 10,
          'Арман': 9,
          'Данияр': 8,
          'Нурлан': 7,
          'Бауыржан': 5,
          'Гость Асет': 3,
        });
        var v = (await diary.comp(c))!;
        expect(v.qualDone, isTrue);
        expect(v.table.map((s) => s.total), [10, 9, 8, 7, 5, 3]);
        expect(v.entries.where((e) => e.guest).single.name, 'Гость Асет');

        await diary.buildCompBracket(c);
        v = (await diary.comp(c))!;
        expect(v.status, CompStatus.bracket);
        final id = await ids(c);
        final first = v.bracket!.where((m) => m.round == 0).toList();
        expect(first.map((m) => (m.a, m.b)), [
          (id['Ерлан'], id['Нурлан']),
          (id['Арман'], id['Данияр']),
        ]);

        await play(c, 0, 0, 3, 1); // Ерлан
        await play(c, 0, 1, 1, 2); // Данияр
        await expectLater(
          diary.finishComp(c),
          throwsA(
            isA<CompError>().having(
              (e) => e.kind,
              'kind',
              CompErrorKind.matchesOpen,
            ),
          ),
        );
        await play(c, 1, 0, 1, 1); // ничья
        await diary.setMatchShootoff(c, 1, 0, 'b'); // Данияр ближе
        await play(c, 1, 1, 3, 2); // Нурлан бронза
        await diary.finishComp(c);

        v = (await diary.comp(c))!;
        expect(v.status, CompStatus.finished);
        expect(v.places!.map((p) => (v.entry(p.entryId)!.name, p.place)), [
          ('Данияр', 1),
          ('Ерлан', 2),
          ('Нурлан', 3),
          ('Арман', 4),
          ('Бауыржан', 5),
          ('Гость Асет', 6),
        ]);

        await diary.sync();
        expect(v.unsent, isTrue);
        final after = (await diary.comp(c))!;
        expect(after.unsent, isFalse);
        expect(after.rejected, isNull);
        expect(
          server.of(owner).keys.map((k) => k.$1).toSet(),
          containsAll(['comps', 'comp_entries', 'comp_ends', 'comp_matches']),
        );
      });

      test(
        'an edit before any match resets the bracket, after a match — refused',
        () async {
          final c = await diary.startComp(six());
          await qualify(c, {
            'Ерлан': 10,
            'Арман': 9,
            'Данияр': 8,
            'Нурлан': 7,
            'Бауыржан': 5,
            'Гость Асет': 3,
          });
          await diary.buildCompBracket(c);
          final id = await ids(c);
          // Бауыржан: 4 + 5 = 9 — равен Арману, выше черты.
          await diary.setCompEnd(id['Бауыржан']!, 1, hits: 4);
          await diary.setCompEnd(
            id['Бауыржан']!,
            2,
            hits: 5,
          ); // 9 — равен Арману
          var v = (await diary.comp(c))!;
          expect(v.status, CompStatus.qual);
          expect(v.bracket, isNull);
          expect(v.entries.every((e) => e.seed == null), isTrue);
          await diary.buildCompBracket(c);
          v = (await diary.comp(c))!;
          expect(
            v.bracket!.where((m) => m.round == 0).expand((m) => [m.a, m.b]),
            contains(id['Бауыржан']),
          );

          await diary.setMatchEnd(c, 0, 0, 1, 'a', hits: 3);
          await expectLater(
            diary.setCompEnd(id['Гость Асет']!, 1, hits: 5),
            throwsA(
              isA<CompError>().having(
                (e) => e.kind,
                'kind',
                CompErrorKind.bracketStarted,
              ),
            ),
          );
        },
      );

      test('no bracket or shootoff until every end is entered', () async {
        // Тестовый вечер: после 2-го подхода из 5 приложение уже звало на
        // перестрелку, а её круг сразу строил сетку.
        final c = await diary.startComp(six());
        final id = await ids(c);
        await diary.setCompEnd(id['Ерлан']!, 1, hits: 5);
        var v = (await diary.comp(c))!;
        expect(v.qualDone, isFalse);
        await expectLater(
          diary.buildCompBracket(c),
          throwsA(
            isA<CompError>().having(
              (e) => e.kind,
              'kind',
              CompErrorKind.qualOpen,
            ),
          ),
        );
        await expectLater(
          diary.addShootoffRound(c, ShootoffRound(arrows: {id['Арман']!: 1})),
          throwsA(
            isA<CompError>().having(
              (e) => e.kind,
              'kind',
              CompErrorKind.qualOpen,
            ),
          ),
        );
        v = (await diary.comp(c))!;
        expect(v.status, CompStatus.qual);
        expect(v.shootoffRounds, isEmpty);
        expect(v.bracket, isNull);
      });

      test('a tie at the cut: shootoff rounds, kept across a reopen', () async {
        final c = await diary.startComp(six());
        await qualify(c, {
          'Ерлан': 10,
          'Арман': 8,
          'Данияр': 8,
          'Нурлан': 8,
          'Бауыржан': 8,
          'Гость Асет': 3,
        });
        await expectLater(
          diary.buildCompBracket(c),
          throwsA(
            isA<CompError>()
                .having((e) => e.group.length, 'group', 4)
                .having((e) => e.places, 'places', 3),
          ),
        );
        var v = (await diary.comp(c))!;
        expect(v.status, CompStatus.shootoff);
        final id = await ids(c);
        await diary.addShootoffRound(
          c,
          ShootoffRound(
            arrows: {
              id['Арман']!: 0,
              id['Данияр']!: 0,
              id['Нурлан']!: 0,
              id['Бауыржан']!: 0,
            },
          ),
        );
        v = (await diary.comp(c))!;
        expect(v.status, CompStatus.shootoff);
        await diary.addShootoffRound(
          c,
          ShootoffRound(
            arrows: {
              id['Арман']!: 1,
              id['Данияр']!: 1,
              id['Нурлан']!: 0,
              id['Бауыржан']!: 1,
            },
          ),
        );
        v = (await diary.comp(c))!;
        expect(v.status, CompStatus.bracket);
        expect(v.cut!.seeds.first, id['Ерлан']);
        expect(v.cut!.out.first, id['Нурлан']);

        await diary.close();
        diary = open(store);
        v = (await diary.comp(c))!;
        expect(v.shootoffRounds, hasLength(2));
        expect(v.bracket, isNotNull);
      });

      test(
        'a refused competition stays on the phone, trainings still sync',
        () async {
          server.rejectTables['comps'] = 'club_not_leader';
          final c = await diary.startComp(six());
          final s = await diary.startSession();
          await diary.sync();
          final v = (await diary.comp(c))!;
          expect(v.rejected, 'club_not_leader');
          expect(server.of(owner).keys, contains(('sessions', s)));
        },
      );

      test('a ladder of 4: the lowest seed climbs to the final', () async {
        final c = await diary.startComp(
          CompSetup(
            clubId: 'club-1',
            targetKey: 'jamby',
            ends: 2,
            arrows: 5,
            finalFormat: FinalFormat.ladder,
            ladderSize: 4,
            entrants: six().entrants,
          ),
        );
        await qualify(c, {
          'Ерлан': 10,
          'Арман': 9,
          'Данияр': 8,
          'Нурлан': 7,
          'Бауыржан': 5,
          'Гость Асет': 3,
        });
        await diary.buildCompBracket(c);
        var v = (await diary.comp(c))!;
        expect(v.isLadder, isTrue);
        expect(v.finalSize, 4);
        expect(v.bronze, isFalse);
        final id = await ids(c);
        expect(v.bracket!.map((m) => (m.round, m.slot)), [
          (0, 0),
          (1, 0),
          (2, 0),
        ]);
        expect(v.bracket!.first.a, id['Данияр']);
        expect(v.bracket!.first.b, id['Нурлан']);
        expect(v.bracket![1].ready, isFalse);

        await play(c, 0, 0, 1, 3); // Нурлан поднимается
        v = (await diary.comp(c))!;
        expect((v.bracket![1].a, v.bracket![1].b), (id['Арман'], id['Нурлан']));
        await play(c, 1, 0, 2, 2); // ничья
        await diary.setMatchShootoff(c, 1, 0, 'b'); // Нурлан ближе
        await play(c, 2, 0, 3, 2); // Ерлан держит первое место

        // Правка уже сыгранной ступени, меняющая следующего соперника, —
        // нельзя.
        await expectLater(
          diary.setMatchShootoff(c, 1, 0, 'a'),
          throwsA(isA<CompError>()),
        );

        await diary.finishComp(c);
        v = (await diary.comp(c))!;
        expect(v.places!.map((p) => (v.entry(p.entryId)!.name, p.place)), [
          ('Ерлан', 1),
          ('Нурлан', 2),
          ('Арман', 3),
          ('Данияр', 4),
          ('Бауыржан', 5),
          ('Гость Асет', 6),
        ]);
        await diary.sync();
        final row = server.of(owner)[('comps', c)]!;
        expect(row['final_format'], 'ladder');
        expect(row['bracket_size'], 4);
      });

      test('a ladder needs three entrants', () async {
        await expectLater(
          diary.startComp(
            const CompSetup(
              clubId: 'club-1',
              targetKey: 'jamby',
              finalFormat: FinalFormat.ladder,
              entrants: [
                CompEntrant(displayName: 'A', memberUserId: 'm1'),
                CompEntrant(displayName: 'B', memberUserId: 'm2'),
              ],
            ),
          ),
          throwsArgumentError,
        );
      });

      test(
        'a zones target: scores per arrow, centre arrows break ties',
        () async {
          final c = await diary.startComp(
            const CompSetup(
              clubId: 'club-1',
              targetKey: 'qalqan_tr',
              ends: 1,
              arrows: 3,
              entrants: [
                CompEntrant(displayName: 'A', memberUserId: 'm1'),
                CompEntrant(displayName: 'B', memberUserId: 'm2'),
              ],
            ),
          );
          final id = await ids(c);
          await diary.setCompEnd(id['A']!, 1, scores: [2, 0, 0]);
          await diary.setCompEnd(id['B']!, 1, scores: [1, 1, 0]);
          final v = (await diary.comp(c))!;
          expect(v.scoring, Scoring.zones);
          expect(v.table.first.entryId, id['A']);
          expect(
            () => diary.setCompEnd(id['A']!, 1, scores: [3, 0, 0]),
            throwsArgumentError,
          );
        },
      );
    });
  }
}
