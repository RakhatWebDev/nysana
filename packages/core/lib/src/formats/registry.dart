import '../util/canonical_json.dart';
import 'discipline_params.dart';
import 'param_error.dart';
import 'team_params.dart';

ParamsResult<T> _parse<T>(
  Object? json,
  List<String> Function(Object?) schema,
  T Function(Map<String, Object?>, List<ParamError>) build,
) {
  final schemaErrors = schema(json);
  if (schemaErrors.isNotEmpty) {
    return ParamsInvalid([
      for (final s in schemaErrors) ParamError.fromSchema(s),
    ]);
  }
  final out = <ParamError>[];
  final value = build(json! as Map<String, Object?>, out);
  return out.isEmpty ? ParamsOk(value) : ParamsInvalid(out);
}

/// Основная проверка параметров дисциплины (§4.4): схема, затем смысл.
ParamsResult<DisciplineParams> parseDisciplineParams(Object? json) {
  // match.sets@1 в сетке — функция после v1 (нет правил перестрелки для
  // сетов): настоящая конфигурация сетов получила бы ошибку схемы раньше
  // понятного `not_enabled_in_v1`. Отвечаем им сразу. В лиге
  // (league.round_robin@1) match.sets@1 — её собственный формат матча.
  final sets = _matchSetsPaths(json);
  if (sets.isNotEmpty) {
    return ParamsInvalid([
      for (final path in sets)
        ParamError(path, 'not_enabled_in_v1', 'match.sets is after v1'),
    ]);
  }
  return _parse(json, disciplineSpec.validate, DisciplineParams.parse);
}

List<String> _matchSetsPaths(Object? json) {
  if (json is! Map) return const [];
  final stages = json['stages'];
  if (stages is! List) return const [];
  return [
    for (var i = 0; i < stages.length; i++)
      if (stages[i] case {
        'format': 'bracket.single_elimination@1',
        'params': {'match': {'format': 'match.sets@1'}},
      })
        '\$.stages[$i].params.match.format',
  ];
}

ParamsResult<TeamStandingParams> parseTeamStandingParams(Object? json) =>
    _parse(json, teamStandingSpec.validate, TeamStandingParams.parse);

/// Значение для `params_validated_hash` (§3.3).
String paramsHash(Object? json) => digestOf(json);

/// Страховочные схемы для pg_jsonschema (§4.4).
Map<String, Object?> exportParamSchemas() => {
  'discipline@1': disciplineSpec.toJsonSchema(),
  'aggregate.team_standing@1': teamStandingSpec.toJsonSchema(),
};
