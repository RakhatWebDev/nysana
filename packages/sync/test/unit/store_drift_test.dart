import 'dart:io';

import 'package:drift/native.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/store_contract.dart';

void main() {
  group('memory database', () {
    storeContract(() => DriftStore.open(NativeDatabase.memory()));
  });

  group('file database', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('sync'));
    tearDown(() => dir.delete(recursive: true));

    storeContract(
      () => DriftStore.open(NativeDatabase(File('${dir.path}/sync.db'))),
      reopen: (old) async {
        await old.close();
        return DriftStore.open(NativeDatabase(File('${dir.path}/sync.db')));
      },
    );
  });
}
