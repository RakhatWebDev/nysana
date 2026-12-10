import 'dart:typed_data';

/// A file the operator picked.
typedef PickedFile = ({String name, Uint8List bytes});

/// Opens the browser's file dialog for [accept] (`.xlsx,.csv`); null when
/// nothing was picked.
Future<PickedFile?> pickFile({required String accept}) async => null;

/// Hands [bytes] to the browser as a download named [name].
void saveFile(String name, Uint8List bytes, {required String mimeType}) {}
