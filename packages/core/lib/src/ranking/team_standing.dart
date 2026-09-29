import '../formats/team_params.dart';
import '../stage/entry_status.dart';
import '../stage/qualification.dart';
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

/// Командный зачёт (aggregate.team_standing@1). [competitions] — итоговые
/// места программ (режимы `medals`, `points_by_place`); [qualifications] —
/// свёрнутые квалификации программ (режим `qualification_total`: очко
/// участника — его сумма в квалификации; `dsq` и `dns` очков не приносят и
/// участниками зачёта не считаются).
List<TeamRow> teamStanding({
  required TeamStandingParams params,
  required List<List<FinalPlace>> competitions,
  List<QualificationState> qualifications = const [],
  required Map<String, String> groupOfEntry,
}) {
  final medals = <String, List<int>>{};
  final points = <String, int>{};
  // Очки участников, вошедших в сумму команды (лучшие best_n каждой
  // программы) — для tiebreak: best_member.
  final counted = <String, List<int>>{};
  final isMedals = params.mode == 'medals';
  final isQualification = params.mode == 'qualification_total';
  final table = params.points;
  if (!isMedals && !isQualification && table == null) {
    throw ArgumentError.value(
      params.mode,
      'params',
      'points mode needs points',
    );
  }

  void addProgram(Map<String, List<int>> perGroup) {
    for (final e in perGroup.entries) {
      final best = stableSorted(e.value, (a, b) => b.compareTo(a));
      final take = params.bestN == null ? best : best.take(params.bestN!);
      points[e.key] = checkedInt(
        (points[e.key] ?? 0) + take.fold(0, (a, b) => a + b),
      );
      (counted[e.key] ??= []).addAll(take);
    }
  }

  if (isQualification) {
    for (final q in qualifications) {
      final perGroup = <String, List<int>>{};
      for (final r in q.standings) {
        final g = groupOfEntry[r.entryId];
        if (g == null) continue;
        if (r.status == EntryStatus.dsq || r.status == EntryStatus.dns) {
          continue;
        }
        (perGroup[g] ??= []).add(r.total);
      }
      addProgram(perGroup);
    }
  } else {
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
        addProgram(perGroup);
      }
    }
  }

  // В зачёте по местам команда без очков не показывается (как раньше); по
  // сумме квалификации — показывается любая команда с участником в зачёте.
  final keys = isMedals
      ? medals.keys
      : isQualification
      ? points.keys
      : points.keys.where((k) => points[k]! > 0);
  final byMember = !isMedals && params.tiebreak == 'best_member';
  // Вектор сравнения: медали; или сумма, а при best_member за ней — очки
  // участников по убыванию. Недостающие участники — нули (у равных сумм
  // «лишний» нулевой участник порядка не меняет).
  final width = byMember
      ? counted.values.fold(0, (w, l) => l.length > w ? l.length : w)
      : 0;
  final vectors = <String, List<int>>{
    for (final g in keys)
      g: isMedals
          ? medals[g]!
          : [
              points[g]!,
              if (byMember) ...[
                ...stableSorted(counted[g]!, (a, b) => b.compareTo(a)),
                for (var i = counted[g]!.length; i < width; i++) 0,
              ],
            ],
  };
  final ordered = stableSorted(
    stableSorted(keys, (a, b) => a.compareTo(b)),
    (a, b) => compareIntLists(vectors[b]!, vectors[a]!),
  );

  final rows = <TeamRow>[];
  for (var i = 0; i < ordered.length; i++) {
    final g = ordered[i];
    final rank =
        i > 0 && compareIntLists(vectors[g]!, vectors[ordered[i - 1]]!) == 0
        ? rows[i - 1].rank
        : i + 1;
    rows.add(
      TeamRow(g, rank, isMedals ? medals[g]! : const [0, 0, 0], points[g] ?? 0),
    );
  }
  return rows;
}
