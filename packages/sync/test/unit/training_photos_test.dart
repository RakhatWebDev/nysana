import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/training_fake_server.dart';

const owner = 'u-a';

/// The storage of photos and the server's purge queue, in memory.
final class FakePhotos implements TrainingPhotoTransport {
  bool offline = false;
  final files = <String, Uint8List>{};
  final purge = <String>[];
  int uploads = 0;

  void _gate() {
    if (offline) throw const TransportUnavailable('offline');
  }

  @override
  Future<void> uploadPhoto(String ownerId, String path, Uint8List bytes) async {
    _gate();
    uploads++;
    files[path] = bytes;
  }

  @override
  Future<Uint8List> downloadPhoto(String ownerId, String path) async {
    _gate();
    return files[path] ?? (throw StateError('no file'));
  }

  @override
  Future<List<String>> photoPurgeList(String ownerId) async {
    _gate();
    return [...purge];
  }

  @override
  Future<void> removePhotos(String ownerId, List<String> paths) async {
    _gate();
    for (final p in paths) {
      files.remove(p);
      purge.remove(p);
    }
  }
}

void main() {
  test('paths', () {
    final at = DateTime.utc(2026, 12, 14, 5);
    final p = trainingPhotoPath('u', 'e-1', at);
    expect(p, 'u/e-1-${at.millisecondsSinceEpoch}.jpg');
    expect(trainingPhotoEnd(p), 'e-1');
    expect(trainingPhotoEnd('nope'), isNull);
  });

  for (final (name, make) in [
    ('memory', () async => MemoryTrainingStore() as TrainingStore),
    ('drift', () async => DriftTrainingStore.open(NativeDatabase.memory())),
  ]) {
    group('$name store', () {
      late ManualClock clock;
      late FakeTrainingServer server;
      late FakePhotos photos;
      late TrainingStore store;
      late TrainingDiary diary;
      var n = 0;

      setUp(() async {
        n = 0;
        clock = ManualClock(DateTime.utc(2026, 12, 14, 5));
        server = FakeTrainingServer(clock);
        photos = FakePhotos();
        store = await make();
        diary = TrainingDiary(
          ownerId: owner,
          store: store,
          channel: TrainingChannel(
            ownerId: owner,
            store: store,
            transport: server,
            clock: clock,
          ),
          autoSync: false,
          clock: clock,
          newId: () => 'id-${(++n).toString().padLeft(3, '0')}',
          photos: photos,
        );
      });
      tearDown(() async {
        await diary.close();
        await store.close();
      });

      test('a photo waits on the phone offline and goes when online', () async {
        final id = await diary.startSession(
          first: BlockSetup.forTarget('jamby'),
        );
        final block = (await diary.session(id))!.current!.id;
        final jpeg = Uint8List.fromList([1, 2, 3]);
        final e1 = await diary.addEnd(block, hits: 3, photo: jpeg);
        final path = (await diary.session(id))!.current!.ends.single.photo!;
        expect(path, startsWith('$owner/$e1-'));
        expect(await diary.endPhoto(path), jpeg);
        expect(await diary.pendingPhotos(), 1);

        server.offline = true;
        photos.offline = true;
        await diary.sync();
        expect(await diary.pendingPhotos(), 1);
        expect(photos.files, isEmpty);

        server.offline = false;
        photos.offline = false;
        clock.advance(const Duration(minutes: 5));
        await diary.sync();
        expect(await diary.pendingPhotos(), 0);
        expect(photos.files[path], jpeg);
        // Read back from the server (cache) once the phone copy is gone.
        expect(await diary.endPhoto(path), jpeg);
      });

      test('a retake replaces the photo; the server asks to purge', () async {
        final id = await diary.startSession(
          first: BlockSetup.forTarget('jamby'),
        );
        final block = (await diary.session(id))!.current!.id;
        final e1 = await diary.addEnd(block, hits: 3);
        await diary.setEndPhoto(e1, Uint8List.fromList([1]));
        final first = (await diary.session(id))!.current!.ends.single.photo!;
        clock.advance(const Duration(seconds: 5));
        await diary.setEndPhoto(e1, Uint8List.fromList([2]));
        final second = (await diary.session(id))!.current!.ends.single.photo!;
        expect(second, isNot(first));
        // The first never left the phone: only the second goes.
        expect(await diary.pendingPhotos(), 1);
        await diary.sync();
        expect(photos.files.keys, [second]);

        photos.purge.add(second);
        await diary.removeEndPhoto(e1);
        expect((await diary.session(id))!.current!.ends.single.photo, isNull);
        await diary.sync();
        expect(photos.files, isEmpty);
        expect(photos.purge, isEmpty);
      });

      test(
        'a deleted end drops its waiting photo; too big is refused',
        () async {
          final id = await diary.startSession(
            first: BlockSetup.forTarget('jamby'),
          );
          final block = (await diary.session(id))!.current!.id;
          final e1 = await diary.addEnd(
            block,
            hits: 3,
            photo: Uint8List.fromList([9]),
          );
          await diary.deleteEnd(e1);
          await diary.sync();
          expect(photos.uploads, 0);
          expect(await diary.pendingPhotos(), 0);
          final e2 = await diary.addEnd(block, hits: 1);
          expect(
            () => diary.setEndPhoto(e2, Uint8List(trainingPhotoMaxBytes + 1)),
            throwsArgumentError,
          );
        },
      );
    });
  }
}
