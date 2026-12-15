import '../schema/field_spec.dart';
import 'bracket_params.dart';
import 'league_params.dart';
import 'param_error.dart';
import 'qualification_params.dart';

const ObjectSpec disciplineSpec = ObjectSpec(
  required: {
    'stages': ListSpec(
      UnionSpec('format', {
        'qualification.ends@1': ObjectSpec(
          required: {'params': qualificationSpec},
          optional: {
            'advance': ObjectSpec(
              required: {
                'count_from': EnumSpec(['bracket_size']),
                'boundary_tie': EnumSpec(['resolve']),
              },
            ),
          },
        ),
        'bracket.single_elimination@1': ObjectSpec(
          required: {'params': bracketSpec},
        ),
        'league.round_robin@1': ObjectSpec(
          required: {'params': roundRobinSpec},
        ),
      }),
      minItems: 1,
      maxItems: 2,
    ),
  },
);

/// Конвейер этапов дисциплины (§4.1). v1: квалификация, опционально сетка;
/// либо один круговой этап лиги (T23, спец. §5.2) — тогда [qualification]
/// пуст, а [league] задан.
final class DisciplineParams {
  /// Квалификация; null — у лиги её нет.
  final QualificationParams? qualificationOrNull;
  final BracketParams? bracket;
  final RoundRobinParams? league;
  const DisciplineParams({
    QualificationParams? qualification,
    this.bracket,
    this.league,
  }) : qualificationOrNull = qualification;

  /// Квалификация дисциплины с квалификацией (все, кроме лиги).
  QualificationParams get qualification =>
      qualificationOrNull ??
      (throw StateError('league discipline has no qualification stage'));

  static DisciplineParams parse(Map<String, Object?> j, List<ParamError> out) {
    final stages = (j['stages'] as List).cast<Map<String, Object?>>();
    final first = stages.first;
    if (first['format'] == 'league.round_robin@1') {
      if (stages.length > 1) {
        out.add(
          const ParamError(
            r'$.stages',
            'semantic',
            'a league has exactly one stage',
          ),
        );
      }
      return DisciplineParams(
        league: RoundRobinParams.parse(
          first['params'] as Map<String, Object?>,
          r'$.stages[0].params',
          out,
        ),
      );
    }
    if (first['format'] != 'qualification.ends@1') {
      out.add(
        const ParamError(
          r'$.stages[0].format',
          'semantic',
          'first stage must be qualification',
        ),
      );
    }
    final second = stages.length > 1 ? stages[1] : null;
    if (second != null && second['format'] != 'bracket.single_elimination@1') {
      out.add(
        const ParamError(
          r'$.stages[1].format',
          'semantic',
          'second stage must be a bracket',
        ),
      );
    }
    final hasAdvance = first.containsKey('advance');
    if (second != null && !hasAdvance) {
      out.add(
        const ParamError(
          r'$.stages[0].advance',
          'semantic',
          'qualification must advance into the bracket',
        ),
      );
    }
    if (second == null && hasAdvance) {
      out.add(
        const ParamError(
          r'$.stages[0].advance',
          'semantic',
          'advance without a bracket stage',
        ),
      );
    }
    // Разбираем параметры только если формат этапа ожидаемый — иначе
    // ошибка уже записана выше.
    final qual = first['format'] == 'qualification.ends@1'
        ? QualificationParams.parse(
            first['params'] as Map<String, Object?>,
            r'$.stages[0].params',
            out,
          )
        : null;
    final bracket =
        second != null && second['format'] == 'bracket.single_elimination@1'
        ? BracketParams.parse(
            second['params'] as Map<String, Object?>,
            r'$.stages[1].params',
            out,
          )
        : null;
    return DisciplineParams(qualification: qual, bracket: bracket);
  }
}
