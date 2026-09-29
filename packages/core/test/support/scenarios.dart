import 'package:nysana_core/nysana_core.dart';

import 'event_builder.dart';

String uuidN(int n) =>
    '00000000-0000-7000-8000-${n.toRadixString(16).padLeft(12, '0')}';

Map<String, String> generatedMatchSlots(BracketStructure s) => {
  for (final slot in s.slots) 'm-${slot.key}': slot.key,
};

/// Доигрывает сетку: каждый готовый матч решается по очкам, победитель —
/// [pickWinnerSide]; у победителя все стрелы 1, у проигравшего последняя 0.
List<Event> simulateBracket(
  EliminationSnapshot snap,
  EventBuilder b,
  int Function(String matchId) pickWinnerSide,
) {
  final m = snap.params.match;
  final win = List<int?>.filled(m.arrowsPerRound, 1);
  final lose = [...List<int?>.filled(m.arrowsPerRound - 1, 1), 0];
  final events = <Event>[];
  for (var guard = 0; guard < 64; guard++) {
    final state = foldElimination(snap, events);
    final playable = [
      for (final x in state.matches)
        if (x.result.status == 'pending' &&
            x.entry1 != null &&
            x.entry2 != null)
          x,
    ];
    if (playable.isEmpty) break;
    for (final x in playable) {
      final w = pickWinnerSide(x.matchId);
      for (var r = 1; r <= m.rounds; r++) {
        events
          ..addAll(b.round(x.matchId, r, 1, x.entry1!, w == 1 ? win : lose))
          ..addAll(b.round(x.matchId, r, 2, x.entry2!, w == 2 ? win : lose));
      }
      events.add(b.matchCompleted(x.matchId));
    }
  }
  return events;
}

/// Полный сценарий на черновике пресета Пута: 12 заявок, квалификация
/// 7×9, разрешение всех групп равных, сетка 32 (с bye), итоговые места,
/// медальный и очковый зачёт. Только ключи, без имён.
Map<String, Object?> scenarioOutputs() {
  final discipline =
      (parseDisciplineParams(
                altynOrdaPresetDrafts.firstWhere((d) => d.key == 'puta').params,
              )
              as ParamsOk<DisciplineParams>)
          .value;
  final entries = [for (var i = 1; i <= 12; i++) uuidN(i)];

  // Квалификация.
  final qb = EventBuilder(stageId: 'q');
  final qEvents = <Event>[
    for (var i = 0; i < entries.length; i++)
      for (var end = 1; end <= 7; end++)
        ...qb.end(entries[i], end, [
          for (var a = 0; a < 9; a++) (i * 7 + end * 3 + a) % 5 == 0 ? 0 : 1,
        ]),
  ];
  final qSnap = QualificationSnapshot(
    stageId: 'q',
    params: discipline.qualification,
    entryIds: entries,
    advanceCount: 32,
    dsqEffect: discipline.bracket!.dsqEffect,
  );
  var q = foldQualification(qSnap, qEvents);
  final pending = [
    for (final g in q.tieGroups)
      if (g.needsResolution && g.state != 'resolved')
        {
          'group_key': g.key,
          'members': g.members,
          'order': g.members.reversed.toList(),
          'method': 'protocol',
          'reason_code': 'scenario',
        },
  ];
  if (pending.isNotEmpty) {
    qEvents.add(qb.tieResolved(pending));
    q = foldQualification(qSnap, qEvents);
  }

  // Сетка.
  final structure = BracketStructure(32, thirdPlace: true);
  final eSnap = EliminationSnapshot(
    stageId: 'e',
    params: discipline.bracket!,
    size: 32,
    seeds: q.seeds!,
    matchSlots: generatedMatchSlots(structure),
  );
  final eb = EventBuilder(stageId: 'e');
  // Сумма кодовых единиц одинакова на всех платформах (hashCode — нет).
  final eEvents = simulateBracket(
    eSnap,
    eb,
    (id) => id.codeUnits.fold(0, (a, c) => a + c).isEven ? 1 : 2,
  );
  final e = foldElimination(eSnap, eEvents);

  final ranking = finalRanking(
    qualification: q,
    elimination: e,
    dsqEffect: DsqEffect.annulAll,
  )!;
  final groups = {
    for (var i = 0; i < entries.length; i++) entries[i]: 'G${i % 3}',
  };
  final medals = teamStanding(
    params: const TeamStandingParams(groupBy: 'delegation', mode: 'medals'),
    competitions: [ranking],
    groupOfEntry: groups,
  );
  final points = teamStanding(
    params: const TeamStandingParams(
      groupBy: 'delegation',
      mode: 'points_by_place',
      points: [10, 8, 6, 5, 4, 3, 2, 1],
      bestN: 2,
    ),
    competitions: [ranking],
    groupOfEntry: groups,
  );

  return {
    'qualification': q.toJson(),
    'elimination': e.toJson(),
    'final_ranking': [for (final p in ranking) p.toJson()],
    'team_medals': [for (final r in medals) r.toJson()],
    'team_points': [for (final r in points) r.toJson()],
  };
}
