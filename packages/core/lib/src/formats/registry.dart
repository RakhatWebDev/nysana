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
ParamsResult<DisciplineParams> parseDisciplineParams(Object? json) =>
    _parse(json, disciplineSpec.validate, DisciplineParams.parse);

ParamsResult<TeamStandingParams> parseTeamStandingParams(Object? json) =>
    _parse(json, teamStandingSpec.validate, TeamStandingParams.parse);

/// Значение для `params_validated_hash` (§3.3).
String paramsHash(Object? json) => digestOf(json);

/// Страховочные схемы для pg_jsonschema (§4.4).
Map<String, Object?> exportParamSchemas() => {
  'discipline@1': disciplineSpec.toJsonSchema(),
  'aggregate.team_standing@1': teamStandingSpec.toJsonSchema(),
};
