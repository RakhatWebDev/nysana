import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/fake_server.dart';

ServerEvent ev(SyncCursor c, {String? id, String stage = 's'}) => ServerEvent(
  eventId: id ?? 'x${c.effTx}',
  cursor: c,
  type: 'timer.stopped',
  stageId: stage,
  level: 'stage',
  source: 'device',
  authorPersonId: 'p',
  payload: const {},
  effectiveAt: DateTime.utc(2026, 9, 27, 10),
);

void main() {
  late MemoryStore store;
  late FakeServer server;
  late Receiver receiver;

  setUp(() {
    store = MemoryStore();
    server = FakeServer(ManualClock(DateTime.utc(2026, 9, 27, 10)));
    receiver = Receiver(store, server, pageSize: 3);
  });

  test('pulls page by page until an empty page', () async {
    for (var i = 0; i < 7; i++) {
      server.publish((c) => ev(c, stage: i.isEven ? 's' : 's2'));
    }
    final r = await receiver.pull('u1', 't');
    expect(r.failed, isFalse);
    expect(r.events, hasLength(7));
    expect(r.stages, {'s', 's2'});
    expect(server.pulls, hasLength(4));
    expect(await store.cursor('t', 'u1'), server.feed.last.$1);
    expect(await store.eventsOfStage('t', 's'), hasLength(4));
    // догнал — следующий pull ничего не приносит
    expect((await receiver.pull('u1', 't')).events, isEmpty);
  });

  test('a marker row moves the cursor without data', () async {
    server.publish(ev);
    server.publishHidden();
    server.publishHidden();
    final r = await receiver.pull('u1', 't');
    expect(r.events, hasLength(1));
    expect(await store.cursor('t', 'u1'), server.feed.last.$1);
    server.publish(ev);
    expect((await receiver.pull('u1', 't')).events, hasLength(1));
    expect(server.pulls.last, server.feed.last.$1);
  });

  test('a failure keeps the pages already stored', () async {
    for (var i = 0; i < 5; i++) {
      server.publish(ev);
    }
    store.faults = (op) => op == 'putEvents' && server.pulls.length == 2;
    await expectLater(receiver.pull('u1', 't'), throwsA(isA<SimulatedCrash>()));
    store.faults = null;
    expect(await store.cursor('t', 'u1'), server.feed[2].$1);
    final r = await receiver.pull('u1', 't');
    expect(
      [for (final e in r.events) e.eventId],
      [for (final f in server.feed.skip(3)) f.$2!.eventId],
    );
  });

  test('offline and expired sessions are reported, not thrown', () async {
    server.publish(ev);
    server.offline = true;
    expect((await receiver.pull('u1', 't')).failed, isTrue);
    server.offline = false;
    server.expired.add('u1');
    final r = await receiver.pull('u1', 't');
    expect(r.failed && r.needsLogin, isTrue);
    server.refreshable.add('u1');
    expect((await receiver.pull('u1', 't')).events, hasLength(1));
  });

  test(
    'an own event is stored by its event_id for the outbox to match',
    () async {
      await store.appendOutbox({
        'event_id': 'mine',
        'tournament_id': 't',
        'author_user_id': 'u1',
      });
      server.publish((c) => ev(c, id: 'mine'));
      await receiver.pull('u1', 't');
      expect((await store.event('mine'))!.eventId, 'mine');
    },
  );

  test('C2: one user pulling first does not hide an earlier event from '
      'another user with a different area, on the same local store', () async {
    // Событие B — видно только B, раньше в журнале сервера.
    final bEvent = server.publish((c) => ev(c, id: 'b1'), visibleTo: {'userB'});
    // Событие A — видно только A, позже в журнале сервера.
    server.publish((c) => ev(c, id: 'a1'), visibleTo: {'userA'});

    // A входит первым и пробегает журнал до конца своей области — курсор
    // на общем локальном хранилище устройства продвигается мимо позиции
    // b1, хотя A её никогда не видел.
    final ra = await receiver.pull('userA', 't');
    expect(ra.events.map((e) => e.eventId), ['a1']);

    // B входит на этом же устройстве и тянет журнал впервые от своего
    // имени: его собственное, более раннее событие должно прийти, а не
    // оказаться позади уже продвинутого курсора A (C2).
    final rb = await receiver.pull('userB', 't');
    expect(
      rb.events.map((e) => e.eventId),
      ['b1'],
      reason:
          'B must still receive their own earlier event even though '
          'A already pulled past its position in the journal',
    );
    expect((await store.event('b1'))!.eventId, bEvent.eventId);
  });

  test('the channel wakes on events, leases and assignments', () {
    expect(Receiver.wakesUp(const StaffSignal('event', {})), isTrue);
    expect(Receiver.wakesUp(const StaffSignal('lease', {})), isTrue);
    expect(Receiver.wakesUp(const StaffSignal('assignment', {})), isTrue);
    expect(Receiver.wakesUp(const StaffSignal('projection', {})), isFalse);
  });
}
