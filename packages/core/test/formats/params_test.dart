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

  test('a shaped match.sets config is answered not_enabled_in_v1, not a '
      'schema error', () {
    final b = bracket();
    (b['match'] as Map)['format'] = 'match.sets@1';
    (b['match'] as Map)['params'] = <String, Object?>{
      'sets_to_win': 3,
      'arrows_per_set': 3,
    };
    expect(codes(parseDisciplineParams(discipline(qual(), b))), [
      'not_enabled_in_v1@\$.stages[1].params.match.format',
    ]);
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

  test('team standing: qualification_total takes best_n and tiebreak, '
      'not points; medals takes no tiebreak', () {
    final ok = parseTeamStandingParams({
      'group_by': 'delegation',
      'mode': 'qualification_total',
      'best_n': 3,
      'tiebreak': 'best_member',
    });
    final value = (ok as ParamsOk<TeamStandingParams>).value;
    expect(
      [value.mode, value.bestN, value.tiebreak],
      ['qualification_total', 3, 'best_member'],
    );
    expect(
      parseTeamStandingParams({
        'group_by': 'country',
        'mode': 'points_by_place',
        'points': [3, 2, 1],
        'tiebreak': 'best_member',
      }),
      isA<ParamsOk<TeamStandingParams>>(),
    );
    expect(
      codes(
        parseTeamStandingParams({
          'group_by': 'country',
          'mode': 'qualification_total',
          'points': [3, 2, 1],
        }),
      ),
      [r'semantic@$.points'],
    );
    expect(
      codes(
        parseTeamStandingParams({
          'group_by': 'country',
          'mode': 'medals',
          'tiebreak': 'best_member',
        }),
      ),
      [r'semantic@$.tiebreak'],
    );
    expect(
      codes(
        parseTeamStandingParams({
          'group_by': 'country',
          'mode': 'qualification_total',
          'tiebreak': 'by_name',
        }),
      ),
      [r'schema@$.tiebreak'],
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

  group('tiebreak chain invariants (polish debt)', () {
    List<String> tb(List<Object?> chain) =>
        codes(parseDisciplineParams(discipline(qual(tiebreak: chain), null)));
    const path = r'semantic@$.stages[0].params.tiebreak';

    test('nothing after a marker is ever applied', () {
      expect(
        tb([
          {'kind': 'total'},
          {'kind': 'shootoff'},
          {'kind': 'count_arrow_value', 'value': 1},
        ]),
        ['$path[2]'],
      );
    });

    test('total only comes first', () {
      expect(
        tb([
          {'kind': 'total'},
          {'kind': 'count_arrow_value', 'value': 1},
          {'kind': 'total'},
        ]),
        ['$path[2]'],
      );
    });

    test('count_end_value cannot exceed the largest end total (9 × 1)', () {
      expect(
        tb([
          {'kind': 'total'},
          {'kind': 'count_end_value', 'value': 10},
        ]),
        ['$path[1]'],
      );
      expect(
        tb([
          {'kind': 'total'},
          {'kind': 'count_end_value', 'value': 9},
        ]),
        isEmpty,
      );
    });

    test('an element may not repeat', () {
      expect(
        tb([
          {'kind': 'total'},
          {'kind': 'count_arrow_value', 'value': 1},
          {'kind': 'count_arrow_value', 'value': 1},
        ]),
        ['$path[2]'],
      );
    });
  });

  test('bracket size rule thresholds must increase', () {
    Map<String, Object?> rule(List<Object?> rules) => {
      'kind': 'rule',
      'rule': rules,
    };
    expect(
      codes(
        parseDisciplineParams(
          discipline(
            qual(),
            bracket(
              size: rule([
                {'lte': 100, 'size': 16},
                {'lt': 50, 'size': 8},
                {'size': 32},
              ]),
            ),
          ),
        ),
      ),
      [r'semantic@$.stages[1].params.bracket_size.rule[1]'],
    );
    // lte 49 ≡ lt 50: the second rule's lt 50 is never reached.
    expect(
      codes(
        parseDisciplineParams(
          discipline(
            qual(),
            bracket(
              size: rule([
                {'lte': 49, 'size': 8},
                {'lt': 50, 'size': 16},
                {'size': 32},
              ]),
            ),
          ),
        ),
      ),
      [r'semantic@$.stages[1].params.bracket_size.rule[1]'],
    );
  });

  test('an unknown dsq_effect is a schema error', () {
    final b = bracket()..['dsq_effect'] = 'annul';
    expect(codes(parseDisciplineParams(discipline(qual(), b))), [
      r'schema@$.stages[1].params.dsq_effect',
    ]);
  });

  test('error branches not covered elsewhere (polish debt, Task 5)', () {
    Map<String, Object?> withMatch(String key, Object? value) {
      final b = bracket();
      ((b['match'] as Map)['params'] as Map)[key] = value;
      return discipline(qual(), b);
    }

    Map<String, Object?> withRule(List<Object?> rules) =>
        discipline(qual(), bracket(size: {'kind': 'rule', 'rule': rules}));

    final advanceWithoutBracket = discipline(qual(), null);
    ((advanceWithoutBracket['stages'] as List)[0] as Map)['advance'] = {
      'count_from': 'bracket_size',
      'boundary_tie': 'resolve',
    };

    final cases = <String, (Map<String, Object?>, List<String>)>{
      'team programs are after v1': (
        discipline(qual()..['arrows_per_member'] = 3, null),
        [r'not_enabled_in_v1@$.stages[0].params.arrows_per_member'],
      ),
      'double entry in a match is after v1': (
        withMatch('entry_mode', 'double'),
        [r'not_enabled_in_v1@$.stages[1].params.match.params.entry_mode'],
      ),
      'a rule size must be a power of two': (
        withRule([
          {'lt': 50, 'size': 6},
          {'size': 32},
        ]),
        [r'semantic@$.stages[1].params.bracket_size.rule[0].size'],
      ),
      'a rule has lt or lte, not both': (
        withRule([
          {'lt': 50, 'lte': 60, 'size': 8},
          {'size': 32},
        ]),
        [r'semantic@$.stages[1].params.bracket_size.rule[0]'],
      ),
      'a non-final rule needs lt or lte': (
        withRule([
          {'size': 8},
          {'size': 32},
        ]),
        [r'semantic@$.stages[1].params.bracket_size.rule[0]'],
      ),
      'advance needs a bracket stage': (
        advanceWithoutBracket,
        [r'semantic@$.stages[0].advance'],
      ),
      'protest window anchor is checked': (
        discipline(
          qual()..['protest_window'] = {'duration_s': 60, 'anchor': 'noon'},
          null,
        ),
        [r'schema@$.stages[0].params.protest_window.anchor'],
      ),
    };
    for (final MapEntry(key: name, value: (d, expected)) in cases.entries) {
      expect(codes(parseDisciplineParams(d)), expected, reason: name);
    }

    final swapped = discipline(qual(), bracket());
    ((swapped['stages'] as List)[0] as Map)['format'] =
        'bracket.single_elimination@1';
    expect(
      codes(parseDisciplineParams(swapped)),
      contains(r'schema@$.stages[0].params.ends'),
      reason: 'a bracket format in the qualification slot',
    );

    expect(
      codes(
        parseTeamStandingParams({
          'group_by': 'country',
          'mode': 'medals',
          'best_n': 2,
        }),
      ),
      [r'semantic@$.best_n'],
    );
  });

  test('protest window parses into the qualification params', () {
    final q =
        (parseDisciplineParams(
                  discipline(
                    qual()
                      ..['protest_window'] = {
                        'duration_s': 600,
                        'anchor': 'unit_submitted',
                      },
                    null,
                  ),
                )
                as ParamsOk<DisciplineParams>)
            .value;
    expect(q.qualification.protestWindow?.durationS, 600);
    expect(q.qualification.protestWindow?.anchor, 'unit_submitted');
  });

  test('qualification shootoff phases parse; absent means none', () {
    DisciplineParams ok(Map<String, Object?> q) =>
        (parseDisciplineParams(discipline(q, null))
                as ParamsOk<DisciplineParams>)
            .value;
    expect(ok(qual()).qualification.shootoff, isNull);
    final phases = ok(
      qual()
        ..['shootoff'] = [
          {
            'kind': 'arrows',
            'arrows': 9,
            'arrow_values': [0, 1],
          },
          {'kind': 'closest_to_center', 'measure': 'mm'},
        ],
    ).qualification.shootoff!;
    expect((phases[0] as ArrowsPhase).arrows, 9);
    expect((phases[1] as ClosestToCenterPhase).measure, 'mm');
    expect(
      codes(
        parseDisciplineParams(
          discipline(
            qual()
              ..['shootoff'] = [
                {'kind': 'closest_to_center', 'measure': 'mm'},
                {
                  'kind': 'arrows',
                  'arrows': 1,
                  'arrow_values': [0, 1],
                },
              ],
            null,
          ),
        ),
      ),
      [r'semantic@$.stages[0].params.shootoff[0]'],
    );
  });
}
