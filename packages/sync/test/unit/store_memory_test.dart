import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/store_contract.dart';

void main() {
  group('contract', () {
    storeContract(() async => MemoryStore(), reopen: (s) async => s);
  });

  test('a crash between the insert and the counter rolls both back', () async {
    final store = MemoryStore();
    await store.appendOutbox(envelope('a'));
    store.faults = (op) => op == 'appendOutbox.seq';
    await expectLater(
      store.appendOutbox(envelope('b')),
      throwsA(isA<SimulatedCrash>()),
    );
    store.faults = null;
    expect(await store.outboxEntry('b'), isNull);
    expect((await store.appendOutbox(envelope('b'))).clientSeq, 2);
  });

  test('a crash before the cursor moves keeps the page out', () async {
    final store = MemoryStore()..faults = (op) => op == 'putEvents.cursor';
    await expectLater(
      store.putEvents('t', 'u1', [
        event('e', const SyncCursor('1', 1, 1)),
      ], const SyncCursor('1', 1, 1)),
      throwsA(isA<SimulatedCrash>()),
    );
    expect(await store.event('e'), isNull);
    expect(await store.cursor('t', 'u1'), SyncCursor.start);
  });
}
