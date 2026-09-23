import '../schema/field_spec.dart';
import 'param_error.dart';

const ListSpec arrowValuesSpec = ListSpec(
  IntSpec(min: 0, max: 10),
  minItems: 1,
  maxItems: 11,
);

const UnionSpec shootoffPhaseSpec = UnionSpec('kind', {
  'arrows': ObjectSpec(
    required: {
      'arrows': IntSpec(min: 1, max: 20),
      'arrow_values': arrowValuesSpec,
    },
  ),
  'closest_to_center': ObjectSpec(
    required: {
      'measure': EnumSpec(['mm', 'judged']),
    },
  ),
});

const ListSpec shootoffSpec = ListSpec(shootoffPhaseSpec, maxItems: 10);

/// Фаза перестрелки (§4.2). Фазы идут по порядку, пока равенство
/// не разрешится.
sealed class ShootoffPhase {
  const ShootoffPhase();

  static ShootoffPhase fromJson(Map<String, Object?> j) => switch (j['kind']) {
    'arrows' => ArrowsPhase(
      arrows: j['arrows'] as int,
      arrowValues: (j['arrow_values'] as List).cast<int>(),
    ),
    _ => ClosestToCenterPhase(measure: j['measure'] as String),
  };
}

final class ArrowsPhase extends ShootoffPhase {
  final int arrows;
  final List<int> arrowValues;
  const ArrowsPhase({required this.arrows, required this.arrowValues});
  int get maxTotal => arrows * arrowValues.last;
}

/// Ближе к центру: замер в мм (shootoff.measured) или решение судьи
/// (shootoff.judged).
final class ClosestToCenterPhase extends ShootoffPhase {
  final String measure;
  const ClosestToCenterPhase({required this.measure});
}

List<ShootoffPhase> parseShootoff(
  List<Object?> json,
  String path,
  List<ParamError> out,
) {
  final phases = <ShootoffPhase>[];
  for (var i = 0; i < json.length; i++) {
    final phase = ShootoffPhase.fromJson(json[i] as Map<String, Object?>);
    if (phase is ClosestToCenterPhase && i != json.length - 1) {
      out.add(
        ParamError(
          '$path[$i]',
          'semantic',
          'closest_to_center must be the last phase',
        ),
      );
    }
    if (phase is ArrowsPhase) {
      checkArrowValues(phase.arrowValues, '$path[$i].arrow_values', out);
    }
    phases.add(phase);
  }
  return phases;
}
