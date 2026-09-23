import '../schema/field_spec.dart';
import 'param_error.dart';
import 'protest_window.dart';
import 'shootoff.dart';

const ObjectSpec matchCumulativeSpec = ObjectSpec(
  required: {
    'rounds': IntSpec(min: 1, max: 20),
    'arrows_per_round': IntSpec(min: 1, max: 20),
    'arrow_values': arrowValuesSpec,
    'input': EnumSpec(['per_arrow', 'end_total']),
    'entry_mode': EnumSpec(['single', 'double']),
    'shootoff': shootoffSpec,
  },
  optional: {
    'end_time_s': IntSpec(min: 1, max: 3600),
    'protest_window': protestWindowSpec,
  },
);

/// Дуэль по сумме раундов (match.cumulative@1).
final class MatchCumulativeParams {
  final int rounds;
  final int arrowsPerRound;
  final List<int> arrowValues;
  final String input;
  final String entryMode;
  final List<ShootoffPhase> shootoff;
  final int? endTimeS;
  final ProtestWindow? protestWindow;

  const MatchCumulativeParams({
    required this.rounds,
    required this.arrowsPerRound,
    required this.arrowValues,
    required this.input,
    required this.entryMode,
    required this.shootoff,
    this.endTimeS,
    this.protestWindow,
  });

  int get maxRoundTotal => arrowsPerRound * arrowValues.last;

  static MatchCumulativeParams parse(
    Map<String, Object?> j,
    String path,
    List<ParamError> out,
  ) {
    final arrowValues = (j['arrow_values'] as List).cast<int>();
    checkArrowValues(arrowValues, '$path.arrow_values', out);
    if (j['entry_mode'] == 'double') {
      out.add(
        ParamError(
          '$path.entry_mode',
          'not_enabled_in_v1',
          'double entry is after v1',
        ),
      );
    }
    final pw = j['protest_window'] as Map<String, Object?>?;
    return MatchCumulativeParams(
      rounds: j['rounds'] as int,
      arrowsPerRound: j['arrows_per_round'] as int,
      arrowValues: arrowValues,
      input: j['input'] as String,
      entryMode: j['entry_mode'] as String,
      shootoff: parseShootoff(
        j['shootoff'] as List<Object?>,
        '$path.shootoff',
        out,
      ),
      endTimeS: j['end_time_s'] as int?,
      protestWindow: pw == null ? null : ProtestWindow.fromJson(pw),
    );
  }
}
