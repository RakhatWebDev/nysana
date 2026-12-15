import '../schema/field_spec.dart';
import 'param_error.dart';
import 'protest_window.dart';
import 'shootoff.dart' show arrowValuesSpec;

/// Матч по выигранным подходам (match.sets@1, платформа §5.2). Исход — по
/// числу выигранных подходов, а не по сумме попаданий; подход с равным счётом
/// не достаётся никому. В лиге матч может закончиться вничью.
const ObjectSpec matchSetsSpec = ObjectSpec(
  required: {
    'ends': IntSpec(min: 1, max: 20),
    'arrows_per_end': IntSpec(min: 1, max: 36),
    'arrow_values': arrowValuesSpec,
    'input': EnumSpec(['per_arrow', 'end_total']),
    'entry_mode': EnumSpec(['single', 'double']),
  },
  optional: {
    'end_time_s': IntSpec(min: 1, max: 3600),
    'protest_window': protestWindowSpec,
  },
);

/// Очки за исход матча в таблице лиги.
const ObjectSpec leaguePointsSpec = ObjectSpec(
  required: {
    'win': IntSpec(min: 0, max: 100),
    'draw': IntSpec(min: 0, max: 100),
    'loss': IntSpec(min: 0, max: 100),
  },
);

/// Круговой турнир (league.round_robin@1): в программе каждый играет с
/// каждым, туры по Бергеру, мишени сдвигаются между турами.
const ObjectSpec roundRobinSpec = ObjectSpec(
  required: {
    'match': UnionSpec('format', {
      'match.sets@1': ObjectSpec(required: {'params': matchSetsSpec}),
    }),
    'points': leaguePointsSpec,
  },
  optional: {'protest_window': protestWindowSpec},
);

final class MatchSetsParams {
  final int ends;
  final int arrowsPerEnd;
  final List<int> arrowValues;
  final String input;
  final String entryMode;
  final int? endTimeS;
  final ProtestWindow? protestWindow;

  const MatchSetsParams({
    required this.ends,
    required this.arrowsPerEnd,
    required this.arrowValues,
    required this.input,
    required this.entryMode,
    this.endTimeS,
    this.protestWindow,
  });

  int get maxEndTotal => arrowsPerEnd * arrowValues.last;

  static MatchSetsParams parse(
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
    return MatchSetsParams(
      ends: j['ends'] as int,
      arrowsPerEnd: j['arrows_per_end'] as int,
      arrowValues: arrowValues,
      input: j['input'] as String,
      entryMode: j['entry_mode'] as String,
      endTimeS: j['end_time_s'] as int?,
      protestWindow: pw == null ? null : ProtestWindow.fromJson(pw),
    );
  }
}

final class LeaguePoints {
  final int win;
  final int draw;
  final int loss;
  const LeaguePoints({this.win = 3, this.draw = 1, this.loss = 0});
}

final class RoundRobinParams {
  final MatchSetsParams match;
  final LeaguePoints points;
  final ProtestWindow? protestWindow;

  const RoundRobinParams({
    required this.match,
    this.points = const LeaguePoints(),
    this.protestWindow,
  });

  static RoundRobinParams parse(
    Map<String, Object?> j,
    String path,
    List<ParamError> out,
  ) {
    final m = j['match'] as Map<String, Object?>;
    final p = j['points'] as Map<String, Object?>;
    final points = LeaguePoints(
      win: p['win'] as int,
      draw: p['draw'] as int,
      loss: p['loss'] as int,
    );
    if (!(points.win > points.draw && points.draw >= points.loss)) {
      out.add(
        ParamError(
          '$path.points',
          'semantic',
          'points must satisfy win > draw >= loss',
        ),
      );
    }
    final pw = j['protest_window'] as Map<String, Object?>?;
    return RoundRobinParams(
      match: MatchSetsParams.parse(
        m['params'] as Map<String, Object?>,
        '$path.match.params',
        out,
      ),
      points: points,
      protestWindow: pw == null ? null : ProtestWindow.fromJson(pw),
    );
  }
}

/// Проверка параметров кругового этапа: схема, затем смысл.
ParamsResult<RoundRobinParams> parseRoundRobinParams(Object? json) {
  final schemaErrors = roundRobinSpec.validate(json);
  if (schemaErrors.isNotEmpty) {
    return ParamsInvalid([
      for (final s in schemaErrors) ParamError.fromSchema(s),
    ]);
  }
  final out = <ParamError>[];
  final value = RoundRobinParams.parse(
    json! as Map<String, Object?>,
    r'$',
    out,
  );
  return out.isEmpty ? ParamsOk(value) : ParamsInvalid(out);
}
