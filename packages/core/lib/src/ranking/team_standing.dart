import '../formats/team_params.dart';
import '../util/safe_int.dart';
import '../util/stable_sort.dart';
import 'final_ranking.dart';

final class TeamRow {
  final String groupKey;
  final int rank;
  final List<int> medals;
  final int points;
  TeamRow(this.groupKey, this.rank, List<int> medals, this.points)
    : medals = List.unmodifiable(medals);

  Map<String, Object?> toJson() => {
    'group_key': groupKey,
    'rank': rank,
    'medals': medals,
    'points': points,
  };
}

List<TeamRow> teamStanding({
  required TeamStandingParams params,
  required List<List<FinalPlace>> competitions,
  required Map<String, String> groupOfEntry,
}) {
  final medals = <String, List<int>>{};
  final points = <String, int>{};
  final isMedals = params.mode == 'medals';
  final table = params.points;
  if (!isMedals && table == null) {
    throw ArgumentError.value(
      params.mode,
      'params',
      'points mode needs points',
    );
  }

  for (final comp in competitions) {
    if (isMedals) {
      for (final fp in comp) {
        final g = groupOfEntry[fp.entryId];
        final place = fp.place;
        // Место < 1 — не место (финальная расстановка такого не даёт).
        if (g == null || place == null || place < 1 || place > 3) continue;
        (medals[g] ??= [0, 0, 0])[place - 1]++;
      }
    } else {
      final perGroup = <String, List<int>>{};
      for (final fp in comp) {
        final g = groupOfEntry[fp.entryId];
        final place = fp.place;
        if (g == null || place == null || place < 1) continue;
        final pts = place <= table!.length ? table[place - 1] : 0;
        if (pts > 0) (perGroup[g] ??= []).add(pts);
      }
      for (final e in perGroup.entries) {
        final best = stableSorted(e.value, (a, b) => b.compareTo(a));
        final take = params.bestN == null ? best : best.take(params.bestN!);
        points[e.key] = checkedInt(
          (points[e.key] ?? 0) + take.fold(0, (a, b) => a + b),
        );
      }
    }
  }

  final keys = isMedals
      ? medals.keys
      : points.keys.where((k) => points[k]! > 0);
  List<int> vector(String g) => isMedals ? medals[g]! : [points[g]!];
  final ordered = stableSorted(
    stableSorted(keys, (a, b) => a.compareTo(b)),
    (a, b) => compareIntLists(vector(b), vector(a)),
  );

  final rows = <TeamRow>[];
  for (var i = 0; i < ordered.length; i++) {
    final g = ordered[i];
    final rank =
        i > 0 && compareIntLists(vector(g), vector(ordered[i - 1])) == 0
        ? rows[i - 1].rank
        : i + 1;
    rows.add(
      TeamRow(g, rank, isMedals ? medals[g]! : const [0, 0, 0], points[g] ?? 0),
    );
  }
  return rows;
}
