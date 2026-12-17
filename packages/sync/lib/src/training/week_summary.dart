import 'diary.dart';
import 'match.dart';
import 'progress.dart';

/// Недельная сводка (подготовка к пилоту, часть 4): сколько стрелял за
/// неделю, как попадал на каждой паре «мишень + дистанция» по сравнению с
/// прошлой неделей и был ли матч или клубное соревнование. Её показывают
/// карточка «Эта неделя» на главном экране и уведомление в понедельник.
///
/// Неделя — с понедельника по воскресенье по времени телефона ([weekOf]).
/// Тренировки «не учитывать в статистике» в стрелы и проценты не входят,
/// как в «Моём прогрессе».

/// Меньше стольких стрел на паре за неделю (в одной из двух недель) —
/// разница с прошлой неделей не показывается: на 10 стрелах она шум.
const weekMinArrows = 20;

/// Пара «мишень + дистанция» за неделю и за прошлую неделю.
final class WeekLine {
  const WeekLine({
    required this.key,
    required this.current,
    required this.previous,
  });

  final ProgressKey key;
  final ProgressTally current;
  final ProgressTally previous;

  /// Изменение процента к прошлой неделе в процентных пунктах; `null` —
  /// в одной из недель меньше [weekMinArrows] стрел.
  int? get delta {
    final c = current.percent;
    final p = previous.percent;
    if (c == null ||
        p == null ||
        current.arrows < weekMinArrows ||
        previous.arrows < weekMinArrows) {
      return null;
    }
    return c.round() - p.round();
  }
}

/// Сводка одной недели.
final class WeekSummary {
  const WeekSummary({
    required this.start,
    required this.arrows,
    required this.sessions,
    required this.previousArrows,
    required this.lines,
    this.matchWins = 0,
    this.matchLosses = 0,
    this.clubComps = const [],
  });

  /// Понедельник недели (полночь, местное время).
  final DateTime start;

  /// Все стрелы недели (разминка и пристрелка тоже) и тренировки со
  /// стрелами.
  final int arrows;
  final int sessions;

  /// Стрелы прошлой недели.
  final int previousArrows;

  /// Пары с результатом этой недели: больше стрел — выше.
  final List<WeekLine> lines;

  /// Доигранные на неделе матчи.
  final int matchWins;
  final int matchLosses;

  /// Клубные соревнования недели (копии у участника, без общей доски):
  /// клуб каждого, по времени.
  final List<String> clubComps;

  bool get isEmpty => arrows == 0;
  int get matches => matchWins + matchLosses;

  /// Главная пара недели (больше всего стрел) или `null`.
  WeekLine? get top => lines.isEmpty ? null : lines.first;
}

/// Сводка недели, в которую попадает [at], по тренировкам [sessions].
WeekSummary computeWeekSummary(
  List<TrainingSessionView> sessions, {
  required DateTime at,
}) {
  final start = weekOf(at);
  final end = DateTime(start.year, start.month, start.day + 7);
  final prev = DateTime(start.year, start.month, start.day - 7);

  var arrows = 0;
  var count = 0;
  var prevArrows = 0;
  var wins = 0;
  var losses = 0;
  final comps = <(DateTime, String)>[];
  final current = <ProgressKey, ProgressTally>{};
  final previous = <ProgressKey, ProgressTally>{};

  for (final v in sessions) {
    final when = v.session.startedAt.toLocal();
    if (when.isBefore(prev) || !when.isBefore(end)) continue;
    final thisWeek = !when.isBefore(start);
    // Соревнование — событие недели, даже если его не считают в статистике.
    if (thisWeek &&
        v.session.originCompId != null &&
        !v.session.fromBoard &&
        v.arrows > 0) {
      comps.add((when, v.session.place ?? ''));
    }
    if (v.session.statsHidden) continue;
    if (thisWeek) {
      arrows += v.arrows;
      if (v.arrows > 0) count++;
    } else {
      prevArrows += v.arrows;
    }
    final tallies = thisWeek ? current : previous;
    for (final b in v.blocks) {
      if (thisWeek && b.kind == BlockKind.match) {
        final score = matchScore(b);
        if (score.finished) {
          score.winner == MatchSide.me ? wins++ : losses++;
        }
      }
      if (!b.isScored || b.ends.isEmpty) continue;
      final key = ProgressKey(
        targetKey: b.target?.key,
        label: b.target == null ? (b.disciplineKey ?? b.disciplineLabel) : null,
        distanceM: b.distanceM,
      );
      var t = tallies[key] ?? const ProgressTally();
      for (final e in b.ends) {
        t = t.add(e.arrows, e.hitCount, e.points);
      }
      tallies[key] = t;
    }
  }

  final lines = [
    for (final MapEntry(:key, :value) in current.entries)
      WeekLine(
        key: key,
        current: value,
        previous: previous[key] ?? const ProgressTally(),
      ),
  ]..sort((x, y) => y.current.arrows.compareTo(x.current.arrows));
  comps.sort((x, y) => x.$1.compareTo(y.$1));

  return WeekSummary(
    start: start,
    arrows: arrows,
    sessions: count,
    previousArrows: prevArrows,
    lines: lines,
    matchWins: wins,
    matchLosses: losses,
    clubComps: [for (final c in comps) c.$2],
  );
}

/// Когда телефон показывает сводку: ближайший понедельник, 9:00 по местному
/// времени, строго после [now]. Сводка в нём — за неделю перед ним.
DateTime nextWeeklySummaryAt(DateTime now, {int hour = 9}) {
  final local = now.toLocal();
  final monday = weekOf(local);
  final thisWeek = DateTime(monday.year, monday.month, monday.day, hour);
  return thisWeek.isAfter(local)
      ? thisWeek
      : DateTime(monday.year, monday.month, monday.day + 7, hour);
}
