import '../formats/bracket_params.dart' show DsqEffect;
import '../stage/elimination.dart';
import '../stage/entry_status.dart';
import '../stage/qualification.dart';
import '../util/stable_sort.dart';

final class FinalPlace {
  final String entryId;
  final int? place;

  /// bracket | qualification | excluded
  final String basis;
  const FinalPlace(this.entryId, this.place, this.basis);

  Map<String, Object?> toJson() => {
    'entry_id': entryId,
    'place': place,
    'basis': basis,
  };
}

/// Статус заявки программы по обоим этапам: статус сетки поверх
/// квалификационного, но `dsq` из любого источника сильнее —
/// дисквалификация в квалификации не «снимается» статусом active, с которым
/// участник вошёл в сетку. Общий для итоговых мест и командного зачёта.
Map<String, EntryStatus> programStatuses({
  required QualificationState qualification,
  EliminationState? elimination,
}) {
  final status = <String, EntryStatus>{
    for (final r in qualification.standings) r.entryId: r.status,
  };
  if (elimination != null) {
    for (final MapEntry(:key, :value) in elimination.statuses.entries) {
      if (status[key] != EntryStatus.dsq) status[key] = value;
    }
  }
  return status;
}

List<FinalPlace>? finalRanking({
  required QualificationState qualification,
  EliminationState? elimination,
  required DsqEffect dsqEffect,
}) {
  final status = programStatuses(
    qualification: qualification,
    elimination: elimination,
  );
  bool removed(String id) =>
      dsqEffect == DsqEffect.annulAll && status[id] == EntryStatus.dsq;
  final qualPos = {
    for (final r in qualification.standings) r.entryId: r.position,
  };
  const unranked = 1 << 30;
  List<String> byQual(Iterable<String> ids) => stableSorted(
    ids,
    (a, b) => (qualPos[a] ?? unranked).compareTo(qualPos[b] ?? unranked),
  );

  // (участники, основание, вакансия). Вакансия — место, которое никто не
  // занял: у `void`-матча (двойная неявка) нет победителя, но его место не
  // достаётся проигравшим — они берут место проигравшего своего круга (§4.2).
  // Удаление `dsq` при annul_all вакансии не создаёт: места ниже сдвигаются.
  final groups = <(List<String>, String, int)>[];
  final inBracket = <String>{};

  if (elimination != null) {
    final unresolved = elimination.matches.any(
      (m) => m.result.status != 'decided' && m.result.status != 'void',
    );
    if (unresolved) return null;
    final s = elimination.structure;
    List<String> losers(Iterable<BracketMatch> ms) => [
      for (final m in ms)
        ...(m.result.status == 'void' ? [m.entry1, m.entry2] : [m.loser])
            .whereType<String>(),
    ];
    Iterable<BracketMatch> round(int r) =>
        elimination.matches.where((m) => !m.slot.third && m.slot.round == r);

    final fin = elimination.bySlot('r${s.rounds}:p1');
    groups.add((
      [if (fin.winner != null) fin.winner!],
      'bracket',
      fin.result.status == 'void' ? 1 : 0,
    ));
    groups.add((byQual(losers([fin])), 'bracket', 0));
    var firstUnplacedRound = s.rounds - 1;
    if (s.rounds >= 2) {
      if (s.thirdPlace) {
        final third = elimination.bySlot('third');
        groups.add((
          [if (third.winner != null) third.winner!],
          'bracket',
          third.result.status == 'void' ? 1 : 0,
        ));
        groups.add((byQual(losers([third])), 'bracket', 0));
      } else {
        groups.add((byQual(losers(round(s.rounds - 1))), 'bracket', 0));
      }
      firstUnplacedRound = s.rounds - 2;
    }
    for (var r = firstUnplacedRound; r >= 1; r--) {
      groups.add((byQual(losers(round(r))), 'bracket', 0));
    }
    inBracket.addAll(elimination.statuses.keys);
    // Каждый участник сетки — ровно в одной группе мест. Иначе сетка
    // противоречива (дубль или пропажа, bracket_conflict), и итог не считается.
    final seen = <String, int>{};
    for (final (members, _, _) in groups) {
      for (final id in members) {
        seen[id] = (seen[id] ?? 0) + 1;
      }
    }
    for (final id in elimination.statuses.keys) {
      if (!removed(id) && seen[id] != 1) return null;
    }
  }

  // Не прошедшие в сетку: по позициям квалификации, равные делят место.
  final rest = [
    for (final r in qualification.standings)
      if (r.position != null && !inBracket.contains(r.entryId)) r,
  ];
  for (var i = 0; i < rest.length;) {
    var j = i + 1;
    while (j < rest.length && rest[j].position == rest[i].position) {
      j++;
    }
    groups.add((
      [for (final r in rest.sublist(i, j)) r.entryId],
      'qualification',
      0,
    ));
    i = j;
  }

  final out = <FinalPlace>[];
  var placed = 0;
  for (final (members, basis, vacancy) in groups) {
    final kept = [
      for (final id in members)
        if (!removed(id)) id,
    ];
    if (kept.isEmpty) {
      placed += vacancy;
      continue;
    }
    for (final id in kept) {
      out.add(FinalPlace(id, placed + 1, basis));
    }
    placed += kept.length;
  }
  for (final r in qualification.standings) {
    if (r.position == null &&
        !inBracket.contains(r.entryId) &&
        !removed(r.entryId)) {
      out.add(FinalPlace(r.entryId, null, 'excluded'));
    }
  }
  return out;
}
