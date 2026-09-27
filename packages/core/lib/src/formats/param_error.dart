final class ParamError {
  final String path;

  /// schema | semantic | not_enabled_in_v1
  final String code;
  final String message;
  const ParamError(this.path, this.code, this.message);

  /// Из строки ошибки FieldSpec вида "$.a.b: message". Делит по
  /// последнему `': '`: ключ объекта может его содержать, а сообщения
  /// FieldSpec — нет.
  factory ParamError.fromSchema(String s) {
    final i = s.lastIndexOf(': ');
    return ParamError(s.substring(0, i), 'schema', s.substring(i + 2));
  }

  @override
  String toString() => '$code@$path: $message';
}

sealed class ParamsResult<T> {
  const ParamsResult();
}

final class ParamsOk<T> extends ParamsResult<T> {
  final T value;
  const ParamsOk(this.value);
}

final class ParamsInvalid<T> extends ParamsResult<T> {
  final List<ParamError> errors;
  const ParamsInvalid(this.errors);
}

/// Значения стрел должны строго возрастать (и тем самым быть уникальны).
void checkArrowValues(List<int> values, String path, List<ParamError> out) {
  for (var i = 1; i < values.length; i++) {
    if (values[i] <= values[i - 1]) {
      out.add(
        ParamError(
          path,
          'semantic',
          'arrow_values must be strictly increasing',
        ),
      );
      return;
    }
  }
}
