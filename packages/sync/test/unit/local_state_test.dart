import 'package:nysana_core/nysana_core.dart' as core;
import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

final _puta = core.altynOrdaPresetDrafts
    .firstWhere((d) => d.key == 'puta')
    .params;

final scope = StageScope(
  stageId: 's',
  kind: 'qualification',
  disciplineParams: _puta,
  fieldEntryIds: const ['a', 'b'],
);

Map<String, Object?> end(String entry, int n) => {
  'subject': 'end',
  'entry_id': entry,
  'end': n,
};

List<int> hits(int n) => [for (var i = 0; i < 9; i++) i < n ? 1 : 0];

Map<String, Object?> scorePayload(String entry, int n, int value) => {
  'subject': end(entry, n),
  'value': {'kind': 'arrows', 'arrows': hits(value)},
};

ServerEvent received(
  String id,
  int seq,
  Map<String, Object?> payload, {
  String unit = 'U1',
  String person = 'p1',
  String type = 'score.entered',
  int unitEventNo = 1,
}) => ServerEvent(
  eventId: id,
  cursor: SyncCursor('$seq', seq, seq),
  type: type,
  stageId: 's',
  unitId: unit,
  side: 1,
  level: 'unit',
  source: 'device',
  authorPersonId: person,
  payload: payload,
  effectiveAt: DateTime.utc(2026, 9, 27, 10),
  unitEventNo: unitEventNo,
  stageEventNoSeen: 0,
);

var _seq = 0;
OutboxEntry queued(
  String id,
  Map<String, Object?> payload, {
  String type = 'score.entered',
  String person = 'p1',
  SendState state = SendState.pending,
  ServerStatus? status,
  String? supersedes,
}) => OutboxEntry.forEnvelope(
  {
    'event_id': id,
    'tournament_id': 't',
    'stage_id': 's',
    'author_user_id': 'u-$person',
    'type': type,
    'payload': payload,
    'supersedes_event_id': ?supersedes,
    'client_recorded_at': '2026-09-27T10:05:00.000Z',
  },
  ++_seq,
  authorPersonId: person,
).copyWith(sendState: state, serverStatus: status);

core.UnitScore? unit(LocalStage s, String key) =>
    s.unitScores.where((u) => u.unitKey == key).firstOrNull;

