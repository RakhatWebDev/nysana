import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/judge/judge.dart';
import 'package:nysana/shared/judge_work.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../support/app_harness.dart';

const _profile = Profile(
  personId: 'p1',
  nysanaNo: 10001,
  names: PersonNames(
    base: NameForm(familyName: 'Family', givenName: 'Given'),
  ),
);

Map<String, Object?> _program({
  required String id,
  required String input,
  String phase = 'scoring',
}) => {
  'competition_id': id,
  'preset_name': {'ru': input == 'per_arrow' ? 'Пута' : 'Калкан'},
  'category': 'men',
  'stage_id': 'stage-$id',
  'lifecycle': 'open',
  'phase': phase,
  'params': {
    'ends': 7,
    'arrows_per_end': 9,
    'arrow_values': [0, 1],
    'input': input,
  },
  'entries': [
    {
      'entry_id': 'e1',
      'nysana_no': 10010,
      'name': 'Айдаров Нурлан',
      'target_no': 1,
      'position': 'A',
    },
    {
      'entry_id': 'e2',
      'nysana_no': 10011,
      'name': 'Беков Ерлан',
      'target_no': 1,
      'position': 'B',
    },
  ],
};

final _work = [
  {
    'assignment_id': 'a2',
    'tournament_id': 't1',
    'tournament_slug': 'cup',
    'tournament_name': {'ru': 'Кубок Алматы'},
    'starts_on': '2027-01-20',
    'scope': {
      'targets': [1],
      'disciplines': ['puta'],
    },
    'targets': [1],
    'competitions': [_program(id: 'c4', input: 'per_arrow')],
  },
  {
    'assignment_id': 'a1',
    'tournament_id': 't1',
    'tournament_slug': 'cup',
    'tournament_name': {'ru': 'Кубок Алматы'},
    'starts_on': '2027-01-20',
    'scope': {
      'targets': [1],
    },
    'targets': [1],
    'competitions': [
      _program(id: 'c1', input: 'end_total'),
      _program(id: 'c2', input: 'per_arrow'),
      _program(id: 'c3', input: 'end_total', phase: 'waiting'),
    ],
  },
];

Map<String, Object?> _bracketMatch(
  String id, {
  int round = 5,
  String kind = 'main',
  String? entry2 = 'e2',
}) => {
  'match_id': id,
  'kind': kind,
  'round': round,
  'position': 1,
  'entry1': 'e1',
  'entry2': entry2,
  'name1': 'Айдаров Нурлан',
  'name2': entry2 == null ? '' : 'Беков Ерлан',
  'status': 'in_progress',
  'winner_entry': null,
  'state': {'method': entry2 == null ? 'bye' : 'none'},
};

Map<String, Object?> _bracket({String phase = 'scoring'}) => {
  'stage_id': 'bracket-c5',
  'lifecycle': 'open',
  'phase': phase,
  'size': 32,
  'params': {
    'format': 'bracket.single_elimination@1',
    'params': {
      'match': {
        'format': 'match.cumulative@1',
        'params': {
          'input': 'end_total',
          'rounds': 3,
          'arrows_per_round': 9,
          'arrow_values': [0, 1],
          'shootoff': [
            {
              'kind': 'arrows',
              'arrows': 1,
              'arrow_values': [0, 1],
            },
            {'kind': 'closest_to_center', 'measure': 'mm'},
          ],
        },
      },
    },
  },
  'matches': [
    _bracketMatch('m-bye', round: 1, entry2: null),
    _bracketMatch('m-final'),
    _bracketMatch('m-third', kind: 'third'),
  ],
};

final _programmeJudge = [
  {
    'assignment_id': 'a3',
    'tournament_id': 't1',
    'tournament_slug': 'cup',
    'tournament_name': {'ru': 'Кубок Алматы'},
    'starts_on': '2027-01-20',
    'scope': {
      'disciplines': ['qalqan'],
      'categories': ['men'],
    },
    'targets': <int>[],
    'competitions': [
      {
        ..._program(id: 'c5', input: 'end_total', phase: 'closed'),
        'bracket': _bracket(),
      },
    ],
  },
];

Map<String, Object?> _leagueMatch(String id, int tour, int target) => {
  'match_id': id,
  'tour': tour,
  'position': target,
  'target': target,
  'entry1': 'e1',
  'entry2': 'e2',
  'name1': 'Айдаров Нурлан',
  'name2': 'Беков Ерлан',
  'status': 'pending',
  'winner_entry': null,
};

