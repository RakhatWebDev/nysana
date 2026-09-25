import '../schema/field_spec.dart';

/// Разрешённые поля payload по типам событий (§3.9: только id, значения,
/// коды). Свободного текста нет — он живёт в event_note.

const _side = IntSpec(min: 1, max: 2);

const UnionSpec subjectSpec = UnionSpec('subject', {
  'end': ObjectSpec(
    required: {'entry_id': uuidSpec, 'end': IntSpec(min: 1, max: 50)},
  ),
  'round': ObjectSpec(
    required: {
      'match_id': uuidSpec,
      'round': IntSpec(min: 1, max: 20),
      'side': _side,
      'entry_id': uuidSpec,
    },
  ),
  'shootoff': ObjectSpec(
    required: {
      'match_id': uuidSpec,
      'side': _side,
      'entry_id': uuidSpec,
      'phase': IntSpec(min: 1, max: 10),
    },
  ),
});

const UnionSpec valueSpec = UnionSpec('kind', {
  'arrows': ObjectSpec(
    required: {
      'arrows': ListSpec(
        NullableSpec(IntSpec(min: 0, max: 10)),
        minItems: 1,
        maxItems: 20,
      ),
    },
  ),
  'total': ObjectSpec(required: {'total': IntSpec(min: 0, max: 1000)}),
});

const _outcome = EnumSpec(['upheld', 'rejected']);