void main() {
  test('my queued re-entry follows the server events of the unit', () {
    final s = buildLocalStage(
      scope,
      [received('r1', 1, scorePayload('a', 1, 9))],
      [queued('q1', scorePayload('a', 1, 3))],
    );
    expect(unit(s, 'end:a:1')!.total, 3);
    expect(unit(s, 'end:a:1')!.flags, isEmpty);
    expect(s.unsentEventIds, {'q1'});
    expect(s.localUnitKeys, {
      'end:a:1': {'q1'},
    });
    expect(s.events.last.eventId, 'q1');
    expect(s.events.last.unitId, 'U1');
    expect(s.events.last.unitEventNo, 2);
  });

  test('another judge with another value is a conflict', () {
    final s = buildLocalStage(
      scope,
      [received('r1', 1, scorePayload('a', 1, 9))],
      [queued('q1', scorePayload('a', 1, 3), person: 'p2')],
    );
    expect(unit(s, 'end:a:1')!.flags.single['code'], 'score_conflict');
    expect(unitStatus(s, 'end:a:1'), ScreenStatus.notSent);
  });

  test('a correction of a received event resolves to its unit', () {
    final s = buildLocalStage(
      scope,
      [received('r1', 1, scorePayload('a', 1, 9))],
      [
        queued(
          'q1',
          {
            'value': {'kind': 'arrows', 'arrows': hits(5)},
            'reason_code': 'judge_error',
          },
          type: 'score.corrected',
          supersedes: 'r1',
        ),
      ],
    );
    expect(s.events.last.unitId, 'U1');
    expect(s.localUnitKeys.keys, ['end:a:1']);
  });

  test('only accepted answers fold; received events are not doubled', () {
    const accepted = ServerStatus(IngestStatus.accepted);
    final s = buildLocalStage(
      scope,
      [received('r1', 1, scorePayload('a', 1, 9))],
      [
        queued(
          'r1',
          scorePayload('a', 1, 9),
          state: SendState.acked,
          status: accepted,
        ),
        queued(
          'ok',
          scorePayload('a', 2, 4),
          state: SendState.acked,
          status: accepted,
        ),
        queued(
          'rej',
          scorePayload('a', 3, 4),
          state: SendState.acked,
          status: const ServerStatus(IngestStatus.rejected),
        ),
        queued(
          'q',
          scorePayload('a', 4, 4),
          state: SendState.acked,
          status: const ServerStatus(IngestStatus.quarantined),
        ),
      ],
    );
    expect([for (final e in s.events) e.eventId], ['r1', 'ok']);
    expect(s.unconfirmedEventIds, {'ok'});
    expect(s.unsentEventIds, isEmpty);
    // своя новая единица — локальный ключ
    expect(s.events.last.unitId, 'local:end:a:2');
  });

  test('a queued stage event takes the next stage number', () {
    final s = buildLocalStage(
      scope,
      [
        ServerEvent(
          eventId: 'st',
          cursor: const SyncCursor('1', 1, 1),
          type: 'stage.scoring_closed',
          stageId: 's',
          level: 'stage',
          source: 'device',
          authorPersonId: 'hj',
          payload: const {},
          effectiveAt: DateTime.utc(2026),
          stageEventNo: 4,
        ),
      ],
      [queued('v', const {}, type: 'stage.validated')],
    );
    expect(s.events.last.stageEventNo, 5);
  });

  test('broken discipline params are an error, not a crash', () {
    final s = buildLocalStage(
      StageScope(
        stageId: 's',
        kind: 'qualification',
        disciplineParams: const {},
      ),
      const [],
      const [],
    );
    expect(s.error, isNotNull);
    expect(s.unitScores, isEmpty);
  });

  group('unit status', () {
    final base = [received('r1', 7, scorePayload('a', 1, 9))];
    ServerUnitScore server({int total = 9, int seq = 7}) => ServerUnitScore(
      unitId: 'U1',
      side: 1,
      arrows: hits(total),
      total: total,
      flags: const [],
      computedAtSeq: seq,
    );

    test('confirmed, unofficial and diverged', () {
      final s = buildLocalStage(scope, base, const []);
      expect(unitStatus(s, 'end:a:1'), ScreenStatus.unofficial);
      expect(
        unitStatus(s, 'end:a:1', server: server()),
        ScreenStatus.serverConfirmed,
      );
      // сервер ещё не досчитал до полученного
      expect(
        unitStatus(s, 'end:a:1', server: server(total: 1, seq: 6)),
        ScreenStatus.unofficial,
      );
      expect(
        unitStatus(s, 'end:a:1', server: server(total: 1)),
        ScreenStatus.diverged,
      );
    });

    test('my unconfirmed event keeps the unit unofficial', () {
      final s = buildLocalStage(scope, base, [
        queued(
          'ok',
          scorePayload('a', 1, 2),
          state: SendState.acked,
          status: const ServerStatus(IngestStatus.accepted),
        ),
      ]);
      expect(
        unitStatus(s, 'end:a:1', server: server()),
        ScreenStatus.unofficial,
      );
    });

    test('published stage', () {
      final s = buildLocalStage(
        StageScope(
          stageId: 's',
          kind: 'qualification',
          disciplineParams: _puta,
          fieldEntryIds: const ['a', 'b'],
          lifecycle: 'published',
        ),
        base,
        const [],
      );
      expect(unitStatus(s, 'end:a:1'), ScreenStatus.published);
    });

    test('a conflict needs the head judge once sent', () {
      final s = buildLocalStage(scope, base, [
        queued(
          'x',
          scorePayload('a', 1, 2),
          person: 'p2',
          state: SendState.acked,
          status: const ServerStatus(IngestStatus.accepted),
        ),
      ]);
      expect(unitStatus(s, 'end:a:1'), ScreenStatus.needsHeadJudge);
    });
  });

  test('event status follows the server answer', () {
    final e = queued('e', scorePayload('a', 1, 1));
    expect(eventStatus(e), ScreenStatus.notSent);
    ScreenStatus of(ServerStatus s, {ScreenStatus? unit}) => eventStatus(
      e.copyWith(sendState: SendState.acked, serverStatus: s),
      unit: unit,
    );
    expect(
      of(const ServerStatus(IngestStatus.rejected)),
      ScreenStatus.rejected,
    );
    expect(
      of(const ServerStatus(IngestStatus.duplicateMismatch)),
      ScreenStatus.conflict,
    );
    expect(
      of(const ServerStatus(IngestStatus.quarantined)),
      ScreenStatus.quarantined,
    );
    expect(
      of(
        const ServerStatus(
          IngestStatus.quarantined,
          quarantineOutcome: 'accept',
        ),
      ),
      ScreenStatus.unofficial,
    );
    expect(
      of(
        const ServerStatus(IngestStatus.accepted),
        unit: ScreenStatus.serverConfirmed,
      ),
      ScreenStatus.serverConfirmed,
    );
  });

  test('LocalState reads the scope, events and queue from the store', () async {
    final store = MemoryStore();
    await store.putScope('t', {
      'stages': [scope.toJson()],
    });
    await store.putEvents('t', 'u1', [
      received('r1', 1, scorePayload('a', 1, 9)),
    ], const SyncCursor('1', 1, 1));
    await store.appendOutbox({
      'event_id': 'q1',
      'tournament_id': 't',
      'stage_id': 's',
      'author_user_id': 'u1',
      'type': 'score.entered',
      'payload': scorePayload('b', 1, 4),
      'client_recorded_at': '2026-09-27T10:05:00.000Z',
    }, authorPersonId: 'p1');
    final s = (await LocalState(store).stage('t', 's'))!;
    expect(unit(s, 'end:a:1')!.total, 9);
    expect(unit(s, 'end:b:1')!.total, 4);
    expect(await LocalState(store).stage('t', 'other'), isNull);
  });
}
