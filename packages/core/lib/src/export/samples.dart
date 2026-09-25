/// Корректный payload на каждый тип каталога — основа случаев
/// соответствия триггера и ядра (дополнение §3). Только uuid и коды.
const _e1 = '00000000-0000-7000-8000-00000000e001';
const _e2 = '00000000-0000-7000-8000-00000000e002';
const _m1 = '00000000-0000-7000-8000-00000000a001';
const _p1 = '00000000-0000-7000-8000-00000000c001';
const _a1 = '00000000-0000-7000-8000-00000000c002';
const _td = '00000000-0000-7000-8000-00000000d001';
const _end = {'subject': 'end', 'entry_id': _e1, 'end': 1};

const Map<String, Map<String, Object?>> samplePayloads = {
  'score.entered': {
    'subject': _end,
    'value': {
      'kind': 'arrows',
      'arrows': [1, 0, 1],
    },
  },
  'score.submitted': {'subject': _end},
  'score.corrected': {
    'value': {'kind': 'total', 'total': 5},
    'reason_code': 'typo',
  },
  'score.voided': {'reason_code': 'typo'},
  'match.completed': {'match_id': _m1},
  'shootoff.measured': {
    'match_id': _m1,
    'side': 1,
    'entry_id': _e1,
    'distance_mm': 12,
  },
  'shootoff.judged': {
    'match_id': _m1,
    'winner_side': 2,
    'reason_code': 'judge_call',
  },
  'confirmation.recorded': {'subject': _end, 'outcome': 'accepted'},
  'protest.filed': {'protest_id': _p1, 'subject': _end},
  'protest.decision_signed': {'protest_id': _p1, 'outcome': 'upheld'},
  'appeal.filed': {'appeal_id': _a1, 'protest_id': _p1},
  'appeal.decided': {'appeal_id': _a1, 'outcome': 'rejected'},
  'tie.resolved': {
    'groups': [
      {
        'group_key': 'tb:0,1',
        'members': [_e1, _e2],
        'order': [_e2, _e1],
        'method': 'protocol',
        'reason_code': 'protocol',
      },
    ],
  },
  'entry.status_changed': {
    'entry_id': _e1,
    'status': 'dns',
    'reason_code': 'no_show',
  },
  'target.reassigned': {'entry_id': _e1, 'target_no': 3, 'position': 'A'},
  'seed.swapped': {'seed_a': 1, 'seed_b': 2, 'reason_code': 'error'},
  'bracket.override': {
    'match_id': _m1,
    'side': 1,
    'entry_id': _e1,
    'reason_code': 'error',
  },
  'stage.started': {
    'entries': [
      {'entry_id': _e1, 'target_no': 1, 'position': 'A'},
    ],
  },
  'stage.scoring_closed': {},
  'stage.validated': {},
  'stage.certified': {},
  'stage.published': {},
  'certification.revoked': {'reason_code': 'protest'},
  'stage.protest_window_changed': {
    'duration_s': 1800,
    'anchor': 'match_completed',
  },
  'rules.approve': {
    'tournament_discipline_id': _td,
    'rules_hash':
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
  },
  'rules.reapproval_signed': {
    'tournament_discipline_id': _td,
    'from_version': 1,
    'to_version': 2,
    'reason_code': 'bugfix',
  },
  'quarantine.resolved': {
    'outcome': 'accept',
    'event_ids': [_p1],
  },
  'timer.started': {'phase': 'end_1', 'duration_s': 180},
  'timer.paused': {'remaining_ms': 1000},
  'timer.stopped': {},
  'stage.legacy_certified': {},
  'match.legacy_result': {'match_id': _m1, 'winner_entry_id': _e1},
  'protest.legacy_decided': {'protest_id': _p1, 'outcome': 'upheld'},
};
