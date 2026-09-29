import '../schema/field_spec.dart';
import 'param_error.dart';
import 'protest_window.dart';
import 'shootoff.dart';

const UnionSpec tiebreakElementSpec = UnionSpec('kind', {
  'total': ObjectSpec(),
  'count_end_value': ObjectSpec(
    required: {'value': IntSpec(min: 0, max: 1000)},
  ),
  'count_arrow_value': ObjectSpec(
    required: {'value': IntSpec(min: 0, max: 10)},
  ),
  'shootoff': ObjectSpec(),
  'tie': ObjectSpec(),
});

const ObjectSpec qualificationSpec = ObjectSpec(
  required: {
    'ends': IntSpec(min: 1, max: 50),
    'arrows_per_end': IntSpec(min: 1, max: 20),
    'arrow_values': arrowValuesSpec,
    'input': EnumSpec(['per_arrow', 'end_total']),
    'entry_mode': EnumSpec(['single', 'double']),
    'tiebreak': ListSpec(tiebreakElementSpec, minItems: 1, maxItems: 10),
  },
  optional: {
    'end_time_s': IntSpec(min: 1, max: 3600),
    'end_schedule': ListSpec(
      StringSpec(maxLength: 32, pattern: r'^[a-z0-9_]{1,32}$'),
      maxItems: 50,
    ),
    'arrows_per_member': IntSpec(min: 1, max: 20),
    'protest_window': protestWindowSpec,
    'shootoff': shootoffSpec,
  },
);

/// Элемент цепочки тай-брейков (§4.3). `shootoff` и `tie` — маркеры:
/// дальше равенство разрешается только событием tie.resolved.
sealed class TiebreakElement {
  const TiebreakElement();

  static TiebreakElement fromJson(Map<String, Object?> j) =>
      switch (j['kind']) {
        'total' => const TotalTb(),
        'count_end_value' => CountEndValueTb(j['value'] as int),
        'count_arrow_value' => CountArrowValueTb(j['value'] as int),
        _ => MarkerTb(j['kind'] as String),
      };
}

final class TotalTb extends TiebreakElement {
  const TotalTb();
}

final class CountEndValueTb extends TiebreakElement {
  final int value;
  const CountEndValueTb(this.value);
}

final class CountArrowValueTb extends TiebreakElement {
  final int value;
  const CountArrowValueTb(this.value);
}

final class MarkerTb extends TiebreakElement {
  final String kind;
  const MarkerTb(this.kind);
}

final class QualificationParams {
  final int ends;
  final int arrowsPerEnd;
  final List<int> arrowValues;

  /// per_arrow | end_total
  final String input;

  /// single (v1) | double (после v1)
  final String entryMode;
  final List<TiebreakElement> tiebreak;
  final int? endTimeS;
  final List<String>? endSchedule;
  final ProtestWindow? protestWindow;

  /// Фазы перестрелки на границе отбора (§4.2: общая с дуэлью цепочка).
  /// Декларативно: перестрелку проводят люди, итог записывает tie.resolved
  /// (method: shootoff); ядро по фазам проверяет записанный счёт
  /// (`boundaryShootoffScoreError`). После последней фазы при равенстве
  /// порядок задаёт судья тем же tie.resolved. `null` — фазы не заданы,
  /// счёт не проверяется (как до 1.2.0).
  final List<ShootoffPhase>? shootoff;

  const QualificationParams({
    required this.ends,
    required this.arrowsPerEnd,
    required this.arrowValues,
    required this.input,
    required this.entryMode,
    required this.tiebreak,
    this.endTimeS,
    this.endSchedule,
    this.protestWindow,
    this.shootoff,
  });

  int get maxArrowValue => arrowValues.last;
  int get maxEndTotal => arrowsPerEnd * maxArrowValue;

  /// Вход уже прошёл qualificationSpec.
  static QualificationParams parse(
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
    if (j.containsKey('arrows_per_member')) {
      out.add(
        ParamError(
          '$path.arrows_per_member',
          'not_enabled_in_v1',
          'team programs are after v1',
        ),
      );
    }
    final tbJson = (j['tiebreak'] as List).cast<Map<String, Object?>>();
    final tiebreak = [for (final t in tbJson) TiebreakElement.fromJson(t)];
    if (tiebreak.first is! TotalTb) {
      out.add(
        ParamError(
          '$path.tiebreak[0]',
          'semantic',
          'tiebreak must start with total',
        ),
      );
    }
    final arrowsPerEnd = j['arrows_per_end'] as int;
    final maxEndTotal = arrowsPerEnd * arrowValues.last;
    final seen = <String>[];
    var afterMarker = false;
    for (var i = 0; i < tiebreak.length; i++) {
      final t = tiebreak[i];
      void semantic(String message) =>
          out.add(ParamError('$path.tiebreak[$i]', 'semantic', message));
      if (afterMarker) {
        semantic('nothing after a shootoff/tie marker is ever applied');
      }
      if (t is MarkerTb) afterMarker = true;
      if (t is TotalTb && i > 0) semantic('total may only come first');
      if (t is CountArrowValueTb && !arrowValues.contains(t.value)) {
        semantic('value is not an allowed arrow value');
      }
      if (t is CountEndValueTb && t.value > maxEndTotal) {
        semantic('value exceeds the largest possible end total');
      }
      final key = switch (t) {
        TotalTb() => 'total',
        CountEndValueTb(:final value) => 'count_end_value:$value',
        CountArrowValueTb(:final value) => 'count_arrow_value:$value',
        MarkerTb(:final kind) => kind,
      };
      if (seen.contains(key) && t is! TotalTb) {
        semantic('repeats an earlier tiebreak');
      }
      seen.add(key);
    }
    final ends = j['ends'] as int;
    final schedule = (j['end_schedule'] as List?)?.cast<String>();
    if (schedule != null && schedule.length != ends) {
      out.add(
        ParamError(
          '$path.end_schedule',
          'semantic',
          'end_schedule length must equal ends',
        ),
      );
    }
    final pw = j['protest_window'] as Map<String, Object?>?;
    final shootoffJson = j['shootoff'] as List?;
    return QualificationParams(
      ends: ends,
      arrowsPerEnd: arrowsPerEnd,
      arrowValues: arrowValues,
      input: j['input'] as String,
      entryMode: j['entry_mode'] as String,
      tiebreak: tiebreak,
      endTimeS: j['end_time_s'] as int?,
      endSchedule: schedule,
      protestWindow: pw == null ? null : ProtestWindow.fromJson(pw),
      shootoff: shootoffJson == null
          ? null
          : parseShootoff(shootoffJson, '$path.shootoff', out),
    );
  }
}
