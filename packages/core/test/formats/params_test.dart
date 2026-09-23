import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

Map<String, Object?> qual({
  String entryMode = 'single',
  List<Object?>? tiebreak,
  List<Object?>? endSchedule,
}) => {
  'ends': 7,
  'arrows_per_end': 9,
  'arrow_values': [0, 1],
  'input': 'per_arrow',
  'entry_mode': entryMode,
  'tiebreak':
      tiebreak ??
      [
        {'kind': 'total'},
        {'kind': 'shootoff'},
      ],
  'end_time_s': 180,
  if (endSchedule != null) 'end_schedule': endSchedule,
};

Map<String, Object?> bracket({
  Map<String, Object?>? size,
  List<Object?>? shootoff,
}) => {
  'bracket_size': size ?? {'kind': 'fixed', 'size': 32},
  'third_place': true,
  'byes': 'top_seeds',
  'dsq_effect': 'annul_all',
  'protest_window': {'duration_s': 1800, 'anchor': 'match_completed'},
  'match': {
    'format': 'match.cumulative@1',
    'params': {
      'rounds': 3,
      'arrows_per_round': 9,
      'arrow_values': [0, 1],
      'input': 'per_arrow',
      'entry_mode': 'single',
      'shootoff':
          shootoff ??
          [
            {
              'kind': 'arrows',
              'arrows': 9,
              'arrow_values': [0, 1],
            },
            {
              'kind': 'arrows',
              'arrows': 1,
              'arrow_values': [0, 1],
            },
            {'kind': 'closest_to_center', 'measure': 'mm'},
          ],
    },
  },
};

Map<String, Object?> discipline(
  Map<String, Object?> q,
  Map<String, Object?>? b,
) => {
  'stages': [
    {
      'format': 'qualification.ends@1',
      'params': q,
      if (b != null)
        'advance': {'count_from': 'bracket_size', 'boundary_tie': 'resolve'},
    },
    if (b != null) {'format': 'bracket.single_elimination@1', 'params': b},
  ],
};

List<String> codes(ParamsResult<Object?> r) => switch (r) {
  ParamsOk() => const [],
  ParamsInvalid(:final errors) => [
    for (final e in errors) '${e.code}@${e.path}',
  ],
};

void main() {
  test('valid qualification + bracket pipeline parses', () {
    final r = parseDisciplineParams(discipline(qual(), bracket()));
    expect(r, isA<ParamsOk<DisciplineParams>>());
    final p = (r as ParamsOk<DisciplineParams>).value;
    expect(p.qualification.maxEndTotal, 9);
    expect(p.bracket!.match.maxRoundTotal, 9);
    expect(p.bracket!.size.resolve(128), 32);
    expect(p.bracket!.match.shootoff.last, isA<ClosestToCenterPhase>());
  });

  test('schema errors are reported with path', () {
    final bad = discipline(qual(), bracket())..['extra'] = 1;
    expect(codes(parseDisciplineParams(bad)), ['schema@\$.extra']);
  });

  test('double entry is not enabled in v1', () {
    expect(
      codes(parseDisciplineParams(discipline(qual(entryMode: 'double'), null))),
      ['not_enabled_in_v1@\$.stages[0].params.entry_mode'],
    );
  });

  test(
    'tiebreak must start with total; count_arrow_value must be an allowed value',
    () {
      expect(
        codes(
          parseDisciplineParams(
            discipline(
              qual(
                tiebreak: [
                  {'kind': 'tie'},
                ],
              ),
              null,
            ),
          ),
        ),
        ['semantic@\$.stages[0].params.tiebreak[0]'],
      );
      expect(
        codes(
          parseDisciplineParams(
            discipline(
              qual(
                tiebreak: [
                  {'kind': 'total'},
                  {'kind': 'count_arrow_value', 'value': 5},
                ],
              ),
              null,
            ),
          ),
        ),
        ['semantic@\$.stages[0].params.tiebreak[1]'],
      );
    },
  );

  test('end_schedule length must equal ends', () {
    expect(
      codes(
        parseDisciplineParams(discipline(qual(endSchedule: ['classic']), null)),
      ),
      ['semantic@\$.stages[0].params.end_schedule'],
    );
  });

  test('bracket size must be a power of two', () {
    expect(
      codes(
        parseDisciplineParams(
          discipline(qual(), bracket(size: {'kind': 'fixed', 'size': 24})),
        ),
      ),
      ['semantic@\$.stages[1].params.bracket_size.size'],
    );
  });

  test('size rule resolves by participants and needs a catch-all', () {
    final rule = {
      'kind': 'rule',
      'rule': [
        {'lt': 50, 'size': 8},
        {'lte': 100, 'size': 16},
        {'size': 32},
      ],
    };
    final p =
        (parseDisciplineParams(discipline(qual(), bracket(size: rule)))
                as ParamsOk<DisciplineParams>)
            .value;
    expect([49, 50, 100, 101].map(p.bracket!.size.resolve), [8, 16, 16, 32]);
    final noCatchAll = {
      'kind': 'rule',
      'rule': [
        {'lt': 50, 'size': 8},
      ],
    };
    expect(
      codes(
        parseDisciplineParams(discipline(qual(), bracket(size: noCatchAll))),
      ),
      ['semantic@\$.stages[1].params.bracket_size.rule'],
    );
  });

  test(
    'closest_to_center must be the last shootoff phase; values strictly increasing',
    () {
      expect(
        codes(
          parseDisciplineParams(
            discipline(
              qual(),
              bracket(
                shootoff: [
                  {'kind': 'closest_to_center', 'measure': 'mm'},
                  {
                    'kind': 'arrows',
                    'arrows': 1,
                    'arrow_values': [1, 0],
                  },
                ],
              ),
            ),
          ),
        ),
        [
          'semantic@\$.stages[1].params.match.params.shootoff[0]',
          'semantic@\$.stages[1].params.match.params.shootoff[1].arrow_values',
        ],
      );
    },
  );

  test('bracket stage requires advance on qualification', () {
    final d = discipline(qual(), bracket());
    ((d['stages'] as List)[0] as Map).remove('advance');
    expect(codes(parseDisciplineParams(d)), ['semantic@\$.stages[0].advance']);
  });

  test('match.sets is not enabled in v1', () {
    final b = bracket();
    (b['match'] as Map)['format'] = 'match.sets@1';
    (b['match'] as Map)['params'] = <String, Object?>{};
    expect(codes(parseDisciplineParams(discipline(qual(), b))), [
      'not_enabled_in_v1@\$.stages[1].params.match.format',
    ]);
  });

  test('team standing: points mode needs points; medals mode forbids them', () {
    expect(
      parseTeamStandingParams({'group_by': 'country', 'mode': 'medals'}),
      isA<ParamsOk<TeamStandingParams>>(),
    );
    expect(
      codes(
        parseTeamStandingParams({
          'group_by': 'country',
          'mode': 'points_by_place',
        }),
      ),
      ['semantic@\$.points'],
    );
    expect(
      codes(
        parseTeamStandingParams({
          'group_by': 'country',
          'mode': 'medals',
          'points': [3, 2, 1],
        }),
      ),
      ['semantic@\$.points'],
    );
  });

  test('paramsHash is stable under key order', () {
    expect(
      paramsHash({
        'a': 1,
        'b': [2],
      }),
      paramsHash({
        'b': [2],
        'a': 1,
      }),
    );
  });
}
