import '../schema/field_spec.dart';
import 'param_error.dart';

const ObjectSpec teamStandingSpec = ObjectSpec(
  required: {
    'group_by': EnumSpec(['delegation', 'country']),
    'mode': EnumSpec(['medals', 'points_by_place', 'qualification_total']),
  },
  optional: {
    'points': ListSpec(
      IntSpec(min: 0, max: 10000),
      minItems: 1,
      maxItems: 1024,
    ),
    'best_n': IntSpec(min: 1, max: 100),
    'tiebreak': EnumSpec(['best_member']),
  },
);

/// aggregate.team_standing@1. `medals` — зачёт по золоту/серебру/бронзе
/// (так считал старый TV-экран); `points_by_place` — очки по таблице мест;
/// `qualification_total` — очко участника = его сумма в квалификации
/// программы (ALTYN ORDA, ответ владельца 5). В режимах с очками команда
/// получает сумму [bestN] лучших участников в каждой программе.
final class TeamStandingParams {
  final String groupBy;
  final String mode;
  final List<int>? points;
  final int? bestN;

  /// `best_member` — при равной сумме выше команда с лучшим очком участника,
  /// затем со следующим и т. д.; `null` — равная сумма даёт общее место.
  final String? tiebreak;
  const TeamStandingParams({
    required this.groupBy,
    required this.mode,
    this.points,
    this.bestN,
    this.tiebreak,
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
    if (mode == 'qualification_total' && points != null) {
      out.add(
        const ParamError(
          r'$.points',
          'semantic',
          'qualification_total mode does not take points',
        ),
      );
    }
    if (mode == 'medals' && j.containsKey('tiebreak')) {
      out.add(
        const ParamError(
          r'$.tiebreak',
          'semantic',
          'medals mode does not take tiebreak',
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
      tiebreak: j['tiebreak'] as String?,
    );
  }
}
