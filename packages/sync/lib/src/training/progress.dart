import 'diary.dart';
import 'marks.dart';
import 'targets.dart';

/// «Мой прогресс» (T16): сколько я стреляю, как попадаю на каждой паре
/// «мишень + дистанция» и иду ли к цели месяца. Чистая функция над
/// тренировками дневника — экран только рисует.
///
/// Правила спецификации волны 1:
/// * объём — все стрелы, разминка и пристрелка тоже (они показаны отдельной
///   строкой);
/// * процент — только по подходам с результатом, за последние
///   [progressWindowDays] дней, стрелка — к предыдущим стольким же;
/// * меньше [progressMinArrows] стрел за период — «мало данных», без
///   стрелки.
const progressWindowDays = 28;
const progressMinArrows = 100;

/// Недель в графике строки.
const progressChartWeeks = 12;

/// Какие тренировки считать.
enum ProgressFilter {
  all,

  /// Только с отметкой «перед стартом».
  beforeCompetition,
}

/// Пара «мишень + дистанция» (у «Орта Азия» — ещё положение).
final class ProgressKey {
  const ProgressKey({this.targetKey, this.label, this.distanceM, this.stance});

  /// Мишень каталога или `null` — своя ([label]).
  final String? targetKey;
  final String? label;
  final double? distanceM;
  final Stance? stance;

  ProgressKey withStance(Stance? s) => ProgressKey(
    targetKey: targetKey,
    label: label,
    distanceM: distanceM,
    stance: s,
  );

  @override
  bool operator ==(Object other) =>
      other is ProgressKey &&
      other.targetKey == targetKey &&
      other.label == label &&
      other.distanceM == distanceM &&
      other.stance == stance;

  @override
  int get hashCode => Object.hash(targetKey, label, distanceM, stance);

  @override
  String toString() =>
      'ProgressKey(${targetKey ?? label}, $distanceM м, $stance)';
}

/// Стрелы и попадания за период.
final class ProgressTally {
  const ProgressTally({this.arrows = 0, this.hits = 0, this.points = 0});

  final int arrows;
  final int hits;
  final int points;

  /// Процент попаданий (0–100) или `null`, если стрел нет.
  double? get percent => arrows == 0 ? null : hits * 100 / arrows;

  /// Стрел хватает для вывода.
  bool get enough => arrows >= progressMinArrows;

  ProgressTally add(int arrows, int hits, int points) => ProgressTally(
    arrows: this.arrows + arrows,
    hits: this.hits + hits,
    points: this.points + points,
  );
}

/// Неделя графика: с понедельника [start].
final class ProgressWeek {
  const ProgressWeek(this.start, this.tally);

  final DateTime start;
  final ProgressTally tally;
}

/// Строка «мишень + дистанция».
final class ProgressLine {
  const ProgressLine({
    required this.key,
    required this.current,
    required this.previous,
    required this.weeks,
    required this.lastShot,
    this.byStance = const [],
    this.grouping,
  });

  final ProgressKey key;

  /// Последние [progressWindowDays] дней и предыдущие столько же.
  final ProgressTally current;
  final ProgressTally previous;

  /// [progressChartWeeks] недель, старые первыми; последняя — текущая.
  final List<ProgressWeek> weeks;

  /// Когда стреляли в последний раз (для порядка строк).
  final DateTime lastShot;

  /// У «Орта Азия» — те же цифры по каждому положению.
  final List<ProgressLine> byStance;

  /// Кучность по отметкам стрел (T20) за всё время, последние
  /// [groupingMaxMarks]; `null` — отметок нет.
  final Grouping? grouping;

  /// Изменение процента к прошлому периоду в процентных пунктах (округлено);
  /// `null` — мало данных в одном из периодов.
  int? get delta {
    final c = current.percent;
    final p = previous.percent;
    if (c == null || p == null || !current.enough || !previous.enough) {
      return null;
    }
    return c.round() - p.round();
  }
}

/// Весь экран «Мой прогресс».
final class TrainingProgress {
  const TrainingProgress({
    required this.month,
    required this.monthArrows,
    required this.weekArrows,
    required this.weekSessions,
    required this.monthWarmupArrows,
    required this.lines,
    this.monthGoal,
  });

  /// Первое число текущего месяца (местное время).
  final DateTime month;
  final int monthArrows;

  /// Цель месяца в стрелах, если поставлена.
  final int? monthGoal;

  /// Эта неделя (с понедельника).
  final int weekArrows;
  final int weekSessions;

  /// Разминка, пристрелка и техника за месяц (входят в [monthArrows]).
  final int monthWarmupArrows;

  /// Строки: свежие сверху.
  final List<ProgressLine> lines;

  /// Доля цели (0…1, может быть больше 1) или `null` без цели.
  double? get goalShare {
    final g = monthGoal;
    return g == null || g <= 0 ? null : monthArrows / g;
  }
}

/// Первое число месяца [t] (местное время).
DateTime monthOf(DateTime t) {
  final l = t.toLocal();
  return DateTime(l.year, l.month);
}

/// Понедельник недели [t] (местное время, полночь).
DateTime weekOf(DateTime t) {
  final l = t.toLocal();
  final day = DateTime(l.year, l.month, l.day);
  return day.subtract(Duration(days: day.weekday - DateTime.monday));
}

