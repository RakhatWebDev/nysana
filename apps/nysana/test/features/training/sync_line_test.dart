import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/training/training_providers.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';

import '../../support/app_harness.dart';

/// A server that accepts everything, is off, or refuses every session.
final class _Server implements TrainingTransport {
  bool offline = false;
  bool refuse = false;
  bool noProfile = false;
  int pulls = 0;

  Map<String, Object?> _now() => {
    'server_now': DateTime.now().toUtc().toIso8601String(),
  };

  @override
  Future<Map<String, Object?>> pull(String o, int after, int limit) async {
    if (offline) throw const TransportUnavailable('offline');
    pulls++;
    return {..._now(), 'rows': <Object?>[], 'cursor': after, 'more': false};
  }

  @override
  Future<Map<String, Object?>> push(
    String o,
    Map<String, List<Map<String, Object?>>> changes,
  ) async {
    if (offline) throw const TransportUnavailable('offline');
    if (noProfile) throw const TrainingNeedsProfile();
    return {
      ..._now(),
      'rejected': [
        if (refuse)
          for (final r
              in changes[TrainingTable.sessions.wire] ??
                  const <Map<String, Object?>>[])
            {
              'table': TrainingTable.sessions.wire,
              'id': r['id'],
              'reason': 'training_invalid',
            },
      ],
    };
  }
}

FakeIdRepository _signedIn() => FakeIdRepository(
  const SignedInSession(userId: 'u1', profile: ProfileNone()),
);

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

/// A diary with one unfinished training of [setup]; answers its id.
Future<String> _seed(MemoryTrainingStore store, BlockSetup setup) async {
  final diary = TrainingDiary(
    ownerId: 'u1',
    store: store,
    channel: TrainingChannel(ownerId: 'u1', store: store, transport: _Server()),
    autoSync: false,
  );
  final id = await diary.startSession(first: setup);
  await diary.close();
  return id;
}

/// Past the 2 s before sending.
Future<void> _wait(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  testWidgets('a training says: sent, saved on the phone, sent again', (
    tester,
  ) async {
    _tall(tester);
    final server = _Server();
    final store = MemoryTrainingStore();
    final id = await _seed(store, BlockSetup.forTarget('jamby'));
    await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training/s/$id',
      overrides: [trainingTransportProvider.overrideWithValue(server)],
    );
    await tester.pumpAndSettle();
    expect(find.text('Отправлено'), findsOneWidget);

    server.offline = true;
    await tester.tap(find.byKey(const ValueKey('training-hits-4')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Сохранено на телефоне, отправляем'), findsOneWidget);
    await _wait(tester);
    expect(
      find.text('Сохранено на телефоне, уйдёт, когда появится связь'),
      findsOneWidget,
    );

    // The network is back and so is the app: no waiting for the next try.
    server.offline = false;
    final pulls = server.pulls;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(server.pulls, greaterThan(pulls));
    expect(find.text('Отправлено'), findsOneWidget);
    await _dispose(tester);
  });

  testWidgets('a refused training offers «Повторить»', (tester) async {
    _tall(tester);
    final server = _Server()..refuse = true;
    final store = MemoryTrainingStore();
    final id = await _seed(store, BlockSetup.forTarget('jamby'));
    await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training/s/$id',
      overrides: [trainingTransportProvider.overrideWithValue(server)],
    );
    await tester.pumpAndSettle();
    expect(find.text('Сервер не принял часть записей'), findsOneWidget);
    server.refuse = false;
    await tester.tap(find.byKey(const ValueKey('training-sync-retry')));
    await tester.pumpAndSettle();
    expect(find.text('Отправлено'), findsOneWidget);
    await _dispose(tester);
  });

  testWidgets('without a profile the training asks to fill it in', (
    tester,
  ) async {
    _tall(tester);
    final server = _Server()..noProfile = true;
    final store = MemoryTrainingStore();
    final id = await _seed(store, BlockSetup.forTarget('jamby'));
    final app = await pumpApp(
      tester,
      id: _signedIn(),
      training: store,
      location: '/training/s/$id',
      overrides: [trainingTransportProvider.overrideWithValue(server)],
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Сохранено на телефоне. Заполните профиль, и записи отправятся',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('training-sync-profile')));
    await tester.pumpAndSettle();
    expect(app.location, '/me/find');
    await _dispose(tester);
  });

  testWidgets('arrows of an unfinished end survive a restart', (tester) async {
    _tall(tester);
    final store = MemoryTrainingStore();
    final id = await _seed(store, BlockSetup.forTarget('orta_asia'));
    Future<void> open({bool relaunch = false}) async {
      await pumpApp(
        tester,
        id: _signedIn(),
        training: store,
        location: '/training/s/$id',
        relaunch: relaunch,
      );
      await tester.pumpAndSettle();
    }

    String entered() => tester
        .widget<Text>(find.byKey(const ValueKey('training-zones-entered')))
        .data!;

    await open();
    for (final z in [5, 3]) {
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(ValueKey('training-zone-$z')));
      await tester.pumpAndSettle();
    }
    expect(entered(), startsWith('5  3  ·'));

    await open(relaunch: true);
    expect(entered(), startsWith('5  3  ·'));

    // Finishing the end empties the pad, also after a restart.
    while (find.text('Подход 2').evaluate().isEmpty &&
        find.textContaining('Подход 2 из').evaluate().isEmpty) {
      await tester.tap(find.byKey(const ValueKey('training-zone-1')));
      await tester.pumpAndSettle();
    }
    await open(relaunch: true);
    expect(entered(), startsWith('·'));
  });
}
