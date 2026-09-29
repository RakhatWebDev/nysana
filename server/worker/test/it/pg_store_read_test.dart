import 'dart:async';

import 'package:nysana_worker/src/pg_store.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

void main() {
  late Connection admin;

  setUpAll(() async {
    admin = await open();
    await installHelpers(admin);
    // tests.raw_event (helpers.psql) hard-codes the author as u_hj of world
    // 'a': seed it once so raw_event works for any tournament in this file.
    await admin.execute("select tests.world('a')");
  });

  tearDownAll(() async {
    await dropHelpers(admin);
    await admin.close();
  });

  Future<String> orgIdOf(String tournamentId) async {
    final r = await admin.execute(
      Sql.named(
        'select org_id::text from public.tournament where id = @t::uuid',
      ),
      parameters: {'t': tournamentId},
    );
    return r.first.first! as String;
  }

  test(
    'events committed in another transaction come back ordered by (tx_id, seq)',
    () async {
      final w = await newWorld(admin);
      final worker = await openAsWorker();
      addTearDown(worker.close);
      final store = PgStore(worker);

      final e1 = await rawEvent(admin, w.id('s1'), 'score.entered');
      final e2 = await rawEvent(admin, w.id('s1'), 'score.entered');

      final (events, cursor) = await store.readAbove(w.id('t'), null);

      expect(events.map((e) => e.eventId).toList(), [e1, e2]);
      expect(events[0].cursor < events[1].cursor, isTrue);
      expect(cursor, events.last.cursor);
    },
  );

  test('rejected events are not returned', () async {
    final w = await newWorld(admin);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);

    await rawEvent(
      admin,
      w.id('s1'),
      'score.entered',
      extra: {'ingest_status': 'rejected'},
    );
    final accepted = await rawEvent(admin, w.id('s1'), 'score.entered');

    final (events, _) = await store.readAbove(w.id('t'), null);

    expect(events.map((e) => e.eventId).toList(), [accepted]);
  });

  test(
    'admitted is true for accepted and for quarantined-then-accepted events, '
    'false for still-quarantined ones',
    () async {
      final w = await newWorld(admin);
      final worker = await openAsWorker();
      addTearDown(worker.close);
      final store = PgStore(worker);
      final orgId = await orgIdOf(w.id('t'));

      final accepted = await rawEvent(admin, w.id('s1'), 'score.entered');
      final released = await rawEvent(
        admin,
        w.id('s1'),
        'score.entered',
        extra: {'ingest_status': 'quarantined'},
      );
      final stillQuarantined = await rawEvent(
        admin,
        w.id('s1'),
        'score.entered',
        extra: {'ingest_status': 'quarantined'},
      );
      final resolution = await rawEvent(
        admin,
        w.id('s1'),
        'quarantine.resolved',
      );
      await admin.execute(
        Sql.named('''
          insert into public.quarantine_outcome
            (event_id, resolution_event_id, tournament_id, org_id, outcome)
          values (@e::uuid, @r::uuid, @t::uuid, @org::uuid, 'accept')
        '''),
        parameters: {
          'e': released,
          'r': resolution,
          't': w.id('t'),
          'org': orgId,
        },
      );

      final (events, _) = await store.readAbove(w.id('t'), null);
      final byId = {for (final e in events) e.eventId: e};

      expect(byId[accepted]!.admitted, isTrue);
      expect(byId[released]!.admitted, isTrue);
      expect(byId[stillQuarantined]!.admitted, isFalse);
    },
  );

  test(
    'admittedEventsOfStage returns only that stage\'s admitted events, in order',
    () async {
      final w = await newWorld(admin);
      final worker = await openAsWorker();
      addTearDown(worker.close);
      final store = PgStore(worker);

      final e1 = await rawEvent(admin, w.id('s1'), 'score.entered');
      await rawEvent(
        admin,
        w.id('s1'),
        'score.entered',
        extra: {'ingest_status': 'quarantined'},
      );
      final e3 = await rawEvent(admin, w.id('s1'), 'score.entered');
      await rawEvent(admin, w.id('s2'), 'score.entered');

      final events = await store.admittedEventsOfStage(w.id('s1'));

      expect(events.map((e) => e.eventId).toList(), [e1, e3]);
    },
  );

  test('an open transaction holds the horizon: its own row and rows committed '
      'after it stay hidden until it commits', () async {
    final w = await newWorld(admin);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);

    final before = await insertEventBypassingTrigger(admin, w, w.id('s1'));

    final b = await open();
    addTearDown(b.close);
    final holderReady = Completer<void>();
    final releaseHolder = Completer<void>();
    late String held;
    final holderDone = b.runTx((s) async {
      held = await insertEventBypassingTrigger(s, w, w.id('s1'));
      holderReady.complete();
      await releaseHolder.future;
    });
    await holderReady.future;

    final after = await insertEventBypassingTrigger(admin, w, w.id('s1'));

    final (visibleWhileOpen, _) = await store.readAbove(w.id('t'), null);
    expect(visibleWhileOpen.map((e) => e.eventId).toList(), [before]);

    releaseHolder.complete();
    await holderDone;

    final (visibleAfterCommit, _) = await store.readAbove(w.id('t'), null);
    expect(visibleAfterCommit.map((e) => e.eventId).toSet(), {
      before,
      held,
      after,
    });
  });

  test('admittedEventsOfStage stops at the same horizon: an event committed '
      'after a still-open transaction is not folded yet (a recompute cursor '
      'at it would hide the open transaction from stage_fresh)', () async {
    final w = await newWorld(admin);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);

    final before = await insertEventBypassingTrigger(admin, w, w.id('s1'));

    final b = await open();
    addTearDown(b.close);
    final holderReady = Completer<void>();
    final releaseHolder = Completer<void>();
    late String held;
    final holderDone = b.runTx((s) async {
      held = await insertEventBypassingTrigger(s, w, w.id('s1'));
      holderReady.complete();
      await releaseHolder.future;
    });
    await holderReady.future;

    final after = await insertEventBypassingTrigger(admin, w, w.id('s1'));

    final whileOpen = await store.admittedEventsOfStage(w.id('s1'));
    expect(whileOpen.map((e) => e.eventId).toList(), [before]);

    releaseHolder.complete();
    await holderDone;

    final afterCommit = await store.admittedEventsOfStage(w.id('s1'));
    expect(afterCommit.map((e) => e.eventId).toList(), [before, held, after]);
  });

  test(
    'stageInputs is null for a stage without an active stage.started',
    () async {
      final w = await newWorld(admin);
      final worker = await openAsWorker();
      addTearDown(worker.close);
      final store = PgStore(worker);

      expect(await store.stageInputs(w.id('s1')), isNull);
    },
  );

  test('stageInputs for a qualification stage has an empty matches list and '
      'the frozen field entries', () async {
    final w = await newWorld(admin);
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);

    final inputs = await store.stageInputs(w.id('s1'));

    expect(inputs, isNotNull);
    expect(inputs!.stageKind, 'qualification');
    expect(inputs.matches, isEmpty);
    expect(inputs.fieldEntryIds.toSet(), {
      w.id('e1'),
      w.id('e2'),
      w.id('e3'),
      w.id('e4'),
    });
  });

  test('stageInputs is populated once the stage has started', () async {
    final w = await newWorld(admin);
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s2')},
    );
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);

    final inputs = await store.stageInputs(w.id('s2'));

    expect(inputs, isNotNull);
    expect(inputs!.stageId, w.id('s2'));
    expect(inputs.tournamentId, w.id('t'));
    expect(inputs.stageKind, 'elimination');
    expect(inputs.fieldEntryIds.toSet(), {
      w.id('e1'),
      w.id('e2'),
      w.id('e3'),
      w.id('e4'),
    });
    expect(inputs.matches, hasLength(4));
  });

  test('an integral number stored as 1.0 in a jsonb payload reaches the core '
      'as an int (it is an int on JS, a double on the VM)', () async {
    final w = await newWorld(admin);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    final id = await rawEvent(
      admin,
      w.id('s1'),
      'score.entered',
      extra: {
        'payload': {
          'value': {'kind': 'total', 'total': 7},
        },
      },
    );
    await admin.runTx((tx) async {
      await tx.execute(
        'alter table public.event_log disable trigger event_log_append_only',
      );
      await tx.execute(
        Sql.named(
          'update public.event_log set payload = '
          "jsonb_set(payload, '{value,total}', '7.0'::jsonb) "
          'where event_id = @id::uuid',
        ),
        parameters: {'id': id},
      );
      await tx.execute(
        'alter table public.event_log enable trigger event_log_append_only',
      );
    });

    final events = await store.admittedEventsOfStage(w.id('s1'));
    final total =
        (events.singleWhere((e) => e.eventId == id).payload['value']!
            as Map)['total'];
    expect(total, isA<int>());
    expect(total, 7);
  });
}
