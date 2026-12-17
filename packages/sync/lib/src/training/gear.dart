import 'dart:math' as math;

import 'diary.dart';
import 'model.dart';
import 'progress.dart';

/// «Мой лук» (T26, миграция 20261228000100): луки, наборы стрел, журнал
/// настройки лука и честное сравнение снаряжения.

const maxGearNameLength = 60;
const maxGearNoteLength = 500;
const maxArrowsInSet = 100;
const maxBowChangeValueLength = 60;
const maxSpineLength = 20;

/// Стрел на сторону, с которых сравнению можно верить: меньше — разница
/// пока случайна (спецификация 2026-12-17, часть A).
const gearMinArrows = 300;

/// Окно «до и после» изменения настройки лука, в стрелах.
const tuningWindowArrows = 300;

enum BowType {
  kazakh,
  turkish,
  korean,
  mongolian,
  other;

  static BowType? fromWire(Object? v) {
    for (final t in values) {
      if (t.name == v) return t;
    }
    return null;
  }
}

enum ArrowMaterial {
  bamboo,
  wood,
  carbon,
  aluminium,
  other;

  static ArrowMaterial? fromWire(Object? v) {
    for (final t in values) {
      if (t.name == v) return t;
    }
    return null;
  }
}

/// Что поменяли в настройке лука.
enum BowParam {
  braceHeight('brace_height'),
  nockPoint('nock_point'),
  string('string'),
  drawWeight('draw_weight'),
  tiller('tiller'),
  other('other');

  const BowParam(this.wire);
  final String wire;

  static BowParam? fromWire(Object? v) {
    for (final t in values) {
      if (t.wire == v) return t;
    }
    return null;
  }
}

double? _num(Object? v) => v is num ? v.toDouble() : null;

/// Лук (строка `training_bow`).
final class BowInfo {
  BowInfo(this.row);

  final TrainingRow row;
  String get id => row.key;
  String get name => row.data['name'] as String? ?? '';
  BowType? get type => BowType.fromWire(row.data['bow_type']);
  double? get drawLbs => _num(row.data['draw_lbs']);
  double? get drawLengthIn => _num(row.data['draw_length_in']);
  String? get note => row.data['note'] as String?;
  bool get archived => row.data['archived'] == true;
}

/// Набор стрел (строка `training_arrow_set`).
final class ArrowSetInfo {
  ArrowSetInfo(this.row);

  final TrainingRow row;
  String get id => row.key;
  String get name => row.data['name'] as String? ?? '';
  int get arrowCount => _num(row.data['arrow_count'])?.toInt() ?? 0;
  ArrowMaterial? get material => ArrowMaterial.fromWire(row.data['material']);
  double? get lengthIn => _num(row.data['length_in']);
  String? get spine => row.data['spine'] as String?;
  int? get pointGrains => _num(row.data['point_grains'])?.toInt();
  String? get note => row.data['note'] as String?;
  bool get archived => row.data['archived'] == true;
}

/// Запись журнала настройки (строка `training_bow_change`).
final class BowChangeInfo {
  BowChangeInfo(this.row);

  final TrainingRow row;
  String get id => row.key;
  String get bowId => row.data['bow_id'] as String? ?? '';

  /// День изменения (местная полночь).
  DateTime get changedOn {
    final s = row.data['changed_on'] as String? ?? '1970-01-01';
    final d = DateTime.parse(s.length > 10 ? s.substring(0, 10) : s);
    return DateTime(d.year, d.month, d.day);
  }

  BowParam get param => BowParam.fromWire(row.data['param']) ?? BowParam.other;
  String? get value => row.data['value'] as String?;
  String? get note => row.data['note'] as String?;
}

/// Вывод сравнения двух сторон.
enum GearVerdict {
  /// У одной из сторон меньше [gearMinArrows] стрел.
  tooFew,

  /// Разница не больше обычного разброса.
  same,
  aBetter,
  bBetter,
}

/// Двухвыборочный z-тест долей попаданий (уровень 5 %): при меньше
/// [minArrows] стрел у любой стороны — [GearVerdict.tooFew].
GearVerdict gearVerdict(
  ProgressTally a,
  ProgressTally b, {
  int minArrows = gearMinArrows,
}) {
  if (a.arrows < minArrows || b.arrows < minArrows) return GearVerdict.tooFew;
  final pa = a.hits / a.arrows;
  final pb = b.hits / b.arrows;
  final p = (a.hits + b.hits) / (a.arrows + b.arrows);
  final se = math.sqrt(p * (1 - p) * (1 / a.arrows + 1 / b.arrows));
  if (se == 0) return GearVerdict.same;
  final z = (pa - pb) / se;
  if (z >= 1.96) return GearVerdict.aBetter;
  if (z <= -1.96) return GearVerdict.bBetter;
  return GearVerdict.same;
}

/// Строка сравнения на одной паре «мишень + дистанция».
final class GearCompareLine {
  const GearCompareLine({required this.key, required this.a, required this.b});

  final ProgressKey key;
  final ProgressTally a;
  final ProgressTally b;

  GearVerdict get verdict => gearVerdict(a, b);

  /// Разница процентов попаданий (a − b), в процентных пунктах.
  double get diffPoints => (a.percent ?? 0) - (b.percent ?? 0);
}

