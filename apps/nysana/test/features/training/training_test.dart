import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana/features/training/training_providers.dart';

import '../../support/app_harness.dart';
import '../../support/strings.dart';

FakeIdRepository _signedIn() => FakeIdRepository(
  const SignedInSession(userId: 'u1', profile: ProfileNone()),
);

Future<void> _tapKey(WidgetTester tester, String key) async {
  // Slower than a double tap: the pads ignore those.
  await tester.pump(const Duration(milliseconds: 400));
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f);
  // The page settles after the scroll (the progress card loads its month).
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final f = find.text(text);
  await tester.ensureVisible(f.last);
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

/// The stance chip selected for the next end.
String? _stance(WidgetTester tester) {
  for (final s in ['standing', 'turning', 'kneeling']) {
    final f = find.byKey(ValueKey('training-next-stance-$s'));
    if (f.evaluate().isNotEmpty && tester.widget<ChoiceChip>(f).selected) {
      return s;
    }
  }
  return null;
}

String _total(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('training-total'))).data!;

void main() {
  testWidgets('a guest is asked to sign in', (tester) async {
    await pumpApp(tester, id: FakeIdRepository(), location: '/training');
    await tester.pumpAndSettle();
    expect(find.text(trainingPhrase), findsOneWidget);
    expect(find.text(signInButton), findsOneWidget);
  });

  testWidgets('a double tap on a score records one end', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await pumpApp(
      tester,
      id: _signedIn(),
      training: MemoryTrainingStore(),
      location: '/training',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-start');
    await _tapText(tester, 'Начать блок');

    final four = find.byKey(const ValueKey('training-hits-4'));
    await tester.ensureVisible(four);
    await tester.pumpAndSettle();
    await tester.tap(four);
    // The end is on the screen before the second half of the double tap.
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Подход 2'), findsOneWidget);
    await tester.tap(four);
    await tester.pumpAndSettle();
    expect(find.text('Подход 2'), findsOneWidget);
    expect(find.text('4/5'), findsOneWidget);

    // The next end, a moment later, is recorded as usual.
    await _tapKey(tester, 'training-hits-4');
    expect(find.text('8/10'), findsOneWidget);
  });

  testWidgets('undo the last end, the end of a plan, one more round', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = MemoryTrainingStore();
    final diary = TrainingDiary(
      ownerId: 'u1',
      store: store,
      channel: TrainingChannel(
        ownerId: 'u1',
        store: store,
        transport: _NoTransport(),
      ),
      autoSync: false,
    );
    final id = await diary.startSession(first: BlockSetup.forTarget('jamby'));
    await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training/s/$id',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('training-undo-end')), findsNothing);

    await _tapKey(tester, 'training-hits-4');
    await _tapKey(tester, 'training-hits-1');
    expect(find.text('Попаданий: 50 %'), findsOneWidget);
    await _tapKey(tester, 'training-undo-end');
    expect(find.text('Подход 2 удалён, было 1'), findsOneWidget);
    expect(find.text('Подход 2 из 5'), findsOneWidget);
    expect(find.text('Попаданий: 80 %'), findsOneWidget);

    for (var i = 0; i < 4; i++) {
      await _tapKey(tester, 'training-hits-5');
    }
    // The plan is shot: no pad, the next round is offered.
    expect(find.text('Круг закончен'), findsOneWidget);
    expect(find.byKey(const ValueKey('training-hits-5')), findsNothing);

    // Over the plan only on purpose.
    await _tapKey(tester, 'training-more-end');
    expect(find.text('Подход 6'), findsOneWidget);

    await _tapKey(tester, 'training-more-round');
    expect(find.text('Подход 1 из 5'), findsOneWidget);
    final view = (await diary.session(id))!;
    expect(view.blocks.map((b) => b.ends.length), [5, 0]);
    expect(view.blocks[1].setup, view.blocks[0].setup);
    // The round stays a round: it counts for the personal record.
    expect((await diary.personalRecords()).single.best!.points, 24);
    await diary.close();
  });

  testWidgets('Rakhat\'s training: Jamby 30 m, Qalqan 50 m, finish', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = MemoryTrainingStore();
    final app = await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training',
    );
    await tester.pumpAndSettle();
    expect(find.text('Здесь появятся ваши тренировки'), findsOneWidget);
    expect(find.byKey(const ValueKey('training-repeat-last')), findsNothing);

    // «Начать тренировку» → the block sheet starts at Жамбы 30 м, 5 arrows.
    await _tapKey(tester, 'training-start');
    expect(find.text('Новый блок'), findsOneWidget);
    await _tapText(tester, 'Начать блок');
    expect(app.location, startsWith('/training/s/'));
    expect(find.text('Жамбы · 30 м · по 5 в подходе'), findsOneWidget);
    expect(find.text('Подход 1'), findsOneWidget);

    // One tap per end.
    for (final h in [4, 3, 5]) {
      await _tapKey(tester, 'training-hits-$h');
    }
    expect(find.text('12/15'), findsOneWidget);
    expect(find.text('Подход 4'), findsOneWidget);
    expect(_total(tester), '15 стрел');

    // Change distance: Қалқан қазақ fills in 50 м, 9 arrows and plan 7;
    // the plan is changed to 5.
    await _tapKey(tester, 'training-new-block');
    await _tapKey(tester, 'training-target-qalqan');
    await _tapText(tester, '5');
    await _tapText(tester, 'Начать блок');
    expect(find.text('Қалқан қазақ · 50 м · по 9 в подходе'), findsOneWidget);
    expect(find.text('Подход 1 из 5'), findsOneWidget);
    expect(find.byKey(const ValueKey('training-hits-9')), findsOneWidget);
    await _tapKey(tester, 'training-hits-7');
    expect(find.text('7/9'), findsOneWidget);
    expect(_total(tester), '24 стрелы');

    // Fix the first Jamby end: 4 → 2.
    final firstEnd = find.byWidgetPredicate(
      (w) => w is ActionChip && (w.label as Text).data == '4',
    );
    await tester.tap(firstEnd);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('training-hits-2')).last);
    await tester.pumpAndSettle();
    expect(find.text('10/15'), findsOneWidget);

    // Finish: mood, note, before a competition.
    await _tapKey(tester, 'training-finish');
    await _tapKey(tester, 'training-mood-4');
    await tester.enterText(
      find.byKey(const ValueKey('training-note')),
      '50 м ровнее',
    );
    await _tapKey(tester, 'training-before-competition');
    await tester.enterText(
      find.byKey(const ValueKey('training-competition')),
      'ALTYN ORDA',
    );
    await _tapText(tester, 'Закончить');
    expect(find.text('Закончена'), findsOneWidget);
    expect(find.text('Самочувствие — → 4'), findsOneWidget);
    expect(find.text('Перед стартом: ALTYN ORDA'), findsOneWidget);
    expect(find.text('50 м ровнее'), findsOneWidget);
    expect(find.byKey(const ValueKey('training-finish')), findsNothing);

    // The list: the past training and «Повторить тренировку» with its
    // two blocks.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(app.location, '/training');
    // Past trainings are a lazy list under the tiles: scroll to them.
    await tester.scrollUntilVisible(
      find.textContaining('Қалқан қазақ · 50 м · по 9 в подходе  7/9'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    // The month on «Твой прогресс» and the past training.
    expect(find.text('24 стрелы'), findsNWidgets(2));
    expect(
      find.textContaining('Қалқан қазақ · 50 м · по 9 в подходе  7/9'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Повторить тренировку: Жамбы · 30 м · по 5 в подходе → '
        'Қалқан қазақ · 50 м · по 9 в подходе',
      ),
      findsOneWidget,
    );

    // Everything is on the phone, waiting to be sent.
    final rows = await store.dirty('u1');
    expect(rows.where((r) => r.table == TrainingTable.ends), hasLength(4));

    // Repeat: it starts with Жамбы (3 ends then), and «Сменить дистанцию»
    // offers Қалқан with its plan of 5.
    await _tapKey(tester, 'training-repeat-last');
    expect(find.text('Подход 1 из 3'), findsOneWidget);
    await _tapKey(tester, 'training-new-block');
    await _tapText(tester, 'Начать блок');
    expect(find.text('Подход 1 из 5'), findsOneWidget);
    expect(find.byKey(const ValueKey('training-hits-9')), findsOneWidget);
  });

  testWidgets('«Как в прошлый раз» is one tap to the first end', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = MemoryTrainingStore();
    final channel = TrainingChannel(
      ownerId: 'u1',
      store: store,
      transport: _Offline(),
    );
    final seed = TrainingDiary(
      ownerId: 'u1',
      store: store,
      channel: channel,
      autoSync: false,
    );
    final old = await seed.startSession(
      first: const BlockSetup(
        kind: BlockKind.ends,
        disciplineKey: 'jamby',
        distanceM: 30,
      ),
    );
    await seed.addEnd((await seed.session(old))!.current!.id, hits: 3);
    await seed.finish(old);
    await seed.close();

    final app = await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-repeat-last');
    expect(app.location, startsWith('/training/s/'));
    await _tapKey(tester, 'training-hits-5');
    expect(find.text('5/5'), findsOneWidget);
  });

  testWidgets('marks: tap the arrows on the target, then the score', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = MemoryTrainingStore();
    final seed = TrainingDiary(
      ownerId: 'u1',
      store: store,
      channel: TrainingChannel(
        ownerId: 'u1',
        store: store,
        transport: _Offline(),
      ),
      autoSync: false,
    );
    final id = await seed.startSession(first: BlockSetup.forTarget('jamby'));
    await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training/s/$id',
    );
    await tester.pumpAndSettle();
    expect(find.text('Отметить на мишени'), findsOneWidget);
    await _tapKey(tester, 'training-next-marks');
    expect(find.text('Где легли стрелы'), findsOneWidget);
    final face = find.byKey(const ValueKey('training-marks-face'));
    await tester.tapAt(tester.getCenter(face));
    await tester.tapAt(tester.getCenter(face) + const Offset(0, 40));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-marks-miss');
    expect(find.text('Отмечено 3 из 5'), findsOneWidget);
    await _tapKey(tester, 'training-marks-undo');
    expect(find.text('Отмечено 2 из 5'), findsOneWidget);
    await _tapKey(tester, 'training-marks-done');
    expect(find.text('Отмечено 2 из 5'), findsOneWidget);
    await _tapKey(tester, 'training-hits-2');
    expect(find.text('Отметить на мишени'), findsOneWidget);

    final end = (await seed.session(id))!.current!.ends.single;
    expect(end.hits, 2);
    final marks = end.marks!;
    expect(marks, hasLength(2));
    expect(marks.first!.x.abs(), lessThan(20));
    expect(marks.first!.y.abs(), lessThan(20));
    expect(marks.last!.y, lessThan(-100));

    // The end's sheet opens the marks again; «Убрать отметки» clears them.
    await _tapKey(tester, 'training-end-${end.id}');
    expect(find.text('Отмечено 2 из 5'), findsOneWidget);
    await _tapKey(tester, 'training-end-marks');
    await _tapKey(tester, 'training-marks-clear');
    expect((await seed.session(id))!.current!.ends.single.marks, isNull);
    await seed.close();
  });

  testWidgets('a target photo for the next end and in the end sheet', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = MemoryTrainingStore();
    final seed = TrainingDiary(
      ownerId: 'u1',
      store: store,
      channel: TrainingChannel(
        ownerId: 'u1',
        store: store,
        transport: _Offline(),
      ),
      autoSync: false,
    );
    final id = await seed.startSession(first: BlockSetup.forTarget('jamby'));
    var shots = 0;
    await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training/s/$id',
      overrides: [
        trainingPhotoPickerProvider.overrideWithValue(
          () async => _png(++shots),
        ),
      ],
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-next-photo');
    expect(find.text('Фото снято · переснять'), findsOneWidget);
    await _tapKey(tester, 'training-hits-4');
    expect(find.text('Фото мишени'), findsOneWidget);

    final end = (await tester.runAsync(
      () async => (await seed.session(id))!.current!.ends.single,
    ))!;
    expect(end.photo, startsWith('u1/${end.id}-'));
    expect(await tester.runAsync(() => store.photo('u1', end.photo!)), _png(1));

    // The sheet shows it; «Удалить фото» removes it.
    await _tapKey(tester, 'training-end-${end.id}');
    expect(find.byKey(const ValueKey('training-end-photo')), findsOneWidget);
    await _tapKey(tester, 'training-end-photo-remove');
    final after = (await tester.runAsync(
      () async => (await seed.session(id))!.current!.ends.single,
    ))!;
    expect(after.photo, isNull);
    await tester.runAsync(seed.close);
  });

  testWidgets('a refused camera is said, not thrown', (tester) async {
    final store = MemoryTrainingStore();
    final seed = TrainingDiary(
      ownerId: 'u1',
      store: store,
      channel: TrainingChannel(
        ownerId: 'u1',
        store: store,
        transport: _Offline(),
      ),
      autoSync: false,
    );
    final id = await seed.startSession(first: BlockSetup.forTarget('jamby'));
    await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training/s/$id',
      overrides: [
        trainingPhotoPickerProvider.overrideWithValue(
          () async => throw PlatformException(code: 'camera_access_denied'),
        ),
      ],
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-next-photo');
    expect(find.textContaining('Не удалось открыть камеру'), findsOneWidget);
    await tester.runAsync(seed.close);
  });

  testWidgets('Turkish Qalqan: М 1 2 per arrow, total and hits', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await pumpApp(tester, id: _signedIn(), location: '/training');
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-start');
    await _tapKey(tester, 'training-target-qalqan_tr');
    await tester.tap(find.text('3').first);
    await tester.pumpAndSettle();
    await _tapText(tester, 'Начать блок');
    expect(find.text('Қалқан түрік · 50 м · по 3 в подходе'), findsOneWidget);
    expect(find.text('Подход 1 из 7'), findsOneWidget);
    expect(find.byKey(const ValueKey('training-zone-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('training-zone-3')), findsNothing);
    await _tapKey(tester, 'training-zone-2');
    await _tapKey(tester, 'training-zone-1');
    expect(find.text('2  1  ·'), findsOneWidget);
    expect(find.text('Стрела 3 из 3'), findsOneWidget);
    expect(find.text('Сумма: 3'), findsOneWidget);
    await _tapKey(tester, 'training-zone-0');
    expect(find.text('3/6 · попаданий: 2'), findsOneWidget);
    expect(find.text('Подход 2 из 7'), findsOneWidget);
    expect(find.text('·  ·  ·'), findsOneWidget);
    expect(find.text('Сумма: 0'), findsOneWidget);
  });

  testWidgets('Orta Asia: zones 1–5 and the stance of each end', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = MemoryTrainingStore();
    await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-start');
    await _tapKey(tester, 'training-target-orta_asia');
    await _tapText(tester, 'Начать блок');
    expect(find.text('«Орта Азия» · 40 м · по 7 в подходе'), findsOneWidget);
    expect(find.text('Подход 1 из 9'), findsOneWidget);
    expect(_stance(tester), 'standing');
    expect(find.byKey(const ValueKey('training-zone-5')), findsOneWidget);
    expect(find.byKey(const ValueKey('training-zone-6')), findsNothing);
    for (var end = 0; end < 3; end++) {
      for (final z in [5, 4, 3, 0, 1, 2, 5]) {
        await _tapKey(tester, 'training-zone-$z');
      }
    }
    expect(find.text('60/105 · попаданий: 18'), findsOneWidget);
    expect(find.text('Подход 4 из 9'), findsOneWidget);
    expect(_stance(tester), 'turning');

    // Only kneeling today: the pick holds for the next ends.
    await _tapKey(tester, 'training-next-stance-kneeling');
    for (final z in [5, 5, 5, 5, 5, 5, 5]) {
      await _tapKey(tester, 'training-zone-$z');
    }
    expect(find.text('Подход 5 из 9'), findsOneWidget);
    expect(_stance(tester), 'kneeling');

    // The first end was standing; it is fixed to turning in its sheet.
    final firstEnd = find.byWidgetPredicate(
      (w) => w is ActionChip && (w.label as Text).data == '20',
    );
    await tester.tap(firstEnd.first);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(
            find.byKey(const ValueKey('training-end-stance-standing')),
          )
          .selected,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('training-end-stance-turning')));
    await tester.pumpAndSettle();
    final ends = await store.rows('u1', TrainingTable.ends);
    ends.sort(
      (a, b) =>
          (a.data['position']! as int).compareTo(b.data['position']! as int),
    );
    expect(
      [for (final e in ends) e.data['stance']],
      ['turning', null, null, 'kneeling'],
    );
  });

  testWidgets('own target: a name, hit or miss', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await pumpApp(tester, id: _signedIn(), location: '/training');
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-start');
    await _tapKey(tester, 'training-target-own');
    await tester.enterText(
      find.byKey(const ValueKey('training-target-name')),
      'Щит',
    );
    await tester.pumpAndSettle();
    await _tapText(tester, '18 м');
    await _tapText(tester, 'Начать блок');
    expect(find.text('Щит · 18 м · по 5 в подходе'), findsOneWidget);
    await _tapKey(tester, 'training-hits-4');
    expect(find.text('4/5'), findsOneWidget);
  });

  testWidgets('arrows only: warm-up volume counts', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await pumpApp(tester, id: _signedIn(), location: '/training');
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-start');
    await _tapText(tester, 'Только стрелы');
    await _tapText(tester, 'Начать блок');
    expect(find.text('Разминка · Жамбы · 30 м'), findsOneWidget);
    await _tapKey(tester, 'training-add-5');
    await _tapKey(tester, 'training-add-5');
    await _tapKey(tester, 'training-add--1');
    expect(_total(tester), '9 стрел');
  });

  testWidgets('a training is deleted from its menu', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final app = await pumpApp(tester, id: _signedIn(), location: '/training');
    await tester.pumpAndSettle();
    await _tapKey(tester, 'training-start');
    await _tapText(tester, 'Начать блок');
    await _tapKey(tester, 'training-hits-1');
    await _tapKey(tester, 'training-menu');
    await _tapText(tester, 'Удалить тренировку');
    await _tapText(tester, 'Удалить тренировку');
    expect(app.location, '/training');
    expect(find.text('Здесь появятся ваши тренировки'), findsOneWidget);
    expect(find.byKey(const ValueKey('training-repeat-last')), findsNothing);
  });

  testWidgets('an unknown training link says so', (tester) async {
    await pumpApp(tester, id: _signedIn(), location: '/training/s/nope');
    await tester.pumpAndSettle();
    expect(find.text('Тренировка не найдена'), findsOneWidget);
  });
}

final class _Offline implements TrainingTransport {
  @override
  Future<Map<String, Object?>> pull(String ownerId, int after, int limit) =>
      throw const TransportUnavailable('offline');

  @override
  Future<Map<String, Object?>> push(
    String ownerId,
    Map<String, List<Map<String, Object?>>> changes,
  ) => throw const TransportUnavailable('offline');
}

/// A 1×1 PNG that differs by [n] (Image.memory needs real image bytes).
Uint8List _png(int n) => Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0xF8,
  0xCF,
  0xC0,
  0xF0,
  0x1F,
  0x00,
  0x05,
  0x00,
  0x01,
  0xFF,
  0x89,
  0x99,
  0x3D,
  0x1D,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
  n,
]);

final class _NoTransport implements TrainingTransport {
  @override
  Future<Map<String, Object?>> pull(String o, int after, int limit) =>
      throw const TransportUnavailable('off');

  @override
  Future<Map<String, Object?>> push(
    String o,
    Map<String, List<Map<String, Object?>>> changes,
  ) => throw const TransportUnavailable('off');
}
