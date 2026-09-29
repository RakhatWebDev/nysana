sealed class ScoreValue {
  const ScoreValue();
  int get total;
  Map<String, Object?> toJson();
}

/// Постреловой ввод; null — стрела ещё не выпущена (частичный подход).
final class ArrowsValue extends ScoreValue {
  final List<int?> arrows;
  const ArrowsValue(this.arrows);

  @override
  int get total {
    var t = 0;
    for (final a in arrows) {
      if (a != null) t += a;
    }
    return t;
  }

  @override
  Map<String, Object?> toJson() => {'kind': 'arrows', 'arrows': arrows};
}

/// Ввод итогом подхода (input: end_total).
final class TotalValue extends ScoreValue {
  @override
  final int total;
  const TotalValue(this.total);

  @override
  Map<String, Object?> toJson() => {'kind': 'total', 'total': total};
}

ScoreValue parseValue(Map<String, Object?> j) => j['kind'] == 'arrows'
    ? ArrowsValue((j['arrows'] as List).cast<int?>())
    : TotalValue(j['total'] as int);

bool sameValue(ScoreValue a, ScoreValue b) {
  if (a is ArrowsValue && b is ArrowsValue) {
    if (a.arrows.length != b.arrows.length) return false;
    for (var i = 0; i < a.arrows.length; i++) {
      if (a.arrows[i] != b.arrows[i]) return false;
    }
    return true;
  }
  return a.total == b.total;
}

/// Полон ли подход из [arrows] стрел.
bool isComplete(ScoreValue v, int arrows) => switch (v) {
  ArrowsValue(arrows: final a) => a.length == arrows && !a.contains(null),
  TotalValue() => true,
};

/// null — значение допустимо; иначе код причины (флаг invalid_value).
/// [input] — режим ввода параметров (`per_arrow` | `end_total`): значение
/// другой формы — `input_mode_mismatch` (итог вместо стрел потерял бы
/// тай-брейки по стрелам). `null` — форма не проверяется (фазы
/// перестрелки: там ввод всегда постреловой).
String? checkValue(
  ScoreValue v, {
  required int arrows,
  required List<int> allowed,
  String? input,
}) {
  if (input == 'per_arrow' && v is! ArrowsValue) return 'input_mode_mismatch';
  if (input == 'end_total' && v is! TotalValue) return 'input_mode_mismatch';
  switch (v) {
    case ArrowsValue(arrows: final a):
      if (a.length > arrows) return 'too_many_arrows';
      for (final x in a) {
        if (x != null && !allowed.contains(x)) return 'arrow_value_not_allowed';
      }
    case TotalValue(total: final t):
      if (t > arrows * allowed.last) return 'total_out_of_range';
  }
  return null;
}
