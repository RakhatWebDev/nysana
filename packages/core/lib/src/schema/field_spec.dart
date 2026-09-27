import '../util/stable_sort.dart';

/// Описание поля JSON. Одно описание даёт и проверку в Dart (основная,
/// §4.4), и JSON Schema для страховки в Postgres через pg_jsonschema.
sealed class FieldSpec {
  const FieldSpec();

  List<String> validate(Object? value) {
    final errors = <String>[];
    check(value, r'$', errors);
    return errors;
  }

  void check(Object? value, String path, List<String> errors);

  Map<String, Object?> toJsonSchema();
}

final class IntSpec extends FieldSpec {
  final int min;
  final int max;
  const IntSpec({required this.min, required this.max});

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value is! int) {
      errors.add('$path: must be an integer');
      return;
    }
    if (value < min) errors.add('$path: must be >= $min');
    if (value > max) errors.add('$path: must be <= $max');
  }

  @override
  Map<String, Object?> toJsonSchema() => {
    'type': 'integer',
    'minimum': min,
    'maximum': max,
  };
}

final class StringSpec extends FieldSpec {
  final int minLength;
  final int maxLength;
  final String? pattern;
  const StringSpec({this.minLength = 1, this.maxLength = 200, this.pattern});

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value is! String) {
      errors.add('$path: must be a string');
      return;
    }
    // Длина в кодовых точках, как у JSON Schema (pg_jsonschema), а не в
    // единицах UTF-16: символ вне BMP — один, а не два.
    final length = value.runes.length;
    if (length < minLength) errors.add('$path: too short');
    if (length > maxLength) errors.add('$path: too long');
    final p = pattern;
    if (p != null && !(_patterns[p] ??= RegExp(p)).hasMatch(value)) {
      errors.add('$path: does not match pattern');
    }
  }

  /// Скомпилированные шаблоны: `StringSpec` — `const`, поля-кеша у него нет.
  static final Map<String, RegExp> _patterns = {};

  @override
  Map<String, Object?> toJsonSchema() => {
    'type': 'string',
    'minLength': minLength,
    'maxLength': maxLength,
    if (pattern != null) 'pattern': pattern,
  };
}

const StringSpec uuidSpec = StringSpec(
  minLength: 36,
  maxLength: 36,
  pattern: r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

const StringSpec reasonCodeSpec = StringSpec(
  maxLength: 64,
  pattern: r'^[a-z0-9_]{1,64}$',
);

final class BoolSpec extends FieldSpec {
  const BoolSpec();

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value is! bool) errors.add('$path: must be a boolean');
  }

  @override
  Map<String, Object?> toJsonSchema() => {'type': 'boolean'};
}

final class EnumSpec extends FieldSpec {
  final List<String> values;
  const EnumSpec(this.values);

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value is! String || !values.contains(value)) {
      errors.add('$path: must be one of [${values.join(', ')}]');
    }
  }

  @override
  Map<String, Object?> toJsonSchema() => {'type': 'string', 'enum': values};
}

final class ListSpec extends FieldSpec {
  final FieldSpec item;
  final int minItems;
  final int maxItems;
  const ListSpec(this.item, {this.minItems = 0, this.maxItems = 1000});

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value is! List<Object?>) {
      errors.add('$path: must be a list');
      return;
    }
    if (value.length < minItems) errors.add('$path: at least $minItems items');
    if (value.length > maxItems) errors.add('$path: at most $maxItems items');
    for (var i = 0; i < value.length; i++) {
      item.check(value[i], '$path[$i]', errors);
    }
  }

  @override
  Map<String, Object?> toJsonSchema() => {
    'type': 'array',
    'items': item.toJsonSchema(),
    'minItems': minItems,
    'maxItems': maxItems,
  };
}

final class NullableSpec extends FieldSpec {
  final FieldSpec inner;
  const NullableSpec(this.inner);

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value == null) return;
    inner.check(value, path, errors);
  }

  /// `NullableSpec(NullableSpec(x))` — то же, что `NullableSpec(x)`: иначе
  /// `null` подошёл бы обеим ветвям `oneOf`, и схема отвергла бы то, что
  /// принимает проверка в Dart.
  @override
  Map<String, Object?> toJsonSchema() {
    final i = inner;
    if (i is NullableSpec) return i.toJsonSchema();
    return {
      'oneOf': [
        {'type': 'null'},
        i.toJsonSchema(),
      ],
    };
  }
}

