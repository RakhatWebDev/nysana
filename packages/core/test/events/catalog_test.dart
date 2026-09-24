import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

const u1 = '00000000-0000-7000-8000-000000000001';
const u2 = '00000000-0000-7000-8000-000000000002';

/// Корректный пример payload для КАЖДОГО типа каталога.
final examples = <String, Map<String, Object?>>{
  'score.entered': {
    'subject': {'subject': 'end', 'entry_id': u1, 'end': 1},
    'value': {
      'kind': 'arrows',
      'arrows': [1, 0, null],
    },
  },
  'score.submitted': {
    'subject': {
      'subject': 'round',
      'match_id': u1,
      'round': 1,
      'side': 1,
      'entry_id': u2,
    },
  },
  'score.corrected': {
    'value': {'kind': 'total', 'total': 7},
    'reason_code': 'protest_upheld',
  },
  'score.voided': {'reason_code': 'entered_by_mistake'},
  'match.completed': {'match_id': u1},
  'shootoff.measured': {
    'match_id': u1,
    'side': 2,
    'entry_id': u2,
    'distance_mm': 41,
  },
  'shootoff.judged': {
    'match_id': u1,
    'winner_side': 1,
    'reason_code': 'closest_to_center',
  },
  'confirmation.recorded': {
    'subject': {'subject': 'end', 'entry_id': u1, 'end': 3},
    'outcome': 'accepted',
  },
  'protest.filed': {
    'protest_id': u2,
    'subject': {'subject': 'end', 'entry_id': u1, 'end': 3},
  },
  'protest.decision_signed': {'protest_id': u2, 'outcome': 'rejected'},
  'appeal.filed': {'appeal_id': u1, 'protest_id': u2},
  'appeal.decided': {'appeal_id': u1, 'outcome': 'upheld'},
  'tie.resolved': {
    'groups': [
      {
        'group_key': 'tb:45',
        'members': [u1, u2],
        'order': [u2, u1],
        'method': 'draw',
        'reason_code': 'draw_lots',
        'draw_entropy': '9f3a',
      },
      {
        'group_key': 'tb:40',
        'members': [u1, u2],
        'order': [u1, u2],
        'method': 'shootoff',
        'reason_code': 'repeated_shooting',
        'shootoff_scores': [
          {
            'entry_id': u1,
            'total': 7,
            'arrows': [1, 1, 1, 1, 1, 1, 1, 0, 0],
          },
          {'entry_id': u2, 'total': 5},
        ],
      },
    ],
  },
  'entry.status_changed': {
    'entry_id': u1,
    'status': 'dns',
    'reason_code': 'did_not_start',
  },
  'target.reassigned': {'entry_id': u1, 'target_no': 12, 'position': 'A'},
  'seed.swapped': {'seed_a': 3, 'seed_b': 4, 'reason_code': 'jury_decision'},
  'bracket.override': {
    'match_id': u1,
    'side': 1,
    'entry_id': null,
    'reason_code': 'jury_decision',
  },
  'stage.started': {
    'entries': [
      {'entry_id': u1, 'target_no': 12, 'position': 'A'},
    ],
    'seeds': [u1, null],
    'matches': [
      {'match_id': u2, 'kind': 'main', 'round': 1, 'position': 1},
    ],
  },
  'stage.scoring_closed': {},
  'stage.validated': {},
  'stage.certified': {},
  'stage.published': {},
  'certification.revoked': {'reason_code': 'protest_upheld'},
  'stage.protest_window_changed': {
    'duration_s': 600,
    'anchor': 'match_completed',
  },
  'rules.approve': {
    'tournament_discipline_id': u1,
    'rules_hash':
        '015abd7f5cc57a2dd94b7590f04ad8084273905ee33ec5cebeae62276a97f862',
  },
  'rules.reapproval_signed': {
    'tournament_discipline_id': u1,
    'from_version': 1,
    'to_version': 2,
    'reason_code': 'core_bug',
  },
  'quarantine.resolved': {
    'outcome': 'accept',
    'filter': {'device_id': u1, 'client_seq_from': 10, 'client_seq_to': 40},
  },
  'timer.started': {'phase': 'end', 'duration_s': 180},
  'timer.paused': {'remaining_ms': 42000},
  'timer.stopped': {},
  'stage.legacy_certified': {},
  'match.legacy_result': {'match_id': u1, 'winner_entry_id': u2},
  'protest.legacy_decided': {'protest_id': u2, 'outcome': 'rejected'},
};

void main() {
  test('every catalog type has a valid example and vice versa', () {
    expect(examples.keys.toSet(), eventCatalog.keys.toSet());
    for (final e in examples.entries) {
      expect(validatePayload(e.key, e.value), isEmpty, reason: e.key);
    }
  });

  test('unknown type is rejected', () {
    expect(validatePayload('score.guessed', {}), [
      '\$: unknown event type score.guessed',
    ]);
  });

  test('extra field, non-integer arrow and wrong subject are rejected', () {
    final withExtra = {...examples['score.voided']!, 'athlete_name': 'x'};
    expect(validatePayload('score.voided', withExtra), [
      '\$.athlete_name: unexpected field',
    ]);
    expect(
      validatePayload('score.entered', {
        'subject': {'subject': 'end', 'entry_id': u1, 'end': 1},
        'value': {
          'kind': 'arrows',
          'arrows': [1.5],
        },
      }),
      ['\$.value.arrows[0]: must be an integer'],
    );
    expect(
      validatePayload('score.submitted', {
        'subject': {'subject': 'lap', 'entry_id': u1},
      }),
      ['\$.subject.subject: must be one of [end, round, shootoff]'],
    );
  });

  test('tie.resolved group_key must look like a core tie-group key', () {
    Map<String, Object?> withKey(String key) => {
      'groups': [
        {
          'group_key': key,
          'members': [u1, u2],
          'order': [u2, u1],
          'method': 'protocol',
          'reason_code': 'x',
        },
      ],
    };
    expect(validatePayload('tie.resolved', withKey('tb:')), isEmpty);
    expect(validatePayload('tie.resolved', withKey('tb:45,3,0')), isEmpty);
    expect(validatePayload('tie.resolved', withKey('group-1')), [
      '\$.groups[0].group_key: does not match pattern',
    ]);
  });

  test('deferred features are marked not enabled in v1', () {
    expect(eventCatalog['appeal.filed']!.enabledInV1, isFalse);
    expect(eventCatalog['appeal.decided']!.enabledInV1, isFalse);
    expect(eventCatalog['score.entered']!.enabledInV1, isTrue);
  });

  test('legacy-only types are marked', () {
    expect(
      eventCatalog.values.where((s) => s.legacyOnly).map((s) => s.type).toSet(),
      {
        'stage.legacy_certified',
        'match.legacy_result',
        'protest.legacy_decided',
      },
    );
  });
}
