/// Расписание кругового турнира (league.round_robin@1).
///
/// Перенос поведения archers_league_kz (`generateAllTourMatches`,
/// `TargetRotation`): пары по методу Бергера, при нечётном числе участников —
/// выходной («bye», такой пары нет в расписании); мишени в каждом туре
/// назначаются паросочетанием так, чтобы участник как можно реже стоял на
/// одной мишени. Детерминировано: одинаковый вход — одинаковое расписание.
library;

/// Матч расписания. [id] — `t<тур>_m<индекс пары>` (индекс пары в туре по
/// Бергеру, как в старом приложении: пары с выходным пропускаются, индексы
/// остальных не сдвигаются).
final class LeagueFixture {
  final String id;
  final int tour;
  final int pairIndex;
  final int target;
  final String entry1;
  final String entry2;

  const LeagueFixture({
    required this.id,
    required this.tour,
    required this.pairIndex,
    required this.target,
    required this.entry1,
    required this.entry2,
  });

  Map<String, Object?> toJson() => {
    'id': id,
    'tour': tour,
    'target': target,
    'entry1': entry1,
    'entry2': entry2,
  };
}

/// Пары по турам (метод Бергера) для [entries] в заданном порядке.
/// Каждая пара — (индекс пары, первый, второй). Меньше двух участников —
/// туров нет.
List<List<(int, String, String)>> bergerTours(List<String> entries) {
  if (entries.length < 2) return const [];
  final players = <String?>[...entries];
  if (players.length.isOdd) players.add(null);
  final n = players.length;
  final tours = <List<(int, String, String)>>[];
  for (var tour = 1; tour < n; tour++) {
    tours.add([
      for (var k = 0; k < n ~/ 2; k++)
        if (players[k] != null && players[n - 1 - k] != null)
          (k, players[k]!, players[n - 1 - k]!),
    ]);
    players.insert(1, players.removeLast());
  }
  return tours;
}

/// Мишени (1..M) для пар каждого тура, в порядке пар. M — наибольшее число
/// пар в туре. Участник стоит на одной мишени не больше K раз; K начинается
/// с ⌈туров / мишеней⌉ и растёт, только если иначе назначить нельзя.
List<List<int>> assignTargets(List<List<(String, String)>> tours) {
  if (tours.isEmpty) return const [];
  var targets = 0;
  for (final t in tours) {
    if (t.length > targets) targets = t.length;
  }
  if (targets == 0) return [for (final _ in tours) const <int>[]];
  final idealCap = (tours.length + targets - 1) ~/ targets;
  final count = <String, Map<int, int>>{};
  int used(String p, int x) => count[p]?[x] ?? 0;

  final result = <List<int>>[];
  for (var t = 0; t < tours.length; t++) {
    final pairs = tours[t];
    List<int>? assignment;
    for (var cap = idealCap; assignment == null; cap++) {
      assignment = _match(pairs, targets, t, cap, used);
    }
    for (var k = 0; k < pairs.length; k++) {
      for (final p in [pairs[k].$1, pairs[k].$2]) {
        final m = count.putIfAbsent(p, () => {});
        m[assignment[k]] = (m[assignment[k]] ?? 0) + 1;
      }
    }
    result.add([for (final x in assignment) x + 1]);
  }
  return result;
}

List<int>? _match(
  List<(String, String)> pairs,
  int targets,
  int tour,
  int cap,
  int Function(String, int) used,
) {
  final preference = <List<int>>[];
  for (var k = 0; k < pairs.length; k++) {
    final allowed = [
      for (var x = 0; x < targets; x++)
        if (used(pairs[k].$1, x) < cap && used(pairs[k].$2, x) < cap) x,
    ];
    preference.add(
      _sortedBy(allowed, (a, b) {
        final ca = used(pairs[k].$1, a) + used(pairs[k].$2, a);
        final cb = used(pairs[k].$1, b) + used(pairs[k].$2, b);
        if (ca != cb) return ca.compareTo(cb);
        return ((a - k - tour) % targets).compareTo((b - k - tour) % targets);
      }),
    );
  }

  final pairOfTarget = <int, int>{};
  bool tryPair(int k, Set<int> seen) {
    for (final x in preference[k]) {
      if (!seen.add(x)) continue;
      final other = pairOfTarget[x];
      if (other == null || tryPair(other, seen)) {
        pairOfTarget[x] = k;
        return true;
      }
    }
    return false;
  }

  for (var k = 0; k < pairs.length; k++) {
    if (!tryPair(k, <int>{})) return null;
  }
  final assignment = List<int>.filled(pairs.length, 0);
  pairOfTarget.forEach((x, k) => assignment[k] = x);
  return assignment;
}

/// Сортировка вставками: в старом приложении здесь `List.sort` по полному
/// ключу (равных ключей нет: второй критерий различает все мишени), так что
/// устойчивость не влияет на результат.
List<int> _sortedBy(List<int> xs, int Function(int, int) cmp) {
  final out = <int>[];
  for (final x in xs) {
    var i = out.length;
    while (i > 0 && cmp(out[i - 1], x) > 0) {
      i--;
    }
    out.insert(i, x);
  }
  return out;
}

/// Полное расписание программы: туры по Бергеру и мишени.
List<LeagueFixture> roundRobinSchedule(List<String> entries) {
  final tours = bergerTours(entries);
  final targets = assignTargets([
    for (final t in tours) [for (final p in t) (p.$2, p.$3)],
  ]);
  return [
    for (var t = 0; t < tours.length; t++)
      for (var k = 0; k < tours[t].length; k++)
        LeagueFixture(
          id: 't${t + 1}_m${tours[t][k].$1}',
          tour: t + 1,
          pairIndex: tours[t][k].$1,
          target: targets[t][k],
          entry1: tours[t][k].$2,
          entry2: tours[t][k].$3,
        ),
  ];
}
