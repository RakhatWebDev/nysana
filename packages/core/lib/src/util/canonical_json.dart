import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'safe_int.dart';
import 'stable_sort.dart';

/// Канонический JSON: ключи отсортированы по кодовым единицам UTF-16,
/// без пробелов. Одинаков на VM и JS — на нём строятся дайджесты
/// детерминизма (§4.5, §8.1). Целые — только в пределах 2^53; целочисленный
/// `double` пишется как целое (в JS он и есть `int`), нецелый — ошибка.
String canonicalJson(Object? value) {
  final out = StringBuffer();
  _write(value, out);
  return out.toString();
}

/// hex SHA-256 от UTF-8 канонического JSON.
String digestOf(Object? value) =>
    sha256.convert(utf8.encode(canonicalJson(value))).toString();

void _write(Object? v, StringBuffer out) {
  switch (v) {
    case null:
      out.write('null');
    case final bool b:
      out.write(b ? 'true' : 'false');
    case final int i:
      out.write(checkedInt(i).toString());
    // determinism: JSON decoder boundary (1.0 is an int on JS)
    case final double d when d == d.truncateToDouble():
      out.write(checkedInt(d.toInt()).toString());
    case final String s:
      out.write(jsonEncode(s));
    case final List<Object?> l:
      out.write('[');
      for (int i = 0; i < l.length; i++) {
        if (i > 0) out.write(',');
        _write(l[i], out);
      }
      out.write(']');
    case final Map<Object?, Object?> m when m.keys.every((k) => k is String):
      final keys = stableSorted(
        m.keys.cast<String>(),
        (a, b) => a.compareTo(b),
      );
      out.write('{');
      for (int i = 0; i < keys.length; i++) {
        if (i > 0) out.write(',');
        out.write(jsonEncode(keys[i]));
        out.write(':');
        _write(m[keys[i]], out);
      }
      out.write('}');
    default:
      throw ArgumentError.value(v, 'value', 'not canonical-JSON compatible');
  }
}
