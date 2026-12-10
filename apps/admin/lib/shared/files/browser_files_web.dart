import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// A file the operator picked.
typedef PickedFile = ({String name, Uint8List bytes});

/// Opens the browser's file dialog for [accept] (`.xlsx,.csv`); null when
/// nothing was picked.
Future<PickedFile?> pickFile({required String accept}) {
  final done = Completer<PickedFile?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept;
  input.onchange = (web.Event _) {
    final file = input.files?.item(0);
    if (file == null) {
      done.complete(null);
      return;
    }
    file.arrayBuffer().toDart.then(
      (buffer) =>
          done.complete((name: file.name, bytes: buffer.toDart.asUint8List())),
      onError: (Object e) => done.complete(null),
    );
  }.toJS;
  input.oncancel = (web.Event _) {
    if (!done.isCompleted) done.complete(null);
  }.toJS;
  input.click();
  return done.future;
}

/// Hands [bytes] to the browser as a download named [name].
void saveFile(String name, Uint8List bytes, {required String mimeType}) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  web.HTMLAnchorElement()
    ..href = url
    ..download = name
    ..click();
  Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
}