final _leagueJudge = [
  {
    ..._programmeJudge.single,
    'competitions': [
      {
        ..._program(id: 'c6', input: 'end_total', phase: 'scoring'),
        'league': {
          'stage_id': 'league-c6',
          'phase': 'scoring',
          'params': {
            'format': 'league.round_robin@1',
            'params': {
              'match': {
                'format': 'match.sets@1',
                'params': {
                  'input': 'end_total',
                  'ends': 5,
                  'arrows_per_end': 5,
                  'arrow_values': [0, 1],
                },
              },
            },
          },
          'matches': [
            _leagueMatch('l1', 1, 1),
            {..._leagueMatch('l2', 1, 2), 'status': 'void'},
          ],
        },
      },
    ],
  },
];

final class _Work implements JudgeWorkRepository {
  _Work(this.json);
  final Object? json;
  @override
  Future<Object?> load(String locale) async => json;
}

final class _Desk implements JudgeDesk {
  bool working = false;
  String? refuse;
  Map<String, Object?>? startedWith;
  final entered = <Map<String, Object?>>[];
  final _changes = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<bool> isWorking(Map<String, Object?> scope) async =>
      working &&
      (startedWith == null || jsonEncode(startedWith) == jsonEncode(scope));

  @override
  Future<void> startWork(Map<String, Object?> scope) async {
    if (refuse case final code?) throw JudgeDeskError(code);
    startedWith = scope;
    working = true;
  }

  @override
  Future<void> enterEnd({
    required String stageId,
    required String entryId,
    required int end,
    int? total,
    List<int>? arrows,
  }) async {
    entered.add({
      'stage': stageId,
      'entry': entryId,
      'end': end,
      'total': ?total,
      'arrows': ?arrows,
    });
  }

  @override
  Future<JudgeBoard> board(String stageId) async => JudgeBoard(
    unsent: entered.length,
    ends: {
      for (final e in entered)
        if (e['stage'] == stageId)
          '${e['entry']}:${e['end']}': JudgeEnd(
            total:
                e['total'] as int? ??
                (e['arrows']! as List<int>).fold<int>(0, (s, a) => s + a),
            arrows: null,
            status: ScreenStatus.notSent,
          ),
    },
  );

  final scored = <Map<String, Object?>>[];
  final matchEvents = <(String, Map<String, Object?>)>[];

  /// The phone's fold of the match: set by the test.
  JudgeMatchBoard Function()? fold;

  @override
  Future<void> enterScore({
    required String stageId,
    required Map<String, Object?> subject,
    int? total,
    List<int>? arrows,
  }) async {
    scored.add({...subject, 'total': ?total, 'arrows': ?arrows});
  }

  @override
  Future<void> recordMatch({
    required String stageId,
    required String type,
    required Map<String, Object?> payload,
  }) async {
    matchEvents.add((type, payload));
  }

  @override
  Future<JudgeMatchBoard> matchBoard(String stageId, String matchId) async {
    final f = fold;
    if (f != null) return f();
    return JudgeMatchBoard(
      scores: {
        for (final s in scored)
          if (s['match_id'] == matchId)
            '${s['subject'] == 'round' ? 'round' : 'so'}:'
                '${s['round'] ?? s['phase']}:${s['side']}': JudgeEnd(
              total: s['total'] as int?,
              arrows: null,
              status: ScreenStatus.notSent,
            ),
      },
      unsent: scored.length,
    );
  }

  @override
  Future<void> syncNow() async {}

  @override
  Future<void> close() async {}
}

Future<_Desk> _pump(
  WidgetTester tester, {
  Object? work,
  String location = '/judge/a1/c1',
  _Desk? desk,
}) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final d = desk ?? _Desk();
  await pumpApp(
    tester,
    id: FakeIdRepository(
      const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
    ),
    location: location,
    overrides: [
      judgeWorkRepositoryProvider.overrideWithValue(_Work(work ?? _work)),
      judgeDeskProvider.overrideWith((ref, tournamentId) async => d),
    ],
  );
  await tester.pumpAndSettle();
  return d;
}

