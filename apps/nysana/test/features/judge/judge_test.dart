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
