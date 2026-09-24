import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'stable_sort.dart';

/// Канонический JSON: ключи отсортированы по кодовым единицам UTF-16,
/// без пробелов. Одинаков на VM и JS — на нём строятся дайджесты
/// детерминизма (§4.5, §8.1).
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
      out.write(i.toString());
    case final String s:
      out.write(jsonEncode(s));
    case final List<Object?> l:
      out.write('[');
      for (int i = 0; i < l.length; i++) {
        if (i > 0) out.write(',');
        _write(l[i], out);
      }
      out.write(']');
    case final Map<String, Object?> m:
      final keys = stableSorted(m.keys, (a, b) => a.compareTo(b));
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
