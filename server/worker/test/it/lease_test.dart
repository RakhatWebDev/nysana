import 'package:nysana_worker/src/lease.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

Future<void> resetLease(Connection admin) => admin.execute(
  'update public.worker_lease set epoch = 0, holder = null, heartbeat_at = null '
  'where singleton',
);

Future<Map<String, Object?>> leaseRow(Connection admin) async {
  final r = await admin.execute(
    'select epoch, holder, heartbeat_at from public.worker_lease where singleton',
  );
  return r.first.toColumnMap();
}

void main() {
  late Connection admin;

  setUpAll(() async {
    admin = await open();
  });
  tearDownAll(() => admin.close());
  setUp(() => resetLease(admin));

  test('the first tryAcquire succeeds; a second instance is refused while it '
      'holds the lease', () async {
    final a = await openAsWorker();
    addTearDown(a.close);
    final b = await openAsWorker();
    addTearDown(b.close);
    final leaseA = Lease(a, holder: 'worker-a');
    final leaseB = Lease(b, holder: 'worker-b');

    expect(await leaseA.tryAcquire(), isTrue);
    expect(leaseA.epoch, 1);
    expect(await leaseB.tryAcquire(), isFalse);
  });

  test(
    'after release, the next tryAcquire succeeds and bumps the epoch',
    () async {
      final a = await openAsWorker();
      addTearDown(a.close);
      final b = await openAsWorker();
      addTearDown(b.close);
      final leaseA = Lease(a, holder: 'worker-a');
      final leaseB = Lease(b, holder: 'worker-b');

      expect(await leaseA.tryAcquire(), isTrue);
      expect(await leaseB.tryAcquire(), isFalse);

      await leaseA.release();

      expect(await leaseB.tryAcquire(), isTrue);
      expect(leaseB.epoch, 2);
      expect((await leaseRow(admin))['holder'], 'worker-b');
    },
  );

  test('epoch throws before a successful tryAcquire', () async {
    final a = await openAsWorker();
    addTearDown(a.close);

    expect(() => Lease(a, holder: 'worker-a').epoch, throwsStateError);
  });

  test('heartbeat updates heartbeat_at without changing the epoch', () async {
    final a = await openAsWorker();
    addTearDown(a.close);
    final lease = Lease(a, holder: 'worker-a');
    await lease.tryAcquire();
    final before = (await leaseRow(admin))['heartbeat_at'] as DateTime;

    await Future<void>.delayed(const Duration(milliseconds: 20));
    await lease.heartbeat();

    final row = await leaseRow(admin);
    expect((row['heartbeat_at'] as DateTime).isAfter(before), isTrue);
    expect(row['epoch'], lease.epoch);
  });

  test('proj_begin with a stale epoch throws StaleEpoch and the transaction '
      'writes nothing', () async {
    final a = await openAsWorker();
    addTearDown(a.close);
    final b = await openAsWorker();
    addTearDown(b.close);
    final leaseA = Lease(a, holder: 'worker-a');
    final leaseB = Lease(b, holder: 'worker-b');

    await leaseA.tryAcquire();
    final staleEpoch = leaseA.epoch;
    await leaseA.release();
    await leaseB.tryAcquire();

    const marker = 'attempted-write-should-not-survive';
    await expectLater(
      a.runTx((s) async {
        await projBegin(s, staleEpoch);
        // A real caller never reaches this: it always calls projBegin
        // first and lets a thrown StaleEpoch abort the transaction before
        // any write. This line only proves that guarantee: even a write
        // queued right after the failed check does not survive.
        await s.execute(
          "update public.worker_lease set holder = '$marker' where singleton",
        );
      }),
      throwsA(isA<StaleEpoch>()),
    );

    expect((await leaseRow(admin))['holder'], isNot(marker));
  });

  test('a failed epoch update releases the advisory lock it just took, so '
      'another instance can acquire the lease', () async {
    // authenticated may take an advisory lock but not update worker_lease.
    final a = await open();
    addTearDown(a.close);
    await a.execute('set role authenticated');
    final b = await openAsWorker();
    addTearDown(b.close);

    await expectLater(
      Lease(a, holder: 'worker-a').tryAcquire(),
      throwsA(isA<ServerException>()),
    );

    final leaseB = Lease(b, holder: 'worker-b');
    expect(await leaseB.tryAcquire(), isTrue);
    expect(leaseB.epoch, 1);
  });

  test('isAlive is true on an open lease session and false once it is '
      'closed', () async {
    final a = await openAsWorker();
    final lease = Lease(a, holder: 'worker-a');
    expect(await lease.isAlive(), isTrue);
    await a.close();
    expect(await lease.isAlive(), isFalse);
  });
}
