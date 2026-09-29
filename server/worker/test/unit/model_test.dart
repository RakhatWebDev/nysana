import 'package:nysana_worker/src/model.dart';
import 'package:test/test.dart';

import '../support/memory_store.dart';

StoredEvent _event({
  int seq = 1,
  String txId = '100',
  String? stageId = 'stage-1',
  String? unitId,
  String type = 'end.recorded',
  String level = 'unit',
  Map<String, Object?> payload = const {'value': 1},
  String? supersedesEventId,
  String? authorityRef,
  String authorPersonId = 'person-1',
  String? onBehalfOfPersonId,
  String source = 'device',
  int? unitEventNo = 3,
  int? stageEventNo,
  int? stageEventNoSeen,
  DateTime? effectiveAt,
  String ingestStatus = 'accepted',
  bool admitted = true,
}) => StoredEvent(
  seq: seq,
  txId: txId,
  eventId: 'event-$seq',
  tournamentId: 't-1',
  stageId: stageId,
  unitId: unitId,
  type: type,
  level: level,
  payload: payload,
  supersedesEventId: supersedesEventId,
  authorityRef: authorityRef,
  authorPersonId: authorPersonId,
  onBehalfOfPersonId: onBehalfOfPersonId,
  source: source,
  unitEventNo: unitEventNo,
  stageEventNo: stageEventNo,
  stageEventNoSeen: stageEventNoSeen,
  effectiveAt: effectiveAt ?? DateTime.utc(2026, 9, 25, 12, 0, 0),
  ingestStatus: ingestStatus,
  admitted: admitted,
);

void main() {
  group('StoredEvent.toCoreEvent', () {
    test('carries every field through to the core event', () {
      final e = _event(
        seq: 42,
        stageId: 'stage-7',
        unitId: 'unit-3',
        type: 'end.recorded',
        payload: {'subject': 'end'},
        supersedesEventId: 'event-old',
        authorityRef: 'authority-1',
        authorPersonId: 'person-9',
        onBehalfOfPersonId: 'person-10',
        source: 'paper',
        unitEventNo: 5,
        stageEventNo: 6,
        stageEventNoSeen: 4,
      );

      final core = e.toCoreEvent();

      expect(core.eventId, e.eventId);
      expect(core.type, e.type);
      expect(core.stageId, 'stage-7');
      expect(core.unitId, 'unit-3');
      expect(core.authorPersonId, 'person-9');
      expect(core.onBehalfOfPersonId, 'person-10');
      expect(core.source, 'paper');
      expect(core.supersedesEventId, 'event-old');
      expect(core.authorityRef, 'authority-1');
      expect(core.unitEventNo, 5);
      expect(core.stageEventNo, 6);
      expect(core.stageEventNoSeen, 4);
      expect(core.seq, 42);
      expect(core.payload, {'subject': 'end'});
    });

    test('a null stageId becomes the empty string on the core event', () {
      final e = _event(stageId: null);

      expect(e.toCoreEvent().stageId, '');
    });

    test('effectiveAtMs is the UTC millisecond timestamp', () {
      // Local (non-UTC) DateTime that names the same instant as the UTC one
      // below — toCoreEvent must convert through UTC, not read wall-clock
      // fields directly.
      final local = DateTime.utc(2026, 9, 25, 8, 30, 15, 250).toLocal();
      final e = _event(effectiveAt: local);

      expect(
        e.toCoreEvent().effectiveAtMs,
        DateTime.utc(2026, 9, 25, 8, 30, 15, 250).millisecondsSinceEpoch,
      );
    });
  });

  group('Cursor', () {
    test('orders by tx_id first, then by seq', () {
      const a = Cursor('99', 1000);
      const b = Cursor('100', 1);
      const c = Cursor('100', 2);

      expect(a.compareTo(b), lessThan(0));
      expect(b.compareTo(c), lessThan(0));
      expect(c.compareTo(a), greaterThan(0));
      expect(const Cursor('100', 5).compareTo(const Cursor('100', 5)), 0);
    });

    test('equality and hashCode are structural', () {
      expect(const Cursor('100', 5), const Cursor('100', 5));
      expect(const Cursor('100', 5).hashCode, const Cursor('100', 5).hashCode);
      expect(const Cursor('100', 5), isNot(const Cursor('100', 6)));
    });
  });

  group('MemoryStore.readAbove', () {
    test(
      'withholds events at or above the horizon and returns the rest in order',
      () async {
        final store = MemoryStore()
          ..addEvent(_event(seq: 3, txId: '100'))
          ..addEvent(_event(seq: 1, txId: '100'))
          ..addEvent(_event(seq: 1, txId: '101'))
          ..addEvent(_event(seq: 1, txId: '102'));
        store.horizon = const Cursor('101', 1);

        final (events, cursor) = await store.readAbove('t-1', null);

        expect(events.map((e) => e.cursor).toList(), [
          const Cursor('100', 1),
          const Cursor('100', 3),
        ]);
        expect(cursor, const Cursor('100', 3));
      },
    );

    test('only returns events strictly after the given cursor', () async {
      final store = MemoryStore()
        ..addEvent(_event(seq: 1, txId: '100'))
        ..addEvent(_event(seq: 2, txId: '100'))
        ..addEvent(_event(seq: 3, txId: '100'));

      final (events, cursor) = await store.readAbove(
        't-1',
        const Cursor('100', 1),
      );

      expect(events.map((e) => e.seq).toList(), [2, 3]);
      expect(cursor, const Cursor('100', 3));
    });

    test('an empty result carries a null cursor', () async {
      final store = MemoryStore();

      final (events, cursor) = await store.readAbove('t-1', null);

      expect(events, isEmpty);
      expect(cursor, isNull);
    });
  });
}