/// Считает «Мой прогресс» на момент [now] по тренировкам [sessions]
/// (законченным и идущей). [filter] отбирает тренировки для строк
/// попаданий; объём и цель месяца считаются по всем.
TrainingProgress computeTrainingProgress(
  List<TrainingSessionView> sessions, {
  required DateTime now,
  int? monthGoal,
  ProgressFilter filter = ProgressFilter.all,
}) {
  final month = monthOf(now);
  final week = weekOf(now);
  final windowStart = now.subtract(const Duration(days: progressWindowDays));
  final prevStart = now.subtract(const Duration(days: progressWindowDays * 2));
  final firstWeek = week.subtract(
    const Duration(days: 7 * (progressChartWeeks - 1)),
  );

  var monthArrows = 0;
  var monthWarmup = 0;
  var weekArrows = 0;
  var weekSessions = 0;
  final acc = <ProgressKey, _Acc>{};

  for (final v in sessions) {
    // «Не учитывать в статистике» (копия клубного соревнования и т. п.).
    if (v.session.statsHidden) continue;
    final at = v.session.startedAt.toLocal();
    final inMonth = !at.isBefore(month);
    final inWeek = !at.isBefore(week);
    if (inMonth) monthArrows += v.arrows;
    if (inWeek) {
      weekArrows += v.arrows;
      if (v.arrows > 0) weekSessions++;
    }
    for (final b in v.blocks) {
      if (b.kind == BlockKind.count) {
        if (inMonth) monthWarmup += b.arrows;
      }
    }
    if (filter == ProgressFilter.beforeCompetition &&
        !v.session.beforeCompetition) {
      continue;
    }
    for (final b in v.blocks) {
      if (!b.isScored || b.ends.isEmpty) continue;
      final key = ProgressKey(
        targetKey: b.target?.key,
        label: b.target == null ? (b.disciplineKey ?? b.disciplineLabel) : null,
        distanceM: b.distanceM,
      );
      final a = acc.putIfAbsent(key, () => _Acc(firstWeek));
      final stances = b.target?.stances.isNotEmpty ?? false;
      for (final e in b.ends) {
        a.add(at, e, windowStart, prevStart);
        if (stances) {
          final s = b.stanceOf(e);
          if (s != null) {
            a.byStance
                .putIfAbsent(s, () => _Acc(firstWeek))
                .add(at, e, windowStart, prevStart);
          }
        }
      }
    }
  }

  ProgressLine line(ProgressKey k, _Acc a) => ProgressLine(
    key: k,
    current: a.current,
    previous: a.previous,
    weeks: [
      for (var i = 0; i < progressChartWeeks; i++)
        ProgressWeek(
          DateTime(firstWeek.year, firstWeek.month, firstWeek.day + 7 * i),
          a.weeks[i],
        ),
    ],
    lastShot: a.last!,
    byStance: [
      for (final s in Stance.values)
        if (a.byStance[s] case final sa?) line(k.withStance(s), sa),
    ],
    grouping: a.grouping(),
  );

  final lines = [
    for (final MapEntry(:key, :value) in acc.entries) line(key, value),
  ]..sort((x, y) => y.lastShot.compareTo(x.lastShot));

  return TrainingProgress(
    month: month,
    monthArrows: monthArrows,
    monthGoal: monthGoal,
    weekArrows: weekArrows,
    weekSessions: weekSessions,
    monthWarmupArrows: monthWarmup,
    lines: lines,
  );
}

final class _Acc {
  _Acc(this.firstWeek);

  final DateTime firstWeek;
  var current = const ProgressTally();
  var previous = const ProgressTally();
  final weeks = List.filled(progressChartWeeks, const ProgressTally());
  final byStance = <Stance, _Acc>{};
  DateTime? last;

  /// Отметки с моментом тренировки и номером подхода — для порядка.
  final _marks = <(DateTime, int, List<ArrowMark?>)>[];

  Grouping? grouping() {
    if (_marks.isEmpty) return null;
    _marks.sort((x, y) {
      final c = x.$1.compareTo(y.$1);
      return c != 0 ? c : x.$2.compareTo(y.$2);
    });
    return groupingOf([for (final m in _marks) ...m.$3]);
  }

  void add(
    DateTime at,
    TrainingEndInfo e,
    DateTime windowStart,
    DateTime prevStart,
  ) {
    final n = e.arrows;
    final h = e.hitCount;
    final p = e.points;
    if (last == null || at.isAfter(last!)) last = at;
    if (e.marks case final m? when m.isNotEmpty) {
      _marks.add((at, e.position, m));
    }
    if (!at.isBefore(windowStart)) {
      current = current.add(n, h, p);
    } else if (!at.isBefore(prevStart)) {
      previous = previous.add(n, h, p);
    }
    final w = weekOf(at);
    if (!w.isBefore(firstWeek)) {
      // Дни, а не Duration: переход на летнее время не сдвигает неделю.
      final i =
          DateTime.utc(w.year, w.month, w.day)
              .difference(
                DateTime.utc(firstWeek.year, firstWeek.month, firstWeek.day),
              )
              .inDays ~/
          7;
      if (i >= 0 && i < progressChartWeeks) weeks[i] = weeks[i].add(n, h, p);
    }
  }
}