void main() {
  testWidgets('the profile shows «Судейство» only to a judge', (tester) async {
    await _pump(tester, location: '/me');
    expect(find.text('Судейство'), findsOneWidget);
    // The profile grew (history, links); the card is below the fold.
    await tester.ensureVisible(find.text('Судейство'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Судейство'));
    await tester.pumpAndSettle();
    expect(find.text('Кубок Алматы'), findsNWidgets(2));
    expect(find.text('Мишени: 1'), findsNWidgets(2));
    expect(find.text('Калкан · men'), findsNWidgets(2));
    expect(find.text('Пута · men'), findsNWidgets(2));
    expect(find.text('Не начат'), findsOneWidget);
  });

  testWidgets('no assignment: no «Судейство»', (tester) async {
    await _pump(tester, location: '/me', work: const <Object?>[]);
    expect(find.text('Судейство'), findsNothing);
  });

  testWidgets('start work, then enter an end total', (tester) async {
    final desk = await _pump(tester);
    expect(find.text('Начать работу'), findsOneWidget);
    expect(find.text('Айдаров Нурлан'), findsOneWidget);
    await tester.tap(find.text('Начать работу'));
    await tester.pumpAndSettle();
    expect(desk.startedWith, {
      'targets': [1],
    });
    expect(find.text('Начать работу'), findsNothing);
    await tester.tap(find.text('Айдаров Нурлан'));
    await tester.pumpAndSettle();
    expect(find.text('Подход 1 из 7'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '7'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Записать подход'));
    await tester.pumpAndSettle();
    expect(desk.entered.single, {
      'stage': 'stage-c1',
      'entry': 'e1',
      'end': 1,
      'total': 7,
    });
    expect(find.text('1: 7'), findsOneWidget);
    expect(find.text('Сумма 7'), findsOneWidget);
    expect(find.text('1 подход ждёт отправки'), findsOneWidget);
    // The next tap goes to end 2.
    expect(find.text('Нажмите, чтобы ввести подход 2'), findsOneWidget);
  });

  testWidgets('per arrow: every arrow hit or miss before saving', (
    tester,
  ) async {
    final desk = await _pump(
      tester,
      location: '/judge/a1/c2',
      desk: _Desk()..working = true,
    );
    await tester.tap(find.text('Беков Ерлан'));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(NysanaButton, 'Записать подход');
    expect(tester.widget<NysanaButton>(save).onPressed, isNull);
    for (var i = 0; i < 9; i++) {
      await tester.tap(find.text(i.isEven ? 'Попал' : 'Мимо').at(i));
      await tester.pump();
    }
    expect(find.text('Сумма 5'), findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(desk.entered.single['arrows'], [1, 0, 1, 0, 1, 0, 1, 0, 1]);
  });

  testWidgets('another assignment of the tournament needs its own start', (
    tester,
  ) async {
    final desk = await _pump(tester);
    await tester.tap(find.text('Начать работу'));
    await tester.pumpAndSettle();
    expect(find.text('Начать работу'), findsNothing);
    await _pump(tester, location: '/judge/a2/c4', desk: desk);
    expect(find.text('Начать работу'), findsOneWidget);
  });

  testWidgets('a stage not started takes no ends', (tester) async {
    final d = _Desk()..working = true;
    await _pump(tester, location: '/judge/a1/c3', desk: d);
    expect(
      find.text(
        'Главный судья ещё не начал этап. Потяните вниз, чтобы обновить.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Айдаров Нурлан'));
    await tester.pumpAndSettle();
    expect(find.text('Подход 1 из 7'), findsNothing);
  });

  testWidgets('the web is told to use the Android app', (tester) async {
    final d = _Desk()..refuse = 'not_enabled_in_v1';
    await _pump(tester, desk: d);
    await tester.tap(find.text('Начать работу'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Подходы вводятся в приложении на Android; на сайте видны только мишени.',
      ),
      findsOneWidget,
    );
    expect(find.text('Начать работу'), findsOneWidget);
  });

  testWidgets('a programme judge sees the bracket and opens a match', (
    tester,
  ) async {
    await _pump(
      tester,
      location: '/judge',
      work: _programmeJudge,
      desk: _Desk()..working = true,
    );
    expect(find.text('Вся программа'), findsOneWidget);
    expect(find.text('Идёт'), findsOneWidget);
    await tester.tap(find.text('Калкан · men'));
    await tester.pumpAndSettle();
    expect(find.text('Сетка'), findsOneWidget);
    // The bye is not a match to score.
    expect(find.byKey(const Key('judge-match-m-bye')), findsNothing);
    expect(find.text('Финал · идёт'), findsOneWidget);
    expect(find.text('За 3 место · идёт'), findsOneWidget);
    await tester.tap(find.text('Финал · идёт'));
    await tester.pumpAndSettle();
    expect(find.text('Матч · Финал'), findsOneWidget);
    expect(find.text('Раунд 3'), findsOneWidget);
  });

  testWidgets('match: rounds for both sides, a level score opens the '
      'shoot-off', (tester) async {
    final desk = await _pump(
      tester,
      location: '/judge/a3/c5/match/m-final',
      work: _programmeJudge,
      desk: _Desk()..working = true,
    );
    // Round 1, side 2.
    await tester.tap(find.text('…').at(1));
    await tester.pumpAndSettle();
    expect(find.text('Беков Ерлан'), findsWidgets);
    await tester.tap(find.widgetWithText(ChoiceChip, '6'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Записать подход'));
    await tester.pumpAndSettle();
    expect(desk.scored.single, {
      'subject': 'round',
      'match_id': 'm-final',
      'round': 1,
      'side': 2,
      'entry_id': 'e2',
      'total': 6,
    });
    // All rounds level: the first shoot-off phase shows.
    desk.scored.clear();
    for (var r = 1; r <= 3; r++) {
      for (final side in [1, 2]) {
        desk.scored.add({
          'subject': 'round',
          'match_id': 'm-final',
          'round': r,
          'side': side,
          'total': 5,
        });
      }
    }
    await tester.tap(find.byTooltip('Отправить сейчас'));
    desk._changes.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Перестрелка 1'), findsOneWidget);
    // Level again: closest to centre in mm.
    for (final side in [1, 2]) {
      desk.scored.add({
        'subject': 'shootoff',
        'match_id': 'm-final',
        'phase': 1,
        'side': side,
        'total': 1,
      });
    }
    desk._changes.add(null);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('judge-mm-2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('judge-mm-field')), '35');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('judge-mm-save')));
    await tester.pumpAndSettle();
    expect(desk.matchEvents.single.$1, 'shootoff.measured');
    expect(desk.matchEvents.single.$2, {
      'match_id': 'm-final',
      'side': 2,
      'entry_id': 'e2',
      'distance_mm': 35,
    });
  });

  testWidgets('a decided match is finished by the judge', (tester) async {
    final desk = _Desk()
      ..working = true
      ..fold = () => const JudgeMatchBoard(
        status: 'decided',
        winnerSide: 1,
        method: 'score',
        total1: 18,
        total2: 15,
        flags: ['match_completion_missing'],
      );
    await _pump(
      tester,
      location: '/judge/a3/c5/match/m-final',
      work: _programmeJudge,
      desk: desk,
    );
    expect(find.text('Победитель: Айдаров Нурлан'), findsOneWidget);
    await tester.tap(find.byKey(const Key('judge-complete')));
    await tester.pumpAndSettle();
    expect(desk.matchEvents.single.$1, 'match.completed');
    expect(desk.matchEvents.single.$2, {'match_id': 'm-final'});
  });

  testWidgets('a league judge sees tours and plays a match without a '
      'shoot-off', (tester) async {
    await _pump(
      tester,
      location: '/judge/a3/c6',
      work: _leagueJudge,
      desk: _Desk()..working = true,
    );
    expect(find.text('Лига'), findsOneWidget);
    expect(find.text('Тур 1 · Мишень 1 · ждёт'), findsOneWidget);
    // A void match (a withdrawn archer) is not played.
    expect(find.byKey(const Key('judge-match-l2')), findsNothing);
    await tester.tap(find.text('Тур 1 · Мишень 1 · ждёт'));
    await tester.pumpAndSettle();
    expect(find.text('Подход 5'), findsOneWidget);
    expect(find.text('Выиграно подходов'), findsOneWidget);
  });

  test('judge_work json parses programmes and inputs', () {
    final a = judgeWorkFromJson(_work).last;
    expect(a.programs.map((p) => p.input), [
      JudgeInput.endTotal,
      JudgeInput.perArrow,
      JudgeInput.endTotal,
    ]);
    expect(a.programs.first.maxEndTotal, 9);
    expect(a.programs.last.started, isFalse);
  });
}
