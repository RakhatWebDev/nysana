import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';

import '../../support/app_harness.dart';

FakeIdRepository _signedIn() => FakeIdRepository(
  const SignedInSession(userId: 'u1', profile: ProfileNone()),
);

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

TrainingDiary _diary(MemoryTrainingStore store) => TrainingDiary(
  ownerId: 'u1',
  store: store,
  channel: TrainingChannel(ownerId: 'u1', store: store, transport: _Offline()),
  autoSync: false,
);

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f.last);
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

Future<void> _tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('my gear: add a bow and a set, the training entry opens it', (
    tester,
  ) async {
    await _tall(tester);
    final store = MemoryTrainingStore();
    final app = await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training',
    );
    await tester.pumpAndSettle();

    await _tapKey(tester, 'training-gear');
    expect(app.location, '/training/gear');

    await _tapKey(tester, 'gear-add-bow');
    await tester.enterText(
      find.byKey(const ValueKey('gear-bow-name')),
      'Ақ садақ',
    );
    await _tapKey(tester, 'gear-bow-type-kazakh');
    await tester.enterText(find.byKey(const ValueKey('gear-bow-lbs')), '35');
    await _tapKey(tester, 'gear-save');
    expect(find.text('Ақ садақ'), findsOneWidget);
    final bows = await store.rows('u1', TrainingTable.bows);
    expect(bows.single.data['bow_type'], 'kazakh');
    expect(bows.single.data['draw_lbs'], 35.0);

    await _tapKey(tester, 'gear-add-set');
    await tester.enterText(
      find.byKey(const ValueKey('gear-set-name')),
      'Бамбук',
    );
    await tester.enterText(find.byKey(const ValueKey('gear-set-count')), '6');
    await _tapKey(tester, 'gear-set-material-bamboo');
    await _tapKey(tester, 'gear-save');
    expect(find.text('Бамбук'), findsOneWidget);
    final sets = await store.rows('u1', TrainingTable.arrowSets);
    expect(sets.single.data['arrow_count'], 6);
    expect(sets.single.data['material'], 'bamboo');

    // One bow and one set: nothing to compare yet.
    final compare = tester.widget<ButtonStyleButton>(
      find
          .descendant(
            of: find.byKey(const ValueKey('gear-compare')),
            matching: find.bySubtype<ButtonStyleButton>(),
          )
          .first,
    );
    expect(compare.onPressed, isNull);
  });

  testWidgets('a block takes the last gear and the line changes it', (
    tester,
  ) async {
    await _tall(tester);
    final store = MemoryTrainingStore();
    final seed = _diary(store);
    final bow = await seed.saveBow(name: 'Ақ садақ');
    final a = await seed.saveArrowSet(name: 'Бамбук', arrowCount: 6);
    final b = await seed.saveArrowSet(name: 'Карбон', arrowCount: 6);
    final id = await seed.startSession(first: BlockSetup.forTarget('jamby'));
    final block = (await seed.session(id))!.current!.id;
    await seed.setBlockGear(block, bowId: bow, arrowSetId: a);
    await seed.close();

    final app = await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training/s/$id',
    );
    await tester.pumpAndSettle();
    expect(app.location, '/training/s/$id');
    expect(find.byKey(ValueKey('gear-line-$block')), findsOneWidget);
    expect(find.textContaining('Бамбук'), findsWidgets);

    await _tapKey(tester, 'gear-line-$block');
    await _tapKey(tester, 'gear-pick-set-$b');
    await _tapKey(tester, 'gear-save');
    final row = (await store.rows(
      'u1',
      TrainingTable.blocks,
    )).singleWhere((r) => r.data['id'] == block);
    expect(row.data['arrow_set_id'], b);
    expect(row.data['bow_id'], bow);
  });

  testWidgets('compare two sets: 60 % against 40 % on Жамбы', (tester) async {
    await _tall(tester);
    final store = MemoryTrainingStore();
    final seed = _diary(store);
    final bamboo = await seed.saveArrowSet(name: 'Бамбук', arrowCount: 6);
    final carbon = await seed.saveArrowSet(name: 'Карбон', arrowCount: 6);
    for (final (set, hits) in [(bamboo, 3), (carbon, 2)]) {
      final id = await seed.startSession(first: BlockSetup.forTarget('jamby'));
      final block = (await seed.session(id))!.current!.id;
      await seed.setBlockGear(block, arrowSetId: set);
      for (var i = 0; i < 80; i++) {
        await seed.addEnd(block, hits: hits);
      }
      await seed.finish(id);
    }
    await seed.close();

    await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training/gear/compare',
    );
    await tester.pumpAndSettle();
    final verdict = tester.widget<Text>(
      find.byKey(const ValueKey('gear-verdict')),
    );
    expect(verdict.data, contains('Бамбук'));
    expect(verdict.data, contains('20'));
  });
}
