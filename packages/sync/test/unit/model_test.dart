import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

void main() {
  final at = DateTime.utc(2026, 9, 27, 10);

  test('cursors compare as the server does, xid8 numerically', () {
    const a = SyncCursor('9', 5, 5);
    const b = SyncCursor('10', 1, 1);
    expect(a.compareTo(b), lessThan(0));
    expect(const SyncCursor('10', 2, 1) > b, isTrue);
    expect(const SyncCursor('10', 1, 2) > b, isTrue);
    expect(SyncCursor.start.compareTo(a), lessThan(0));
    expect(
      SyncCursor(
        '18446744073709551615',
        1,
        1,
      ).compareTo(const SyncCursor('9223372036854775808', 1, 1)),
      greaterThan(0),
    );
  });

  test('every model survives its JSON form', () {
    const status = ServerStatus(
      IngestStatus.quarantined,
      reason: 'manual_import',
      duplicate: true,
      quarantineOutcome: 'accept',
    );
    final entry = OutboxEntry(
      eventId: 'e1',
      clientSeq: 7,
      tournamentId: 't',
      authorUserId: 'u',
      leaseId: 'l',
      envelope: const {
        'event_id': 'e1',
        'stage_id': 's',
        'payload': {'a': 1},
      },
      sendState: SendState.acked,
      serverStatus: status,
    );
    final event = ServerEvent(
      eventId: 'e1',
      cursor: const SyncCursor('12', 3, 4),
      type: 'score.entered',
      stageId: 's',
      unitId: 'u1',
      side: 1,
      level: 'end',
      source: 'device',
      authorPersonId: 'p',
      payload: const {'x': 1},
      effectiveAt: at,
      unitEventNo: 2,
    );
    final lease = Lease(
      id: 'l',
      tournamentId: 't',
      deviceId: 'd',
      personId: 'p',
      scope: const {
        'targets': ['1'],
      },
      expiresAt: at,
    );
    final session = SavedSession(userId: 'u', savedAt: at);
    final device = DeviceMeta(
      deviceId: 'd',
      label: 'Tablet 1',
      platform: 'android',
    ).withRevokedAt(at);

    expect(ServerStatus.fromJson(status.toJson()), status);
    expect(OutboxEntry.fromJson(entry.toJson()), entry);
    expect(ServerEvent.fromJson(event.toJson()), event);
    expect(Lease.fromJson(lease.toJson()), lease);
    expect(SavedSession.fromJson(session.toJson()), session);
    expect(DeviceMeta.fromJson(device.toJson()), device);
    expect(
      const SyncCursor('1', 2, 3),
      SyncCursor.fromJson(const SyncCursor('1', 2, 3).toJson()),
    );
  });

  test('ingest statuses map to the wire names', () {
    for (final s in IngestStatus.values) {
      expect(IngestStatus.fromWire(s.wire), s);
    }
    expect(IngestStatus.duplicateMismatch.wire, 'duplicate_mismatch');
    expect(() => IngestStatus.fromWire('duplicate'), throwsFormatException);
  });

  test('a lease is active before expiry unless revoked', () {
    final lease = Lease(
      id: 'l',
      tournamentId: 't',
      deviceId: 'd',
      personId: 'p',
      scope: const {},
      expiresAt: at,
    );
    expect(lease.isActiveAt(at.subtract(const Duration(seconds: 1))), isTrue);
    expect(lease.isActiveAt(at), isFalse);
    expect(
      lease
          .copyWith(revoked: true)
          .isActiveAt(at.subtract(const Duration(hours: 1))),
      isFalse,
    );
  });

  test('a server event becomes a core event with its own seq', () {
    final e = ServerEvent(
      eventId: 'e1',
      cursor: const SyncCursor('12', 3, 4),
      type: 'timer.stopped',
      stageId: 's',
      level: 'stage',
      source: 'device',
      authorPersonId: 'p',
      payload: const {},
      effectiveAt: at,
    ).toCoreEvent();
    expect(e.seq, 4);
    expect(e.effectiveAtMs, at.millisecondsSinceEpoch);
  });
}
