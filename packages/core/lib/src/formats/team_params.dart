import '../schema/field_spec.dart';
import 'param_error.dart';

const ObjectSpec teamStandingSpec = ObjectSpec(
  required: {
    'group_by': EnumSpec(['delegation', 'country']),
    'mode': EnumSpec(['medals', 'points_by_place']),
  },
  optional: {
    'points': ListSpec(
      IntSpec(min: 0, max: 10000),
      minItems: 1,
      maxItems: 1024,
    ),
    'best_n': IntSpec(min: 1, max: 100),
  },
);

/// aggregate.team_standing@1. `medals` — зачёт по золоту/серебру/бронзе
/// (так считал старый TV-экран); `points_by_place` — очки по таблице мест.
final class TeamStandingParams {
  final String groupBy;
  final String mode;
  final List<int>? points;
  final int? bestN;
  const TeamStandingParams({
    required this.groupBy,
    required this.mode,
    this.points,
    this.bestN,
  });

  static TeamStandingParams parse(
    Map<String, Object?> j,
    List<ParamError> out,
  ) {
    final mode = j['mode'] as String;
    final points = (j['points'] as List?)?.cast<int>();
    if (mode == 'points_by_place' && points == null) {
      out.add(
        const ParamError(
          r'$.points',
          'semantic',
          'points_by_place requires points',
        ),
      );
    }
    if (mode == 'medals' && points != null) {
      out.add(
        const ParamError(
          r'$.points',
          'semantic',
          'medals mode does not take points',
        ),
      );
    }
    if (mode == 'medals' && j.containsKey('best_n')) {
      out.add(
        const ParamError(
          r'$.best_n',
          'semantic',
          'medals mode does not take best_n',
        ),
      );
    }
    return TeamStandingParams(
      groupBy: j['group_by'] as String,
      mode: mode,
      points: points,
      bestN: j['best_n'] as int?,
    );
  }
}
