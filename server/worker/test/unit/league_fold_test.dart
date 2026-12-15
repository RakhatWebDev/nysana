import 'package:nysana_core/nysana_core.dart';
import 'package:nysana_worker/src/fold.dart';
import 'package:nysana_worker/src/model.dart';
import 'package:nysana_worker/src/snapshot.dart';
import 'package:nysana_worker/src/store.dart';
import 'package:test/test.dart';

/// Лига Жамбы, но 1 подход по 1 стреле — чтобы матч был в два события.
Map<String, Object?> _leagueParams() => {
  'stages': [
    {
      'format': 'league.round_robin@1',
      'params': {
        'match': {
          'format': 'match.sets@1',
          'params': {
            'ends': 1,
            'arrows_per_end': 1,
            'arrow_values': [0, 1],
            'input': 'per_arrow',
            'entry_mode': 'single',
          },
        },
        'points': {'win': 3, 'draw': 1, 'loss': 0},
      },
    },
  ],
};

var _seq = 0;

StoredEvent _event(
  String type,
  Map<String, Object?> payload, {
  String? unitId,
  String level = 'unit',
}) {
  _seq++;
  return StoredEvent(
    seq: _seq,
    txId: '1',
    eventId: 'ev-${_seq.toString().padLeft(4, '0')}',
    tournamentId: 't-1',
    stageId: 'l',
    type: type,
    level: level,
    payload: payload,
    unitId: unitId,
    authorPersonId: 'judge-1',
    source: 'device',
    stageEventNo: _seq,
    effectiveAt: DateTime.utc(2027, 1, 20, 10, 0, _seq),
    ingestStatus: 'accepted',
    admitted: true,
  );
}

void main() {
  const entries = ['a', 'b', 'c'];
  final fixtures = roundRobinSchedule(entries);
  final matches = [
    for (final f in fixtures)
      StageMatch(
        matchId: 'm-${f.tour}-${f.pairIndex + 1}',
        kind: 'main',
        round: f.tour,
        position: f.pairIndex + 1,
      ),
  ];

  List<StoredEvent> events() {
    _seq = 0;
    final started = _event('stage.started', {
      'entries': [
        for (final e in entries) {'entry_id': e},
      ],
      'matches': [
        for (final m in matches)
          {
            'match_id': m.matchId,
            'kind': 'main',
            'round': m.round,
            'position': m.position,
          },
      ],
    }, level: 'stage');
    final f = fixtures.first;
    final id = 'm-${f.tour}-${f.pairIndex + 1}';
    Map<String, Object?> subject(int side, String entry) => {
      'subject': 'round',
      'match_id': id,
      'round': 1,
      'side': side,
      'entry_id': entry,
    };
    return [
      started,
      _event('score.entered', {
        'subject': subject(1, f.entry1),
        'value': {
          'kind': 'arrows',
          'arrows': [1],
        },
      }, unitId: 'u-1'),
      _event('score.submitted', {
        'subject': subject(1, f.entry1),
      }, unitId: 'u-1'),
      _event('score.entered', {
        'subject': subject(2, f.entry2),
        'value': {
          'kind': 'arrows',
          'arrows': [0],
        },
      }, unitId: 'u-1'),
      _event('score.submitted', {
        'subject': subject(2, f.entry2),
      }, unitId: 'u-1'),
      _event(
        'match.completed',
        {'match_id': id},
        unitId: 'u-m',
        level: 'match',
      ),
    ];
  }

  StageInputs inputs() => StageInputs(
    stageId: 'l',
    tournamentId: 't-1',
    competitionId: 'c-1',
    stageKind: 'round_robin',
    stageSeq: 1,
    stageParams: const {},
    disciplineParams: _leagueParams(),
    fieldEntryIds: entries,
    matches: matches,
    events: events(),
  );

  test('round_robin stage builds a league snapshot in stage.started order', () {
    final snap = buildSnapshot(inputs());
    expect(snap, isA<LeagueSnap>());
    final l = snap! as LeagueSnap;
    expect(l.core.entries, entries);
    expect(l.core.matches, hasLength(3));
    expect(l.competitionId, 'c-1');
  });

  test('fold writes matches, the table and no final ranking yet', () {
    final i = inputs();
    final set = foldStage(buildSnapshot(i)!, i.events, coreVersion: 'test');
    expect(set['proj_stage_status'].single['error'], isNull);
    expect(set['proj_stage_status'].single['flags'], isEmpty);
    final played = set['proj_match'].firstWhere(
      (r) => r['status'] == 'decided',
    );
    final f = fixtures.first;
    expect(played['winner_entry'], f.entry1);
    expect((played['state']! as Map)['tour'], 1);
    final first = set['proj_standing'].firstWhere((r) => r['rank'] == 1);
    expect(first['entry_id'], f.entry1);
    expect(first['total'], 3);
    expect((first['tiebreak']! as Map)['sets'], 1);
    expect(set['proj_final_ranking'], isEmpty);
    expect(set['proj_unit_score'], isNotEmpty);
  });
}
