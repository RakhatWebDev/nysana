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

List<FinalPlace>? finalRanking({
  required QualificationState qualification,
  EliminationState? elimination,
  required String dsqEffect,
}) {
  final status = <String, EntryStatus>{
    for (final r in qualification.standings) r.entryId: r.status,
    if (elimination != null) ...elimination.statuses,
  };
  bool removed(String id) =>
      dsqEffect == 'annul_all' && status[id] == EntryStatus.dsq;
  final qualPos = {
    for (final r in qualification.standings) r.entryId: r.position,
  };
  const unranked = 1 << 30;
  List<String> byQual(Iterable<String> ids) => stableSorted(
    ids,
    (a, b) => (qualPos[a] ?? unranked).compareTo(qualPos[b] ?? unranked),
  );

  final groups = <(List<String>, String)>[];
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
    groups.add(([if (fin.winner != null) fin.winner!], 'bracket'));
    groups.add((losers([fin]), 'bracket'));
    var firstUnplacedRound = s.rounds - 1;
    if (s.rounds >= 2) {
      if (s.thirdPlace) {
        final third = elimination.bySlot('third');
        groups.add(([if (third.winner != null) third.winner!], 'bracket'));
        groups.add((losers([third]), 'bracket'));
      } else {
        groups.add((byQual(losers(round(s.rounds - 1))), 'bracket'));
      }
      firstUnplacedRound = s.rounds - 2;
    }
    for (var r = firstUnplacedRound; r >= 1; r--) {
      groups.add((byQual(losers(round(r))), 'bracket'));
    }
    inBracket.addAll(elimination.statuses.keys);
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
    ));
    i = j;
  }

  final out = <FinalPlace>[];
  var placed = 0;
  for (final (members, basis) in groups) {
    final kept = [
      for (final id in members)
        if (!removed(id)) id,
    ];
    if (kept.isEmpty) continue;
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