/// JSON-объект с ключами-строками как `Map<String, Object?>` — в том числе
/// map другого статического типа (не из `jsonDecode`) со строковыми ключами.
/// `null` — не объект или есть нестроковый ключ (ошибка уже добавлена).
Map<String, Object?>? _asObject(
  Object? value,
  String path,
  List<String> errors,
) {
  if (value is Map<String, Object?>) return value;
  if (value is! Map) {
    errors.add('$path: must be an object');
    return null;
  }
  if (value.keys.any((k) => k is! String)) {
    errors.add('$path: object keys must be strings');
    return null;
  }
  return value.cast<String, Object?>();
}

final class ObjectSpec extends FieldSpec {
  final Map<String, FieldSpec> required;
  final Map<String, FieldSpec> optional;
  const ObjectSpec({this.required = const {}, this.optional = const {}});

  @override
  void check(Object? value, String path, List<String> errors) {
    final object = _asObject(value, path, errors);
    if (object == null) return;
    _checkObject(object, path, errors);
  }

  void _checkObject(
    Map<String, Object?> value,
    String path,
    List<String> errors,
  ) {
    for (final key in required.keys) {
      if (!value.containsKey(key)) {
        errors.add('$path.$key: required');
      } else {
        required[key]!.check(value[key], '$path.$key', errors);
      }
    }
    for (final key in optional.keys) {
      if (value.containsKey(key)) {
        optional[key]!.check(value[key], '$path.$key', errors);
      }
    }
    for (final key in value.keys) {
      if (!required.containsKey(key) && !optional.containsKey(key)) {
        errors.add('$path.$key: unexpected field');
      }
    }
  }

  @override
  Map<String, Object?> toJsonSchema() => _objectSchema(required, optional);
}

Map<String, Object?> _objectSchema(
  Map<String, FieldSpec> required,
  Map<String, FieldSpec> optional, {
  Map<String, Object?> extraProperties = const {},
  List<String> extraRequired = const [],
}) {
  final properties = <String, Object?>{
    for (final e in required.entries) e.key: e.value.toJsonSchema(),
    for (final e in optional.entries) e.key: e.value.toJsonSchema(),
    ...extraProperties,
  };
  return {
    'type': 'object',
    'additionalProperties': false,
    'properties': properties,
    'required': stableSorted([
      ...required.keys,
      ...extraRequired,
    ], (a, b) => a.compareTo(b)),
  };
}

/// Объект с полем-дискриминатором: вариант выбирается по значению
/// [discriminator], остальные поля проверяются по [variants].
final class UnionSpec extends FieldSpec {
  final String discriminator;
  final Map<String, ObjectSpec> variants;
  const UnionSpec(this.discriminator, this.variants);

  @override
  void check(Object? value, String path, List<String> errors) {
    final object = _asObject(value, path, errors);
    if (object == null) return;
    final tag = object[discriminator];
    final variant = tag is String ? variants[tag] : null;
    if (variant == null) {
      errors.add(
        '$path.$discriminator: must be one of [${variants.keys.join(', ')}]',
      );
      return;
    }
    // Вариант не описывает дискриминатор сам: в схеме его значение задаёт
    // `const`, и повтор в варианте разошёлся бы с этой проверкой.
    if (variant.required.containsKey(discriminator) ||
        variant.optional.containsKey(discriminator)) {
      throw StateError(
        'UnionSpec variant "$tag" redeclares discriminator "$discriminator"',
      );
    }
    final rest = Map<String, Object?>.of(object)..remove(discriminator);
    variant._checkObject(rest, path, errors);
  }

  @override
  Map<String, Object?> toJsonSchema() => {
    'oneOf': [
      for (final e in variants.entries)
        _objectSchema(
          e.value.required,
          e.value.optional,
          extraProperties: {
            discriminator: {'const': e.key},
          },
          extraRequired: [discriminator],
        ),
    ],
  };
}
