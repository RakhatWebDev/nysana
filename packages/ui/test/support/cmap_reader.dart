import 'dart:typed_data';

/// A minimal reader of the OpenType `cmap` table: just enough to answer
/// "does this font have a glyph for this code point?".
///
/// Reads the Unicode subtables (platform 0, or platform 3 with encoding 1
/// or 10) in formats 4 and 12. Other formats are ignored.
class CmapReader {
  CmapReader._(this._bytes, this._subtables);

  /// Parses [bytes] of a TrueType/OpenType font. Throws [FormatException]
  /// if the font has no `cmap` table or no readable Unicode subtable.
  factory CmapReader.parse(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final numTables = data.getUint16(4);
    int? cmapOffset;
    for (var i = 0; i < numTables; i++) {
      final record = 12 + i * 16;
      final tag = String.fromCharCodes(bytes.sublist(record, record + 4));
      if (tag == 'cmap') cmapOffset = data.getUint32(record + 8);
    }
    if (cmapOffset == null) {
      throw const FormatException('font has no cmap table');
    }
    final subtables = <_Subtable>[];
    final encodings = data.getUint16(cmapOffset + 2);
    for (var i = 0; i < encodings; i++) {
      final record = cmapOffset + 4 + i * 8;
      final platform = data.getUint16(record);
      final encoding = data.getUint16(record + 2);
      final unicode =
          platform == 0 || (platform == 3 && (encoding == 1 || encoding == 10));
      if (!unicode) continue;
      final offset = cmapOffset + data.getUint32(record + 4);
      final format = data.getUint16(offset);
      if (format == 4 || format == 12) subtables.add(_Subtable(format, offset));
    }
    if (subtables.isEmpty) {
      throw const FormatException('no Unicode cmap subtable in format 4/12');
    }
    return CmapReader._(data, subtables);
  }

  final ByteData _bytes;
  final List<_Subtable> _subtables;

  /// The formats of the subtables that were read, e.g. `{4, 12}`.
  Set<int> get formats => {for (final s in _subtables) s.format};

  /// Glyph id for [codePoint], or 0 (`.notdef`) if no subtable maps it.
  int glyphFor(int codePoint) {
    for (final s in _subtables) {
      final glyph = s.format == 4
          ? _format4(s.offset, codePoint)
          : _format12(s.offset, codePoint);
      if (glyph != 0) return glyph;
    }
    return 0;
  }

  /// Whether the font maps [codePoint] to a real glyph.
  bool maps(int codePoint) => glyphFor(codePoint) != 0;

  int _format4(int offset, int codePoint) {
    if (codePoint > 0xFFFF) return 0;
    final segCount = _bytes.getUint16(offset + 6) ~/ 2;
    final endCodes = offset + 14;
    final startCodes = endCodes + segCount * 2 + 2;
    final idDeltas = startCodes + segCount * 2;
    final idRangeOffsets = idDeltas + segCount * 2;
    for (var i = 0; i < segCount; i++) {
      if (_bytes.getUint16(endCodes + i * 2) < codePoint) continue;
      final start = _bytes.getUint16(startCodes + i * 2);
      if (start > codePoint) return 0;
      final delta = _bytes.getInt16(idDeltas + i * 2);
      final rangeOffsetAt = idRangeOffsets + i * 2;
      final rangeOffset = _bytes.getUint16(rangeOffsetAt);
      if (rangeOffset == 0) return (codePoint + delta) & 0xFFFF;
      final glyphAt = rangeOffsetAt + rangeOffset + (codePoint - start) * 2;
      final glyph = _bytes.getUint16(glyphAt);
      return glyph == 0 ? 0 : (glyph + delta) & 0xFFFF;
    }
    return 0;
  }

  int _format12(int offset, int codePoint) {
    final groups = _bytes.getUint32(offset + 12);
    for (var i = 0; i < groups; i++) {
      final group = offset + 16 + i * 12;
      final start = _bytes.getUint32(group);
      final end = _bytes.getUint32(group + 4);
      if (codePoint >= start && codePoint <= end) {
        return _bytes.getUint32(group + 8) + (codePoint - start);
      }
    }
    return 0;
  }
}

class _Subtable {
  const _Subtable(this.format, this.offset);
  final int format;
  final int offset;
}
