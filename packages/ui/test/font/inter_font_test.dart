import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../support/cmap_reader.dart';

/// Static faces only: a variable font defaults to wght 200 and some
/// platforms then draw every weight thin, ignoring FontWeight.
const _faces = {'Regular': 400, 'Medium': 500, 'SemiBold': 600, 'Bold': 700};

/// The 18 Kazakh letters outside the Russian alphabet (spec §1: kk names).
const kazakhLetters = {
  0x04D8: 'Ә', 0x04D9: 'ә', 0x0492: 'Ғ', 0x0493: 'ғ', //
  0x049A: 'Қ', 0x049B: 'қ', 0x04A2: 'Ң', 0x04A3: 'ң', //
  0x04E8: 'Ө', 0x04E9: 'ө', 0x04B0: 'Ұ', 0x04B1: 'ұ', //
  0x04AE: 'Ү', 0x04AF: 'ү', 0x04BA: 'Һ', 0x04BB: 'һ', //
  0x0406: 'І', 0x0456: 'і', //
};

String _path(String face) => 'fonts/inter/Inter-$face.ttf';

void main() {
  group('Inter is bundled as static TrueType faces', () {
    final pubspec = File(
      'pubspec.yaml',
    ).readAsStringSync().replaceAll('\r\n', '\n');

    test('the OFL licence ships next to the fonts', () {
      final ofl = File('fonts/inter/OFL.txt');
      expect(ofl.existsSync(), isTrue);
      expect(ofl.readAsStringSync(), contains('SIL Open Font License'));
    });

    test('no variable font is bundled', () {
      final names = Directory('fonts/inter')
          .listSync()
          .map((e) => e.uri.pathSegments.last)
          .where((n) => n.endsWith('.ttf'))
          .toSet();
      expect(names, {for (final f in _faces.keys) 'Inter-$f.ttf'});
    });

    test('pubspec declares the family Inter', () {
      expect(
        pubspec,
        contains(RegExp(r'^\s+- family: Inter$', multiLine: true)),
      );
    });

    for (final MapEntry(key: face, value: weight) in _faces.entries) {
      test('$face exists, is TrueType and is declared as weight $weight', () {
        final file = File(_path(face));
        expect(file.existsSync(), isTrue, reason: _path(face));
        final head = file.openSync();
        final magic = head.readSync(4);
        head.closeSync();
        // 00 01 00 00 is TrueType; an HTML page saved as .ttf fails here.
        expect(magic, [0, 1, 0, 0], reason: '${_path(face)} is not TrueType');
        final declared = RegExp(
          '- asset: ${RegExp.escape(_path(face))}\\n\\s+weight: $weight\\n',
        );
        expect(pubspec, contains(declared), reason: 'weight of $face');
      });

      test('$face maps all 18 Kazakh letters', () {
        final cmap = CmapReader.parse(File(_path(face)).readAsBytesSync());
        final missing = [
          for (final MapEntry(key: cp, value: letter) in kazakhLetters.entries)
            if (!cmap.maps(cp))
              'U+${cp.toRadixString(16).toUpperCase().padLeft(4, '0')} $letter',
        ];
        expect(missing, isEmpty);
        // Not vacuous: the reader does say "no" for scripts Inter lacks.
        expect(cmap.maps(0x4E00), isFalse, reason: 'CJK 一 is not in Inter');
        expect(cmap.maps(0x0E01), isFalse, reason: 'Thai ก is not in Inter');
        expect(cmap.maps(0x0041), isTrue);
      });
    }
  });

  group('CmapReader on synthetic fonts', () {
    test('format 4: delta segments, range-offset segments, misses', () {
      final cmap = CmapReader.parse(_font(encoding: 1, subtable: _format4()));
      expect(cmap.formats, {4});
      expect(cmap.glyphFor(0x41), 3);
      expect(cmap.glyphFor(0x42), 4);
      expect(cmap.glyphFor(0x0492), 9);
      expect(cmap.maps(0x0493), isFalse, reason: 'glyphIdArray holds 0');
      expect(cmap.maps(0x43), isFalse, reason: 'between segments');
      expect(cmap.maps(0x1F600), isFalse, reason: 'outside the BMP');
    });

    test('format 12: groups and misses', () {
      final cmap = CmapReader.parse(_font(encoding: 10, subtable: _format12()));
      expect(cmap.formats, {12});
      expect(cmap.glyphFor(0x04D8), 7);
      expect(cmap.glyphFor(0x04D9), 8);
      expect(cmap.glyphFor(0x1F600), 20);
      expect(cmap.maps(0x04DA), isFalse);
    });

    test('a font without cmap is rejected', () {
      final bytes = _font(encoding: 1, subtable: _format4(), tag: 'glyf');
      expect(() => CmapReader.parse(bytes), throwsFormatException);
    });
  });
}

/// A font with one table (`cmap` unless [tag] says otherwise) holding one
/// platform-3 subtable with the given [encoding].
Uint8List _font({
  required int encoding,
  required Uint8List subtable,
  String tag = 'cmap',
}) {
  const tableOffset = 12 + 16;
  final cmap = ByteData(12 + subtable.length)
    ..setUint16(0, 0) // version
    ..setUint16(2, 1) // numTables
    ..setUint16(4, 3) // platform: Windows
    ..setUint16(6, encoding)
    ..setUint32(8, 12); // subtable offset from the cmap start
  final cmapBytes = cmap.buffer.asUint8List()..setAll(12, subtable);
  final font = ByteData(tableOffset + cmapBytes.length)
    ..setUint32(0, 0x00010000)
    ..setUint16(4, 1); // numTables
  final bytes = font.buffer.asUint8List()..setAll(12, tag.codeUnits);
  font
    ..setUint32(12 + 8, tableOffset)
    ..setUint32(12 + 12, cmapBytes.length);
  return bytes..setAll(tableOffset, cmapBytes);
}

/// Segments: A–B by delta (glyphs 3, 4); Ғ–ғ through glyphIdArray [9, 0];
/// the mandatory 0xFFFF terminator.
Uint8List _format4() {
  final d = ByteData(44)
    ..setUint16(0, 4) // format
    ..setUint16(2, 44) // length
    ..setUint16(6, 6) // segCountX2
    ..setUint16(14, 0x0042) // endCode[0]
    ..setUint16(16, 0x0493) // endCode[1]
    ..setUint16(18, 0xFFFF) // endCode[2]
    ..setUint16(22, 0x0041) // startCode[0]
    ..setUint16(24, 0x0492) // startCode[1]
    ..setUint16(26, 0xFFFF) // startCode[2]
    ..setInt16(28, 3 - 0x41) // idDelta[0]
    ..setInt16(30, 0) // idDelta[1]
    ..setInt16(32, 1) // idDelta[2]
    ..setUint16(36, 4) // idRangeOffset[1]: from 36 to glyphIdArray at 40
    ..setUint16(40, 9) // glyphIdArray[0]
    ..setUint16(42, 0); // glyphIdArray[1]
  return d.buffer.asUint8List();
}

Uint8List _format12() {
  final d = ByteData(16 + 2 * 12)
    ..setUint16(0, 12) // format
    ..setUint32(4, 16 + 2 * 12) // length
    ..setUint32(12, 2) // numGroups
    ..setUint32(16, 0x04D8)
    ..setUint32(20, 0x04D9)
    ..setUint32(24, 7)
    ..setUint32(28, 0x1F600)
    ..setUint32(32, 0x1F600)
    ..setUint32(36, 20);
  return d.buffer.asUint8List();
}