/// Сторона сравнения: блок подходит или нет.
typedef GearSide = bool Function(TrainingBlockInfo block);

/// Сторона «этот лук».
GearSide bowSide(String bowId) =>
    (b) => b.row.data['bow_id'] == bowId;

/// Сторона «этот набор стрел».
GearSide arrowSetSide(String setId) =>
    (b) => b.row.data['arrow_set_id'] == setId;

ProgressKey _keyOf(TrainingBlockInfo b) => ProgressKey(
  targetKey: b.target?.key,
  label: b.target == null ? (b.disciplineKey ?? b.disciplineLabel) : null,
  distanceM: b.distanceM,
);

/// Блоки, которые идут в сравнение: с результатом и подходами, рабочие, не
/// из скрытой из статистики тренировки.
bool _counts(TrainingSessionView v, TrainingBlockInfo b) =>
    !v.session.statsHidden &&
    b.isScored &&
    b.ends.isNotEmpty &&
    b.purpose != BlockPurpose.warmup &&
    b.purpose != BlockPurpose.sighting;

/// Сравнение сторон [a] и [b] по всем тренировкам [sessions] — только
/// пары «мишень + дистанция», где стреляли обеими; больше стрел — выше.
List<GearCompareLine> compareGear(
  List<TrainingSessionView> sessions,
  GearSide a,
  GearSide b,
) {
  final ta = <ProgressKey, ProgressTally>{};
  final tb = <ProgressKey, ProgressTally>{};
  for (final v in sessions) {
    for (final blk in v.blocks) {
      if (!_counts(v, blk)) continue;
      final k = _keyOf(blk);
      if (a(blk)) {
        ta[k] = (ta[k] ?? const ProgressTally()).add(
          blk.arrows,
          blk.hits,
          blk.points,
        );
      }
      if (b(blk)) {
        tb[k] = (tb[k] ?? const ProgressTally()).add(
          blk.arrows,
          blk.hits,
          blk.points,
        );
      }
    }
  }
  return [
    for (final k in ta.keys)
      if (tb[k] case final y?) GearCompareLine(key: k, a: ta[k]!, b: y),
  ]..sort(
    (x, y) => (y.a.arrows + y.b.arrows).compareTo(x.a.arrows + x.b.arrows),
  );
}

/// Сколько стрел и с каким попаданием стреляли стороной [side] — по парам
/// «мишень + дистанция», больше стрел — выше (карточка лука или набора).
List<(ProgressKey, ProgressTally)> gearTotals(
  List<TrainingSessionView> sessions,
  GearSide side,
) {
  final t = <ProgressKey, ProgressTally>{};
  for (final v in sessions) {
    for (final blk in v.blocks) {
      if (!_counts(v, blk) || !side(blk)) continue;
      final k = _keyOf(blk);
      t[k] = (t[k] ?? const ProgressTally()).add(
        blk.arrows,
        blk.hits,
        blk.points,
      );
    }
  }
  return [for (final e in t.entries) (e.key, e.value)]
    ..sort((x, y) => y.$2.arrows.compareTo(x.$2.arrows));
}

/// «До и после» изменения настройки [change]: на каждой паре «мишень +
/// дистанция» этого лука — последние [tuningWindowArrows] стрел до дня
/// изменения ([GearCompareLine.b]) и первые столько же с этого дня
/// ([GearCompareLine.a]). Только пары, где есть и то и другое.
List<GearCompareLine> tuningBeforeAfter(
  List<TrainingSessionView> sessions,
  BowChangeInfo change, {
  int window = tuningWindowArrows,
}) {
  final day = change.changedOn;
  // Подходы лука по времени: (момент тренировки, блок, подход).
  final ends = <ProgressKey, List<(DateTime, int, int, int, int)>>{};
  for (final v in sessions) {
    final at = v.session.startedAt.toLocal();
    for (final blk in v.blocks) {
      if (!_counts(v, blk) || blk.row.data['bow_id'] != change.bowId) continue;
      final list = ends.putIfAbsent(_keyOf(blk), () => []);
      for (final e in blk.ends) {
        list.add((
          at,
          blk.position * 1000 + e.position,
          e.arrows,
          e.hitCount,
          e.points,
        ));
      }
    }
  }
  final out = <GearCompareLine>[];
  for (final MapEntry(:key, :value) in ends.entries) {
    value.sort((x, y) {
      final c = x.$1.compareTo(y.$1);
      return c != 0 ? c : x.$2.compareTo(y.$2);
    });
    var before = const ProgressTally();
    for (final e in value.reversed.where((e) => e.$1.isBefore(day))) {
      if (before.arrows >= window) break;
      before = before.add(e.$3, e.$4, e.$5);
    }
    var after = const ProgressTally();
    for (final e in value.where((e) => !e.$1.isBefore(day))) {
      if (after.arrows >= window) break;
      after = after.add(e.$3, e.$4, e.$5);
    }
    if (before.arrows > 0 && after.arrows > 0) {
      out.add(GearCompareLine(key: key, a: after, b: before));
    }
  }
  out.sort(
    (x, y) => (y.a.arrows + y.b.arrows).compareTo(x.a.arrows + x.b.arrows),
  );
  return out;
}
