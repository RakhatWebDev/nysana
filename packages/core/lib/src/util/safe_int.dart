/// Наибольшее целое, точно представимое и на VM, и в JS (2^53 - 1).
const int maxSafeInt = 9007199254740991;

/// Возвращает [v]; падает ([StateError]), если значение вышло за 2^53
/// (§4.5) — и в отладке, и в релизе: на JS такое число уже неточно, и VM с
/// JS разошлись бы в итогах молча.
int checkedInt(int v) {
  if (v > maxSafeInt || v < -maxSafeInt) {
    throw StateError('integer $v exceeds 2^53');
  }
  return v;
}

/// JSON, прочитанный декодером (`jsonDecode`, jsonb драйвера БД), в той же
/// форме на VM и в JS: целочисленный `double` (`1.0` — на VM это `double`,
/// в JS — `int`) становится `int`; map — `Map<String, Object?>`; вложенные
/// списки и map копируются целиком. Нецелые числа остаются как есть —
/// отвергнет проверка схемы.
Object? normalizeJson(Object? value) => switch (value) {
  // determinism: JSON decoder boundary (1.0 is an int on JS)
  final double d when d == d.truncateToDouble() && d.abs() <= maxSafeInt =>
    d.toInt(),
  final List<Object?> l => [for (final x in l) normalizeJson(x)],
  final Map<Object?, Object?> m => <String, Object?>{
    for (final e in m.entries) e.key.toString(): normalizeJson(e.value),
  },
  _ => value,
};
