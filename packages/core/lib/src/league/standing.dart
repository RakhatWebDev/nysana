/// Таблица кругового турнира (league.round_robin@1, платформа §5.2).
///
/// Перенос правила archers_league_kz (`LeagueRanking`, `functions/ranking.js`):
/// исход матча — по выигранным подходам; очки победа/ничья/поражение из
/// параметров; порядок — очки → выигранные подходы (ЖПС) → попадания (ТОС)
/// → личная встреча (мини-таблица по матчам между равными) → id заявки.
/// Незавершённые матчи в таблице не учитываются. Эталоны —
/// test/fixtures/league_standings_cases.json.
library;

import '../formats/league_params.dart';
import '../util/stable_sort.dart';

/// Матч лиги для подсчёта: стороны и счёт подходов (сторона 1, сторона 2).
final class LeagueMatchInput {
  final String matchId;
  final String entry1;
  final String entry2;
  final List<(int, int)> ends;

  /// Матч завершён (действующее завершение). Незавершённые не считаются.
  final bool completed;

  const LeagueMatchInput({
    required this.matchId,
    required this.entry1,
    required this.entry2,
    required this.ends,
    required this.completed,
  });
}

/// Подходы, выигранные сторонами: (сторона 1, сторона 2).
(int, int) setsWon(List<(int, int)> ends) {
  var s1 = 0, s2 = 0;
  for (final (a, b) in ends) {
    if (a > b) s1++;
    if (b > a) s2++;
  }
  return (s1, s2);
}

/// 1 — победила сторона 1, -1 — сторона 2, 0 — ничья.
int setsOutcome(List<(int, int)> ends) {
  final (s1, s2) = setsWon(ends);
  return s1.compareTo(s2);
}

final class LeagueRow {
  final String entryId;
  final int place;
  final int points;

  /// Выигранные подходы (ЖПС).
  final int sets;

  /// Сумма попаданий (ТОС).
  final int hits;
  final int wins;
  final int draws;
  final int losses;

  const LeagueRow({
    required this.entryId,
    required this.place,
    required this.points,
    required this.sets,
    required this.hits,
    required this.wins,
    required this.draws,
    required this.losses,
  });

  int get played => wins + draws + losses;

  Map<String, Object?> toJson() => {
    'entry_id': entryId,
    'place': place,
    'points': points,
    'sets': sets,
    'hits': hits,
    'wins': wins,
    'draws': draws,
    'losses': losses,
  };
}

final class _Acc {
  final String id;
  var points = 0, sets = 0, hits = 0, wins = 0, draws = 0, losses = 0;
  _Acc(this.id);
}

/// Таблица программы: все [entries] (и без сыгранных матчей), места 1..n без
/// дележа — порядок всегда полный.
List<LeagueRow> leagueStanding({
  required List<String> entries,
  required List<LeagueMatchInput> matches,
  LeaguePoints points = const LeaguePoints(),
}) {
  final finished = [
    for (final m in matches)
      if (m.completed) m,
  ];
  final acc = {for (final e in entries) e: _Acc(e)};
  for (final m in finished) {
    final o = setsOutcome(m.ends);
    for (final side in const [1, 2]) {
      final a = acc[side == 1 ? m.entry1 : m.entry2];
      if (a == null) continue;
      for (final (x, y) in m.ends) {
        final mine = side == 1 ? x : y;
        final theirs = side == 1 ? y : x;
        a.hits += mine;
        if (mine > theirs) a.sets++;
      }
      final r = side == 1 ? o : -o;
      if (r > 0) {
        a.points += points.win;
        a.wins++;
      } else if (r == 0) {
        a.points += points.draw;
        a.draws++;
      } else {
        a.points += points.loss;
        a.losses++;
      }
    }
  }

  int byStats(_Acc a, _Acc b) {
    var c = b.points.compareTo(a.points);
    if (c != 0) return c;
    c = b.sets.compareTo(a.sets);
    if (c != 0) return c;
    return b.hits.compareTo(a.hits);
  }

  final sorted = stableSorted(acc.values, (a, b) {
    final c = byStats(a, b);
    return c != 0 ? c : a.id.compareTo(b.id);
  });

  var start = 0;
  while (start < sorted.length) {
    var end = start + 1;
    while (end < sorted.length && byStats(sorted[start], sorted[end]) == 0) {
      end++;
    }
    if (end - start > 1) {
      final group = sorted.sublist(start, end);
      final h2h = _headToHead({for (final r in group) r.id}, finished, points);
      final ordered = stableSorted(group, (a, b) {
        final c = h2h[b.id]!.compareTo(h2h[a.id]!);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
      sorted.setRange(start, end, ordered);
    }
    start = end;
  }

  return [
    for (var i = 0; i < sorted.length; i++)
      LeagueRow(
        entryId: sorted[i].id,
        place: i + 1,
        points: sorted[i].points,
        sets: sorted[i].sets,
        hits: sorted[i].hits,
        wins: sorted[i].wins,
        draws: sorted[i].draws,
        losses: sorted[i].losses,
      ),
  ];
}

/// Очки каждого из [ids] только в матчах между собой.
Map<String, int> _headToHead(
  Set<String> ids,
  List<LeagueMatchInput> finished,
  LeaguePoints points,
) {
  final out = {for (final id in ids) id: 0};
  for (final m in finished) {
    if (!ids.contains(m.entry1) || !ids.contains(m.entry2)) continue;
    final o = setsOutcome(m.ends);
    if (o > 0) {
      out[m.entry1] = out[m.entry1]! + points.win;
      out[m.entry2] = out[m.entry2]! + points.loss;
    } else if (o < 0) {
      out[m.entry2] = out[m.entry2]! + points.win;
      out[m.entry1] = out[m.entry1]! + points.loss;
    } else {
      out[m.entry1] = out[m.entry1]! + points.draw;
      out[m.entry2] = out[m.entry2]! + points.draw;
    }
  }
  return out;
}
