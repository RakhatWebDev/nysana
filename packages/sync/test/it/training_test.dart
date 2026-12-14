import 'package:drift/native.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'support/local.dart';

/// Канал тренировок на настоящем Supabase: `training_push`/`training_pull`
/// под RLS, два телефона одного спортсмена, чужой аккаунт.
void main() {
  late LocalSupabase sb;
  const uuid = Uuid();

  setUpAll(() async => sb = await LocalSupabase.open());
  tearDownAll(() => sb.close());

  Future<(TrainingChannel, TrainingStore)> phone(AuthUser u) async {
    final store = await DriftTrainingStore.open(NativeDatabase.memory());
    addTearDown(store.close);
    final client = await sb.signIn(u);
    addTearDown(client.dispose);
    return (
      TrainingChannel(
        ownerId: u.id,
        store: store,
        transport: SupabaseTrainingTransport(client),
      ),
      store,
    );
  }

  test(
    'a training goes from one phone to the server and to another phone',
    () async {
      final a = await sb.newUser('trainer');
      final (ch1, _) = await phone(a);
      final (ch2, store2) = await phone(a);
      final s = uuid.v4(), b = uuid.v4(), e = uuid.v4(), z = uuid.v4();
      final ez = uuid.v4();

      await ch1.save(TrainingTable.sessions, {
        'id': s,
        'started_at': DateTime.now().toUtc().toIso8601String(),
        'place': 'Алматы',
      });
      await ch1.save(TrainingTable.blocks, {
        'id': b,
        'session_id': s,
        'position': 1,
        'kind': 'ends',
        'discipline_key': 'jamby',
        'distance_m': 30,
        'scoring': 'hits',
        'arrows_per_end': 5,
        'planned_ends': 5,
      });
      await ch1.save(TrainingTable.ends, {
        'id': e,
        'block_id': b,
        'position': 1,
        'arrows': 5,
        'hits': 4,
      });
      await ch1.save(TrainingTable.blocks, {
        'id': z,
        'session_id': s,
        'position': 2,
        'kind': 'ends',
        'distance_m': 70,
        'scoring': 'zones',
        'arrows_per_end': 3,
      });
      await ch1.save(TrainingTable.ends, {
        'id': ez,
        'block_id': z,
        'position': 1,
        'arrows': 3,
        'scores': [10, 9, 0],
      });
      await ch1.save(TrainingTable.goals, {
        'month': '2026-12-01',
        'arrows': 3000,
      });
      final r1 = await ch1.sync();
      expect(r1.rejected, isEmpty);
      expect(r1.pushed, 6);
      expect(r1.offline, isFalse);

      final r2 = await ch2.sync();
      expect(r2.pulled, 6);
      expect((await store2.row(a.id, TrainingTable.ends, e))!.data['hits'], 4);
      expect((await store2.row(a.id, TrainingTable.ends, ez))!.data['scores'], [
        10,
        9,
        0,
      ]);
      expect(
        (await store2.row(
          a.id,
          TrainingTable.goals,
          '2026-12-01',
        ))!.data['arrows'],
        3000,
      );

      // правка со второго телефона и удаление подхода доходят до первого
      await ch2.save(TrainingTable.sessions, {
        'id': s,
        'started_at': (await store2.row(
          a.id,
          TrainingTable.sessions,
          s,
        ))!.data['started_at'],
        'ended_at': DateTime.now().toUtc().toIso8601String(),
        'mood': 'good',
        'note': 'стрела 3 уходит влево',
      });
      await ch2.delete(TrainingTable.ends, e);
      expect((await ch2.sync()).pushed, 2);
      await ch1.sync();
      final rows = await sb.rows(
        'select mood, note from public.training_session where id = @id::uuid',
        {'id': s},
      );
      expect(rows.single, {'mood': 'good', 'note': 'стрела 3 уходит влево'});
    },
  );

  test(
    'a match from the diary is accepted and reaches another phone',
    () async {
      final a = await sb.newUser('matcher');
      final (ch1, store1) = await phone(a);
      final (ch2, store2) = await phone(a);
      final diary = TrainingDiary(
        ownerId: a.id,
        store: store1,
        channel: ch1,
        autoSync: false,
      );
      addTearDown(diary.close);
      final s = await diary.startSession();
      final virtual = await diary.addMatch(
        s,
        MatchSetup(
          block: BlockSetup.forTarget(
            'jamby',
          ).copyWith(plannedEnds: () => null),
          opponent: OpponentKind.virtual,
          scenario: MatchScenario.catchUp,
          level: 0.6123,
          startDiff: -3,
        ),
      );
      await diary.addMatchEnd(virtual, hits: 4, opponentHits: 3);
      final person = await diary.addMatch(
        s,
        MatchSetup(
          block: BlockSetup.forTarget('qalqan_tr'),
          opponent: OpponentKind.person,
          opponentName: 'Ерлан',
          opponentPersonId: 'KZ-10001',
        ),
      );
      await diary.addMatchEnd(
        person,
        scores: [2, 1, 0, 1, 1, 0, 0, 2, 1],
        opponentScores: [1, 1, 1, 0, 2, 0, 0, 0, 1],
      );
      await diary.setShootoffWinner(person, MatchSide.opponent);
      final r = await diary.sync();
      expect(r!.rejected, isEmpty);
      expect(r.offline, isFalse);

      await ch2.sync();
      final other = TrainingDiary(
        ownerId: a.id,
        store: store2,
        channel: ch2,
        autoSync: false,
      );
      addTearDown(other.close);
      final blocks = (await other.session(s))!.blocks;
      expect(blocks.map((b) => b.kind), [BlockKind.match, BlockKind.match]);
      expect(blocks[0].scenario, MatchScenario.catchUp);
      expect(blocks[0].level, 0.612);
      expect(matchScore(blocks[0]).diff, -2);
      expect(blocks[1].opponentPersonId, 'KZ-10001');
      expect(blocks[1].shootoffWinner, MatchSide.opponent);
      expect(blocks[1].ends.single.opponentScores, [1, 1, 1, 0, 2, 0, 0, 0, 1]);
    },
  );

  test(
    'a routine from the diary is accepted and reaches another phone',
    () async {
      final a = await sb.newUser('ritual');
      final (ch1, store1) = await phone(a);
      final (ch2, store2) = await phone(a);
      final diary = TrainingDiary(
        ownerId: a.id,
        store: store1,
        channel: ch1,
        autoSync: false,
      );
      addTearDown(diary.close);
      await diary.saveRoutine(const [
        RoutineStep(title: 'Стойка', seconds: 3),
        RoutineStep(title: 'Хват'),
      ], 'Одна стрела');
      final r = await diary.sync();
      expect(r!.rejected, isEmpty);
      await ch2.sync();
      final other = TrainingDiary(
        ownerId: a.id,
        store: store2,
        channel: ch2,
        autoSync: false,
      );
      addTearDown(other.close);
      final got = (await other.routine())!;
      expect(got.steps, const [
        RoutineStep(title: 'Стойка', seconds: 3),
        RoutineStep(title: 'Хват'),
      ]);
      expect(got.anchorPhrase, 'Одна стрела');
    },
  );

  test('«Сделал» from the diary is accepted with its training', () async {
    final a = await sb.newUser('drill');
    final (ch1, store1) = await phone(a);
    final diary = TrainingDiary(
      ownerId: a.id,
      store: store1,
      channel: ch1,
      autoSync: false,
    );
    addTearDown(diary.close);
    final s = await diary.startSession();
    await diary.logDrill('pyramid', sessionId: s);
    await diary.logDrill('box_breathing');
    final r = await diary.sync();
    expect(r!.rejected, isEmpty);
    final rows = await sb.rows(
      'select drill_id from public.training_drill_log '
      'where owner_id = @id::uuid order by drill_id',
      {'id': a.id},
    );
    expect(rows, [
      {'drill_id': 'box_breathing'},
      {'drill_id': 'pyramid'},
    ]);
  });

  test('mood 1–5 and the match reflection reach the server', () async {
    final a = await sb.newUser('mood');
    final (ch1, store1) = await phone(a);
    final diary = TrainingDiary(
      ownerId: a.id,
      store: store1,
      channel: ch1,
      autoSync: false,
    );
    addTearDown(diary.close);
    final s = await diary.startSession(moodBefore: 2);
    final m = await diary.addMatch(
      s,
      MatchSetup(
        block: BlockSetup.forTarget('jamby'),
        opponent: OpponentKind.person,
        opponentName: 'Ерлан',
      ),
    );
    await diary.addMatchEnd(m, hits: 4, opponentHits: 5);
    await diary.setMatchReflection(
      m,
      tags: ['trailing'],
      routineHelped: RoutineHelped.no,
      note: 'руки',
    );
    await diary.finish(s, moodAfter: 5);
    final r = await diary.sync();
    expect(r!.rejected, isEmpty);
    expect(
      await sb.rows(
        'select mood_before, mood_after from public.training_session '
        'where id = @id::uuid',
        {'id': s},
      ),
      [
        {'mood_before': 2, 'mood_after': 5},
      ],
    );
    expect(
      await sb.rows(
        'select reflection_tags::text as tags, routine_helped, reflection_note '
        'from public.training_block where id = @id::uuid',
        {'id': m},
      ),
      [
        {
          'tags': '{trailing}',
          'routine_helped': 'no',
          'reflection_note': 'руки',
        },
      ],
    );
  });

  test('the server refuses bad rows one by one and keeps the rest', () async {
    final a = await sb.newUser('trainer');
    final (ch, store) = await phone(a);
    final s = uuid.v4(), b = uuid.v4(), bad = uuid.v4();
    await ch.save(TrainingTable.sessions, {
      'id': s,
      'started_at': DateTime.now().toUtc().toIso8601String(),
    });
    await ch.save(TrainingTable.blocks, {
      'id': b,
      'session_id': s,
      'position': 1,
      'kind': 'ends',
      'scoring': 'hits',
      'arrows_per_end': 5,
    });
    await ch.save(TrainingTable.ends, {
      'id': bad,
      'block_id': b,
      'position': 1,
      'arrows': 5,
      'hits': 7,
    });
    final r = await ch.sync();
    expect(r.pushed, 2);
    expect(r.rejected, [(TrainingTable.ends, bad, 'training_invalid')]);
    expect(
      (await store.row(a.id, TrainingTable.ends, bad))!.rejected,
      'training_invalid',
    );
  });

  test('another account neither sees nor overwrites the diary', () async {
    final a = await sb.newUser('owner');
    final b = await sb.newUser('stranger');
    final (cha, _) = await phone(a);
    final (chb, storeb) = await phone(b);
    final s = uuid.v4();
    await cha.save(TrainingTable.sessions, {
      'id': s,
      'started_at': DateTime.now().toUtc().toIso8601String(),
      'note': 'mine',
    });
    await cha.sync();

    expect((await chb.sync()).pulled, 0);
    await chb.save(TrainingTable.sessions, {
      'id': s,
      'started_at': DateTime.now().toUtc().toIso8601String(),
      'note': 'stolen',
    });
    final r = await chb.sync();
    expect(r.rejected, [(TrainingTable.sessions, s, 'training_foreign_id')]);
    expect(await storeb.rows(b.id, TrainingTable.sessions), hasLength(1));
    final rows = await sb.rows(
      'select note from public.training_session where id = @id::uuid',
      {'id': s},
    );
    expect(rows.single['note'], 'mine');
  });

  test('a phone signed in as someone else is not used for the diary', () async {
    final a = await sb.newUser('owner');
    final b = await sb.newUser('other');
    final store = await DriftTrainingStore.open(NativeDatabase.memory());
    addTearDown(store.close);
    final client = await sb.signIn(b);
    addTearDown(client.dispose);
    final ch = TrainingChannel(
      ownerId: a.id,
      store: store,
      transport: SupabaseTrainingTransport(client),
    );
    await ch.save(TrainingTable.sessions, {
      'id': uuid.v4(),
      'started_at': DateTime.now().toUtc().toIso8601String(),
    });
    final r = await ch.sync();
    expect(r.needsLogin, isTrue);
    expect(await store.dirty(a.id), hasLength(1));
  });
}
