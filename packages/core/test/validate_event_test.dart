import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

const entry = '00000000-0000-7000-8000-000000000001';
const match = '00000000-0000-7000-8000-000000000002';

Event ev(
  String type,
  Map<String, Object?> payload, {
  String source = 'device',
  String? onBehalfOf,
  String? supersedes,
}) => Event(
  eventId: 'e1',
  type: type,
  stageId: 's',
  authorPersonId: 'p',
  onBehalfOfPersonId: onBehalfOf,
  source: source,
  supersedesEventId: supersedes,
  effectiveAtMs: 0,
  payload: payload,
);

Map<String, Object?> entered(List<int?> a, {String? reasonCode}) => {
  'subject': {'subject': 'end', 'entry_id': entry, 'end': 1},
  'value': {'kind': 'arrows', 'arrows': a},
  if (reasonCode != null) 'reason_code': reasonCode,
};

List<String> reasons(EventCheck c) => switch (c) {
  EventOk() => const [],
  EventInvalid(:final reasons) => reasons,
};

void main() {
  const p = QualificationParams(
    ends: 7,
    arrowsPerEnd: 9,
    arrowValues: [0, 1],
    input: 'per_arrow',
    entryMode: 'single',
    tiebreak: [TotalTb()],
  );
  final values = qualificationValueValidator(p, {entry});

  test('valid entry passes', () {
    expect(
      validateEvent(ev('score.entered', entered([1, 0, 1])), values: values),
      isA<EventOk>(),
    );
  });

  test('schema, v1 and legacy rules', () {
    expect(reasons(validateEvent(ev('score.voided', {}, supersedes: 'e0'))), [
      '\$.reason_code: required',
    ]);
    expect(
      reasons(
        validateEvent(
          ev('appeal.filed', {'appeal_id': entry, 'protest_id': match}),
        ),
      ),
      ['not_enabled_in_v1'],
    );
    expect(
      reasons(
        validateEvent(
          ev('match.legacy_result', {
            'match_id': match,
            'winner_entry_id': entry,
          }),
        ),
      ),
      ['legacy_only'],
    );
    expect(
      reasons(
        validateEvent(
          ev(
            'score.voided',
            {'reason_code': 'x'},
            source: 'legacy_import',
            supersedes: 'e0',
          ),
        ),
      ),
      ['not_allowed_for_legacy_import'],
    );
    expect(
      reasons(
        validateEvent(
          ev('tie.resolved', {
            'groups': [
              {
                'group_key': 'tb:1',
                'members': [entry, match],
                'order': [match, entry],
                'method': 'draw',
                'reason_code': 'x',
              },
            ],
          }, source: 'legacy_import'),
        ),
      ),
      ['draw_not_allowed_for_legacy_import'],
    );
    // Подпроект 5 (§7.5): перенесённый матч завершается тем же событием.
    expect(
      validateEvent(
        ev('match.completed', {'match_id': match}, source: 'legacy_import'),
      ),
      isA<EventOk>(),
    );
    // Подпроект 5 (5c): несостоявшийся финал — dns обоих финалистов.
    expect(
      validateEvent(
        ev('entry.status_changed', {
          'entry_id': match,
          'status': 'dns',
          'reason_code': 'legacy_final_not_played',
        }, source: 'legacy_import'),
      ),
      isA<EventOk>(),
    );
  });

  test('corrections and voids must supersede; nothing else may', () {
    expect(reasons(validateEvent(ev('score.voided', {'reason_code': 'x'}))), [
      'supersedes_required',
    ]);
    expect(
      reasons(
        validateEvent(
          ev('score.corrected', {
            'value': {
              'kind': 'arrows',
              'arrows': [1],
            },
            'reason_code': 'x',
          }),
        ),
      ),
      ['supersedes_required'],
    );
    expect(
      validateEvent(ev('score.voided', {'reason_code': 'x'}, supersedes: 'e0')),
      isA<EventOk>(),
    );
    expect(
      reasons(
        validateEvent(ev('score.entered', entered([1]), supersedes: 'e0')),
      ),
      ['supersedes_not_allowed'],
    );
    expect(
      reasons(
        validateEvent(
          ev('match.completed', {'match_id': match}, supersedes: 'e0'),
        ),
      ),
      ['supersedes_not_allowed'],
    );
  });

  test('paper entry must name the judge and give a reason', () {
    expect(
      reasons(
        validateEvent(
          ev(
            'score.entered',
            entered([1], reasonCode: 'paper_card'),
            source: 'paper',
          ),
        ),
      ),
      ['paper_requires_on_behalf_of'],
    );
    expect(
      reasons(
        validateEvent(
          ev('score.entered', entered([1]), source: 'paper', onBehalfOf: 'j'),
        ),
      ),
      ['paper_requires_reason'],
    );
    expect(
      validateEvent(
        ev(
          'score.entered',
          entered([1], reasonCode: 'paper_card'),
          source: 'paper',
          onBehalfOf: 'j',
        ),
      ),
      isA<EventOk>(),
    );
    expect(
      reasons(
        validateEvent(ev('score.entered', entered([1]), onBehalfOf: 'j')),
      ),
      ['on_behalf_requires_paper'],
    );
  });

  test('value validator catches arrows the schema allows', () {
    expect(
      reasons(validateEvent(ev('score.entered', entered([2])), values: values)),
      ['arrow_value_not_allowed'],
    );
    expect(
      reasons(
        validateEvent(
          ev('score.entered', entered(List.filled(10, 1))),
          values: values,
        ),
      ),
      ['too_many_arrows'],
    );
  });
}
