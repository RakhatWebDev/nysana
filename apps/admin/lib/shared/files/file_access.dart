import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'browser_files.dart' as browser;

/// A file the operator picked.
typedef PickedFile = ({String name, Uint8List bytes});

/// Picking and saving files; tests override [fileAccessProvider].
abstract interface class FileAccess {
  /// The browser's file dialog for [accept] (`.xlsx,.csv`); null when
  /// nothing was picked.
  Future<PickedFile?> pick({required String accept});

  /// A download named [name].
  void save(String name, Uint8List bytes, {required String mimeType});
}

final class BrowserFileAccess implements FileAccess {
  const BrowserFileAccess();

  @override
  Future<PickedFile?> pick({required String accept}) =>
      browser.pickFile(accept: accept);

  @override
  void save(String name, Uint8List bytes, {required String mimeType}) =>
      browser.saveFile(name, bytes, mimeType: mimeType);
}

final fileAccessProvider = Provider<FileAccess>(
  (ref) => const BrowserFileAccess(),
  name: 'fileAccessProvider',
);