const Map<String, ObjectSpec> payloadSpecs = {
  'score.entered': ObjectSpec(
    required: {'subject': subjectSpec, 'value': valueSpec},
    optional: {'reason_code': reasonCodeSpec},
  ),
  'score.submitted': ObjectSpec(
    required: {'subject': subjectSpec},
    optional: {'reason_code': reasonCodeSpec},
  ),
  'score.corrected': ObjectSpec(
    required: {'value': valueSpec, 'reason_code': reasonCodeSpec},
  ),
  'score.voided': ObjectSpec(required: {'reason_code': reasonCodeSpec}),
  'match.completed': ObjectSpec(required: {'match_id': uuidSpec}),
  'shootoff.measured': ObjectSpec(
    required: {
      'match_id': uuidSpec,
      'side': _side,
      'entry_id': uuidSpec,
      'distance_mm': IntSpec(min: 0, max: 100000),
    },
  ),
  'shootoff.judged': ObjectSpec(
    required: {
      'match_id': uuidSpec,
      'winner_side': _side,
      'reason_code': reasonCodeSpec,
    },
  ),
  'confirmation.recorded': ObjectSpec(
    required: {
      'subject': subjectSpec,
      'outcome': EnumSpec(['accepted', 'disputed']),
    },
  ),
  'protest.filed': ObjectSpec(
    required: {'protest_id': uuidSpec, 'subject': subjectSpec},
  ),
  'protest.decision_signed': ObjectSpec(
    required: {'protest_id': uuidSpec, 'outcome': _outcome},
  ),
  'appeal.filed': ObjectSpec(
    required: {'appeal_id': uuidSpec, 'protest_id': uuidSpec},
  ),
  'appeal.decided': ObjectSpec(
    required: {'appeal_id': uuidSpec, 'outcome': _outcome},
  ),
  'tie.resolved': ObjectSpec(
    required: {
      'groups': ListSpec(
        ObjectSpec(
          required: {
            'group_key': StringSpec(maxLength: 200, pattern: r'^tb:[0-9,]*$'),
            'members': ListSpec(uuidSpec, minItems: 2, maxItems: 500),
            'order': ListSpec(uuidSpec, minItems: 2, maxItems: 500),
            'method': EnumSpec(['shootoff', 'draw', 'protocol', 'other']),
            'reason_code': reasonCodeSpec,
          },
          optional: {
            'draw_entropy': StringSpec(
              maxLength: 512,
              pattern: r'^[0-9a-f]{2,512}$',
            ),
            // Счёт перестрелки для протокола (колонка Repeated Shooting).
            // Только при method: shootoff; ядро его не пересчитывает, но
            // проверяет, что порядок ему не противоречит (Task 8).
            'shootoff_scores': ListSpec(
              ObjectSpec(
                required: {
                  'entry_id': uuidSpec,
                  'total': IntSpec(min: 0, max: 1000),
                },
                optional: {
                  'arrows': ListSpec(IntSpec(min: 0, max: 10), maxItems: 20),
                },
              ),
              minItems: 2,
              maxItems: 500,
            ),
          },
        ),
        minItems: 1,
        maxItems: 100,
      ),
    },
  ),
  'entry.status_changed': ObjectSpec(
    required: {
      'entry_id': uuidSpec,
      'status': EnumSpec(['active', 'dns', 'withdrawn', 'dsq']),
      'reason_code': reasonCodeSpec,
    },
  ),
  'target.reassigned': ObjectSpec(
    required: {
      'entry_id': uuidSpec,
      'target_no': IntSpec(min: 1, max: 500),
      'position': StringSpec(maxLength: 1, pattern: r'^[A-H]$'),
    },
  ),
  'seed.swapped': ObjectSpec(
    required: {
      'seed_a': IntSpec(min: 1, max: 1024),
      'seed_b': IntSpec(min: 1, max: 1024),
      'reason_code': reasonCodeSpec,
    },
  ),
  'bracket.override': ObjectSpec(
    required: {
      'match_id': uuidSpec,
      'side': _side,
      'entry_id': NullableSpec(uuidSpec),
      'reason_code': reasonCodeSpec,
    },
  ),
  'stage.started': ObjectSpec(
    required: {
      'entries': ListSpec(
        ObjectSpec(
          required: {'entry_id': uuidSpec},
          optional: {
            'target_no': IntSpec(min: 1, max: 500),
            'position': StringSpec(maxLength: 1, pattern: r'^[A-H]$'),
          },
        ),
        maxItems: 2000,
      ),
    },
    optional: {
      'seeds': ListSpec(NullableSpec(uuidSpec), maxItems: 1024),
      'matches': ListSpec(
        ObjectSpec(
          required: {
            'match_id': uuidSpec,
            'kind': EnumSpec(['main', 'third']),
            'round': IntSpec(min: 1, max: 20),
            'position': IntSpec(min: 1, max: 512),
          },
        ),
        maxItems: 1024,
      ),
    },
  ),
  'stage.scoring_closed': ObjectSpec(),
  'stage.validated': ObjectSpec(),
  'stage.certified': ObjectSpec(),
  'stage.published': ObjectSpec(),
  'certification.revoked': ObjectSpec(
    required: {'reason_code': reasonCodeSpec},
  ),
  'stage.protest_window_changed': ObjectSpec(
    required: {
      'duration_s': IntSpec(min: 0, max: 86400),
      'anchor': EnumSpec([
        'unit_submitted',
        'match_completed',
        'stage_completed',
      ]),
    },
  ),
  'rules.approve': ObjectSpec(
    required: {
      'tournament_discipline_id': uuidSpec,
      'rules_hash': StringSpec(
        minLength: 64,
        maxLength: 64,
        pattern: r'^[0-9a-f]{64}$',
      ),
    },
  ),
  'rules.reapproval_signed': ObjectSpec(
    required: {
      'tournament_discipline_id': uuidSpec,
      'from_version': IntSpec(min: 1, max: 1000),
      'to_version': IntSpec(min: 1, max: 1000),
      'reason_code': reasonCodeSpec,
    },
  ),
  'quarantine.resolved': ObjectSpec(
    required: {
      'outcome': EnumSpec(['accept', 'reject']),
    },
    optional: {
      'event_ids': ListSpec(uuidSpec, minItems: 1, maxItems: 10000),
      'filter': ObjectSpec(
        optional: {
          'device_id': uuidSpec,
          'lease_id': uuidSpec,
          'client_seq_from': IntSpec(min: 0, max: 9007199254740991),
          'client_seq_to': IntSpec(min: 0, max: 9007199254740991),
          'reason_code': reasonCodeSpec,
        },
      ),
    },
  ),
  'timer.started': ObjectSpec(
    required: {
      'phase': StringSpec(maxLength: 32, pattern: r'^[a-z0-9_]{1,32}$'),
      'duration_s': IntSpec(min: 1, max: 3600),
    },
  ),
  'timer.paused': ObjectSpec(
    required: {'remaining_ms': IntSpec(min: 0, max: 3600000)},
  ),
  'timer.stopped': ObjectSpec(),
  'stage.legacy_certified': ObjectSpec(),
  'match.legacy_result': ObjectSpec(
    required: {'match_id': uuidSpec, 'winner_entry_id': uuidSpec},
  ),
  'protest.legacy_decided': ObjectSpec(
    required: {'protest_id': uuidSpec, 'outcome': _outcome},
  ),
};
