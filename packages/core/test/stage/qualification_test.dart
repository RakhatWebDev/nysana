import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

const params = QualificationParams(
  ends: 2,
  arrowsPerEnd: 3,
  arrowValues: [0, 1],
  input: 'per_arrow',
  entryMode: 'single',
  tiebreak: [TotalTb(), MarkerTb('shootoff')],
);

QualificationState fold(
  List<String> entries,
  List<Event> events, {
  int? advance = 2,
  DsqEffect dsqEffect = DsqEffect.annulAll,
  QualificationParams p = params,
}) => foldQualification(
  QualificationSnapshot(
    stageId: 'stage-1',
    params: p,
    entryIds: entries,
    advanceCount: advance,
    dsqEffect: dsqEffect,
  ),
  events,
);

/// Каждой заявке — два подхода с заданными стрелами.
List<Event> scores(EventBuilder b, Map<String, List<List<int?>>> byEntry) => [
  for (final e in byEntry.entries)
    for (var i = 0; i < e.value.length; i++) ...b.end(e.key, i + 1, e.value[i]),
];

List<String> codes(QualificationState s) => [
  for (final f in s.flags) '${f.code}:${f.ref}',
];

void main() {
  test('ranks by total; seeds when nothing blocks', () {
    final b = EventBuilder();
    final s = fold(
      ['a', 'b', 'c'],
      scores(b, {
        'a': [
          [1, 0, 0],
          [0, 0, 0],
        ], // 1
        'b': [
          [1, 1, 1],
          [1, 1, 0],
        ], // 5
        'c': [
          [1, 1, 0],
          [0, 0, 1],
        ], // 3
      }),
    );
    expect(
      s.standings.map((r) => [r.entryId, r.position, r.total, r.qualified]),
      [
        ['b', 1, 5, true],
        ['c', 2, 3, true],
        ['a', 3, 1, false],
      ],
    );
    expect(s.standings.first.ends, [3, 2]);
    expect(s.flags, isEmpty);
    expect(s.seeds, ['b', 'c']);
  });

  test('tie across the cut is unresolved until tie.resolved', () {
    final b = EventBuilder();
    final base = scores(b, {
      'a': [
        [1, 1, 1],
        [1, 1, 1],
      ], // 6
      'b': [
        [1, 1, 0],
        [0, 0, 0],
      ], // 2
      'c': [
        [1, 0, 1],
        [0, 0, 0],
      ], // 2
    });
    final open = fold(['a', 'b', 'c'], base);
    expect(codes(open), ['tie_unresolved:tb:2']);
    expect(open.standings.map((r) => [r.entryId, r.position, r.qualified]), [
      ['a', 1, true],
      ['b', 2, false],
      ['c', 2, false],
    ]);
    expect(open.seeds, isNull);
    expect(open.tieGroups.single.state, 'unresolved');

    final closed = fold(
      ['a', 'b', 'c'],
      [
        ...base,
        b.tieResolved([
          tieGroup('tb:2', ['b', 'c'], ['c', 'b']),
        ]),
      ],
    );
    expect(closed.flags, isEmpty);
    expect(closed.standings.map((r) => [r.entryId, r.position, r.qualified]), [
      ['a', 1, true],
      ['c', 2, true],
      ['b', 3, false],
    ]);
    expect(closed.seeds, ['a', 'c']);
  });

  test('tie inside top-N qualifies but blocks seeding', () {
    final b = EventBuilder();
    final s = fold(
      ['a', 'b', 'c'],
      scores(b, {
        'a': [
          [1, 1, 1],
          [0, 0, 0],
        ], // 3
        'b': [
          [1, 1, 1],
          [0, 0, 0],
        ], // 3
        'c': [
          [0, 0, 0],
          [0, 0, 0],
        ], // 0
      }),
    );
    expect(codes(s), ['tie_unresolved:tb:3']);
    expect(s.standings.where((r) => r.qualified).map((r) => r.entryId), [
      'a',
      'b',
    ]);
    expect(s.seeds, isNull);
  });

  test('tie below the cut shares a position and does not block', () {
    final b = EventBuilder();
    final s = fold(
      ['a', 'b', 'c'],
      scores(b, {
        'a': [
          [1, 1, 1],
          [0, 0, 0],
        ],
        'b': [
          [0, 0, 0],
          [0, 0, 0],
        ],
        'c': [
          [0, 0, 0],
          [0, 0, 0],
        ],
      }),
      advance: 1,
    );
    expect(s.flags, isEmpty);
    expect(s.standings.map((r) => r.position), [1, 2, 2]);
    expect(s.tieGroups.single.state, 'not_needed');
    expect(s.seeds, ['a']);
  });

  test('resolution goes stale when the group composition changes', () {
    final b = EventBuilder();
    final cEnd = b.endArrows('c', 2, [1, 0, 0]);
    final events = [
      ...scores(b, {
        'a': [
          [1, 1, 0],
          [0, 0, 0],
        ], // 2
        'b': [
          [1, 0, 0],
          [1, 0, 0],
        ], // 2
      }),
      ...b.end('c', 1, [1, 0, 0]),
      cEnd, // c = 2
      b.tieResolved([
        tieGroup('tb:2', ['a', 'b', 'c'], ['c', 'b', 'a']),
      ]),
      b.correct(cEnd, arrows([0, 0, 0])), // c = 1 → группа tb:2 = {a, b}
    ];
    final s = fold(['a', 'b', 'c'], events);
    expect(codes(s), ['tie_resolution_stale:tb:2']);
    expect(s.seeds, isNull);
  });

  test('countback in the chain separates equal totals', () {
    const withCountback = QualificationParams(
      ends: 2,
      arrowsPerEnd: 3,
      arrowValues: [0, 1],
      input: 'per_arrow',
      entryMode: 'single',
      tiebreak: [TotalTb(), CountEndValueTb(3)],
    );
    final b = EventBuilder();
    final s = foldQualification(
      const QualificationSnapshot(
        stageId: 'stage-1',
        params: withCountback,
        entryIds: ['a', 'b'],
        advanceCount: 1,
      ),
      scores(b, {
        'a': [
          [1, 1, 0],
          [1, 0, 0],
        ], // 3, ни одного подхода на 3
        'b': [
          [1, 1, 1],
          [0, 0, 0],
        ], // 3, один подход на 3
      }),
    );
    expect(s.standings.map((r) => r.entryId), ['b', 'a']);
    expect(s.flags, isEmpty);
  });

  test(
    'dns and dsq under annul_all are listed after ranked entries without a position',
    () {
      final b = EventBuilder();
      final s = fold(
        ['a', 'b', 'c'],
        [
          ...scores(b, {
            'a': [
              [1, 1, 1],
              [1, 1, 1],
            ],
            'b': [
              [1, 0, 0],
              [0, 0, 0],
            ],
          }),
          b.statusChanged('c', 'dns'),
          b.statusChanged('a', 'dsq'),
        ],
      );
      expect(s.standings.map((r) => [r.entryId, r.position, r.status.name]), [
        ['b', 1, 'active'],
        ['a', null, 'dsq'],
        ['c', null, 'dns'],
      ]);
      expect(s.seeds, ['b']);
    },
  );

  /// a=6, b=4, c=2, d=1; в сетку 2.
  List<Event> fourEntries(EventBuilder b) => scores(b, {
    'a': [
      [1, 1, 1],
      [1, 1, 1],
    ],
    'b': [
      [1, 1, 1],
      [1, 0, 0],
    ],
    'c': [
      [1, 1, 0],
      [0, 0, 0],
    ],
    'd': [
      [1, 0, 0],
      [0, 0, 0],
    ],
  });

  test(
    'withdrawn keeps its place in the table but the next entry advances',
    () {
      final b = EventBuilder();
      final s = fold(
        ['a', 'b', 'c', 'd'],
        [...fourEntries(b), b.statusChanged('b', 'withdrawn')],
      );
      expect(
        s.standings.map((r) => [r.entryId, r.position, r.total, r.qualified]),
        [
          ['a', 1, 6, true],
          ['b', 2, 4, false],
          ['c', 3, 2, true],
          ['d', 4, 1, false],
        ],
      );
      expect(s.seeds, ['a', 'c']);
    },
  );

  test('dsq under forfeit_remaining keeps its total but does not advance', () {
    final b = EventBuilder();
    final s = fold(
      ['a', 'b', 'c', 'd'],
      [...fourEntries(b), b.statusChanged('b', 'dsq')],
      dsqEffect: DsqEffect.forfeitRemaining,
    );
    expect(s.standings.map((r) => [r.entryId, r.position, r.qualified]), [
      ['a', 1, true],
      ['b', 2, false],
      ['c', 3, true],
      ['d', 4, false],
    ]);
    expect(s.seeds, ['a', 'c']);
  });

  test('a tie with only one eligible member needs no resolution', () {
    final b = EventBuilder();
    final s = fold(
      ['a', 'b', 'c'],
      [
        ...scores(b, {
          'a': [
            [1, 1, 1],
            [1, 1, 1],
          ], // 6
          'b': [
            [1, 1, 1],
            [0, 0, 0],
          ], // 3
          'c': [
            [1, 1, 1],
            [0, 0, 0],
          ], // 3
        }),
        b.statusChanged('b', 'withdrawn'),
      ],
    );
    expect(s.flags, isEmpty);
    expect(s.tieGroups.single.needsResolution, isFalse);
    expect(s.seeds, ['a', 'c']);
  });

  group('shootoff scores in tie.resolved', () {
    /// a=6, b=2, c=2, в сетку 2 → группа tb:2 на границе.
    List<Event> boundary(EventBuilder b) => scores(b, {
      'a': [
        [1, 1, 1],
        [1, 1, 1],
      ],
      'b': [
        [1, 1, 0],
        [0, 0, 0],
      ],
      'c': [
        [1, 0, 1],
        [0, 0, 0],
      ],
    });

    Map<String, Object?> resolvedGroup(
      List<String> order,
      Map<String, int> totals, {
      String method = 'shootoff',
    }) => {
      ...tieGroup('tb:2', ['b', 'c'], order, method: method),
      'shootoff_scores': [
        for (final t in totals.entries) {'entry_id': t.key, 'total': t.value},
      ],
    };

    test('order consistent with the score is applied', () {
      final b = EventBuilder();
      final s = fold(
        ['a', 'b', 'c'],
        [
          ...boundary(b),
          b.tieResolved([
            resolvedGroup(['c', 'b'], {'b': 5, 'c': 7}),
          ]),
        ],
      );
      expect(s.flags, isEmpty);
      expect(s.seeds, ['a', 'c']);
    });

    test('equal score allows either order (decided by a later phase)', () {
      final b = EventBuilder();
      final s = fold(
        ['a', 'b', 'c'],
        [
          ...boundary(b),
          b.tieResolved([
            resolvedGroup(['b', 'c'], {'b': 5, 'c': 5}),
          ]),
        ],
      );
      expect(s.flags, isEmpty);
      expect(s.seeds, ['a', 'b']);
    });

    test('order contradicting the score is flagged and not applied', () {
      final b = EventBuilder();
      final s = fold(
        ['a', 'b', 'c'],
        [
          ...boundary(b),
          b.tieResolved([
            resolvedGroup(['b', 'c'], {'b': 5, 'c': 7}),
          ]),
        ],
      );
      expect(codes(s), ['tie_order_contradicts_score:tb:2']);
      expect(s.seeds, isNull);
      expect(s.tieGroups.single.state, 'contradicted');
    });

    // Фазы перестрелки на границе (ответ владельца 1): 3 стрелы, 1 стрела,
    // решение судьи — наибольший счёт 3 + 1 = 4, стрел не больше 4.
    const phased = QualificationParams(
      ends: 2,
      arrowsPerEnd: 3,
      arrowValues: [0, 1],
      input: 'per_arrow',
      entryMode: 'single',
      tiebreak: [TotalTb(), MarkerTb('shootoff')],
      shootoff: [
        ArrowsPhase(arrows: 3, arrowValues: [0, 1]),
        ArrowsPhase(arrows: 1, arrowValues: [0, 1]),
        ClosestToCenterPhase(measure: 'judged'),
      ],
    );

    test('with phases: a score within the phases is applied', () {
      final b = EventBuilder();
      final s = fold(
        ['a', 'b', 'c'],
        p: phased,
        [
          ...boundary(b),
          b.tieResolved([
            {
              ...tieGroup('tb:2', ['b', 'c'], ['c', 'b']),
              'shootoff_scores': [
                {
                  'entry_id': 'b',
                  'total': 2,
                  'arrows': [1, 0, 1],
                },
                {
                  'entry_id': 'c',
                  'total': 4,
                  'arrows': [1, 1, 1, 1],
                },
              ],
            },
          ]),
        ],
      );
      expect(s.flags, isEmpty);
      expect(s.seeds, ['a', 'c']);
    });

    test('with phases exhausted and still equal, the judge\'s order '
        'decides', () {
      final b = EventBuilder();
      final s = fold(
        ['a', 'b', 'c'],
        p: phased,
        [
          ...boundary(b),
          b.tieResolved([
            resolvedGroup(['b', 'c'], {'b': 4, 'c': 4}),
          ]),
        ],
      );
      expect(s.flags, isEmpty);
      expect(s.seeds, ['a', 'b']);
    });

    test('with phases: a score beyond the phases is rejected', () {
      final b = EventBuilder();
      final tooMuch = b.tieResolved([
        resolvedGroup(['c', 'b'], {'b': 5, 'c': 7}),
      ]);
      final s = fold(['a', 'b', 'c'], p: phased, [...boundary(b), tooMuch]);
      expect(codes(s), [
        'invalid_value:${tooMuch.eventId}',
        'tie_unresolved:tb:2',
      ]);
      expect(s.seeds, isNull);

      // Без параметра shootoff тот же счёт принимается, как раньше.
      final unchanged = fold(['a', 'b', 'c'], [...boundary(b), tooMuch]);
      expect(unchanged.flags, isEmpty);
      expect(unchanged.seeds, ['a', 'c']);
    });

    test('boundary shootoff score reasons follow the phases', () {
      final phases = phased.shootoff!;
      String? check(int total, [List<int>? arrows]) =>
          boundaryShootoffScoreError(phases, total: total, arrows: arrows);
      expect(check(4, [1, 1, 1, 1]), isNull);
      expect(check(0), isNull);
      expect(check(5), 'shootoff_total_exceeds_phases');
      // Пятая стрела пришлась бы на решение судьи — там счёта нет.
      expect(check(4, [1, 1, 1, 1, 0]), 'shootoff_arrows_exceed_phases');
      expect(check(2, [2, 0, 0]), 'shootoff_arrow_value_not_allowed');
      // Решающая фаза — последняя: после неё никто не стреляет, итог не
      // больше суммы стрелковых фаз.
      expect(check(1, [0, 0, 0, 1]), isNull, reason: 'phase 1 then 2');
      expect(check(1, [1]), isNull, reason: 'phase 2 only');
      // total обязан совпадать с суммой стрел.
      expect(check(3, [1, 1]), 'shootoff_total_mismatch');
      expect(check(4, [1, 1, 1, 1]), isNull);

      // Цепочка кончается стрелковой фазой (Жамбы, ответ 2): после неё —
      // ещё окна той же фазы, итог и число стрел не ограничены, значения —
      // по фазе.
      final jamby = [
        const ArrowsPhase(arrows: 2, arrowValues: [0, 1]),
        const ArrowsPhase(arrows: 1, arrowValues: [0, 1, 2, 3, 4, 5]),
      ];
      String? j(int total, [List<int>? arrows]) =>
          boundaryShootoffScoreError(jamby, total: total, arrows: arrows);
      expect(j(6, [1, 0, 5]), isNull);
      expect(j(15, [1, 1, 5, 4, 4]), isNull, reason: 'two extra windows');
      expect(j(40), isNull, reason: 'no cap after an arrow phase');
      // Записано только с фазы 2 (и её повторов).
      expect(j(4, [4]), isNull);
      expect(j(9, [5, 0, 4]), isNull);
      // 6 не допускается ни одной фазой ни при одном прочтении.
      expect(j(6, [6]), 'shootoff_arrow_value_not_allowed');
      expect(j(8, [1, 1, 6]), 'shootoff_arrow_value_not_allowed');
      expect(j(5, [1, 4]), isNull, reason: 'phase 2 and one repeat');

      expect(
        boundaryShootoffScoreError(const [], total: 1),
        'shootoff_total_exceeds_phases',
      );
    });

    test('ALTYN ORDA boundary chains: Jamby repeats its last phase; Puta and '
        'Qalqan end with the judge and keep the cap', () {
      List<ShootoffPhase> chain(String key) =>
          (parseDisciplineParams(
                    altynOrdaPresetDrafts
                        .firstWhere((d) => d.key == key)
                        .params,
                  )
                  as ParamsOk<DisciplineParams>)
              .value
              .qualification
              .shootoff!;
      final jamby = chain('jamby');
      // 5 стрел фазы 1 (по 1) + фаза 2 + ещё одно окно: 5 + 4 + 3 = 12.
      expect(
        boundaryShootoffScoreError(
          jamby,
          total: 12,
          arrows: [1, 1, 1, 1, 1, 4, 3],
        ),
        isNull,
      );
      expect(
        boundaryShootoffScoreError(jamby, total: 4, arrows: [4]),
        isNull,
        reason: 'phase-2 window recorded alone',
      );
      for (final key in ['puta', 'qalqan']) {
        // 9 + 1 = 10 — наибольший счёт до решения судьи/замера.
        expect(boundaryShootoffScoreError(chain(key), total: 10), isNull);
        expect(
          boundaryShootoffScoreError(chain(key), total: 11),
          'shootoff_total_exceeds_phases',
          reason: key,
        );
        expect(
          boundaryShootoffScoreError(
            chain(key),
            total: 10,
            arrows: [for (var i = 0; i < 11; i++) i == 0 ? 0 : 1],
          ),
          'shootoff_arrows_exceed_phases',
          reason: key,
        );
      }
    });

    test('a total that is not the sum of its arrows is invalid_value', () {
      final b = EventBuilder();
      final mismatch = b.tieResolved([
        {
          ...tieGroup('tb:2', ['b', 'c'], ['c', 'b']),
          'shootoff_scores': [
            {
              'entry_id': 'b',
              'total': 1,
              'arrows': [1, 0, 1],
            },
            {
              'entry_id': 'c',
              'total': 3,
              'arrows': [1, 1, 1],
            },
          ],
        },
      ]);
      final s = fold(['a', 'b', 'c'], p: phased, [...boundary(b), mismatch]);
      expect(codes(s), [
        'invalid_value:${mismatch.eventId}',
        'tie_unresolved:tb:2',
      ]);
    });

    test('scores with a non-shootoff method or wrong people are invalid', () {
      final b = EventBuilder();
      final wrongMethod = b.tieResolved([
        resolvedGroup(['c', 'b'], {'b': 5, 'c': 7}, method: 'protocol'),
      ]);
      final s1 = fold(['a', 'b', 'c'], [...boundary(b), wrongMethod]);
      expect(codes(s1), [
        'invalid_value:${wrongMethod.eventId}',
        'tie_unresolved:tb:2',
      ]);

      final b2 = EventBuilder();
      final wrongPeople = b2.tieResolved([
        resolvedGroup(['c', 'b'], {'b': 5, 'a': 7}),
      ]);
      final s2 = fold(['a', 'b', 'c'], [...boundary(b2), wrongPeople]);
      expect(codes(s2), [
        'invalid_value:${wrongPeople.eventId}',
        'tie_unresolved:tb:2',
      ]);
    });
  });

  test(
    'conflicts, invalid values and bad references become flags, not crashes',
    () {
      final b = EventBuilder();
      final s = fold(
        ['a', 'b'],
        [
          b.endArrows('a', 1, [1, 1, 1]),
          b.endArrows('a', 1, [1, 1, 0], author: 'judge-2'),
          b.endArrows('b', 1, [2, 0, 0]),
          b.endArrows('ghost', 1, [1, 0, 0]),
          b.statusChanged('ghost', 'dns'),
        ],
      );
      expect(codes(s), [
        'invalid_value:end:b:1',
        'invalid_value:end:ghost:1',
        'invalid_value:ev-00005', // statusChanged('ghost') — пятое событие
        'score_conflict:end:a:1',
        // У a (конфликт) и b (негодное значение) нет действующего значения →
        // оба 0, два допущенных на 1-й позиции при N = 2 — группа требует
        // разрешения (правила §4.3).
        'tie_unresolved:tb:0',
      ]);
      expect(s.seeds, isNull);
    },
  );

  group('score.voided annuls stage-level events (P1c)', () {
    test('annulling a tie.resolved makes the group unresolved again', () {
      final b = EventBuilder();
      final base = scores(b, {
        'a': [
          [1, 1, 1],
          [1, 1, 1],
        ],
        'b': [
          [1, 1, 0],
          [0, 0, 0],
        ],
        'c': [
          [1, 0, 1],
          [0, 0, 0],
        ],
      });
      final res = b.tieResolved([
        tieGroup('tb:2', ['b', 'c'], ['c', 'b']),
      ]);
      expect(fold(['a', 'b', 'c'], [...base, res]).flags, isEmpty);
      final s = fold(['a', 'b', 'c'], [...base, res, b.voidEvent(res)]);
      expect(codes(s), ['tie_unresolved:tb:2']);
      expect(s.tieGroups.single.state, 'unresolved');
      expect(s.seeds, isNull);
    });

    test('annulling a dns makes the entry active again', () {
      final b = EventBuilder();
      final events = scores(b, {
        'a': [
          [1, 1, 1],
          [0, 0, 0],
        ],
        'b': [
          [1, 1, 0],
          [0, 0, 0],
        ],
      });
      final dns = b.statusChanged('a', 'dns');
      expect(fold(['a', 'b'], [...events, dns]).seeds, ['b']);
      final s = fold(['a', 'b'], [...events, dns, b.voidEvent(dns)]);
      expect(s.standings.first.status, EntryStatus.active);
      expect(s.seeds, ['a', 'b']);
      expect(s.flags, isEmpty);
    });

    test('two voids of a status for an unknown entry leave no flags', () {
      final b = EventBuilder();
      final ghost = b.statusChanged('ghost', 'dns');
      final s = fold(
        ['a', 'b'],
        [ghost, b.voidEvent(ghost), b.voidEvent(ghost)],
        advance: null,
      );
      expect(s.flags, isEmpty);
    });

    test('two voids of an orphan correction leave no flags', () {
      final b = EventBuilder();
      final lost = b.endArrows('a', 1, [1, 0, 0]); // в журнал не попал
      final orphan = b.correct(lost, arrows([1, 1, 0]));
      final s = fold(
        ['a', 'b'],
        [orphan, b.voidEvent(orphan), b.voidEvent(orphan)],
        advance: null,
      );
      expect(s.flags, isEmpty);
    });

    test('a void of an annulling void is a no-op, not an orphan', () {
      final b = EventBuilder();
      final ghost = b.statusChanged('ghost', 'dns');
      final annul = b.voidEvent(ghost);
      final s = fold(
        ['a', 'b'],
        [ghost, annul, b.voidEvent(annul)],
        advance: null,
      );
      expect(s.flags, isEmpty);
    });
  });

  test('without a following bracket, ties never block', () {
    final b = EventBuilder();
    final s = fold(
      ['a', 'b'],
      scores(b, {
        'a': [
          [1, 0, 0],
          [0, 0, 0],
        ],
        'b': [
          [1, 0, 0],
          [0, 0, 0],
        ],
      }),
      advance: null,
    );
    expect(s.flags, isEmpty);
    expect(s.seeds, isNull);
    expect(s.standings.map((r) => r.qualified), [false, false]);
  });

  test('a submitted but incomplete end blocks seeding', () {
    final b = EventBuilder();
    final full = scores(b, {
      'a': [
        [1, 1, 1],
        [1, 1, 1],
      ],
      'c': [
        [0, 0, 0],
        [0, 0, 0],
      ],
    });
    final entered = b.endArrows('b', 1, [1, 0, null]);
    final bEnd2 = b.end('b', 2, [1, 1, 0]);
    final open = fold(['a', 'b', 'c'], [...full, entered, ...bEnd2]);
    expect(codes(open), isEmpty, reason: 'entered, not submitted');

    final submitted = fold(
      ['a', 'b', 'c'],
      [...full, entered, ...bEnd2, b.endSubmit('b', 1)],
    );
    expect(codes(submitted), ['incomplete_value:end:b:1']);
    expect(submitted.seeds, isNull);
  });
}
