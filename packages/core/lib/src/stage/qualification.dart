import '../formats/bracket_params.dart' show DsqEffect;
import '../events/event.dart';
import '../formats/qualification_params.dart';
import '../formats/shootoff.dart';
import '../scoring/event_order.dart';
import '../scoring/ledger.dart';
import '../scoring/score_value.dart';
import '../scoring/subject.dart';
import '../util/safe_int.dart';
import '../util/stable_sort.dart';
import 'annulment.dart';
import 'entry_status.dart';
import 'flags.dart';

final class QualificationSnapshot {
  final String stageId;
  final QualificationParams params;
  final List<String> entryIds;
  final int? advanceCount;

  /// forfeit_remaining | annul_all — из параметров сетки дисциплины.
  final DsqEffect dsqEffect;
  const QualificationSnapshot({
    required this.stageId,
    required this.params,
    required this.entryIds,
    required this.advanceCount,
    this.dsqEffect = DsqEffect.annulAll,
  });
}

final class StandingRow {
  final String entryId;
  final EntryStatus status;
  final int? position;
  final int total;
  final List<int> tiebreak;
  final List<int?> ends;
  final String? tieGroupKey;
  final bool qualified;
  const StandingRow({
    required this.entryId,
    required this.status,
    required this.position,
    required this.total,
    required this.tiebreak,
    required this.ends,
    required this.tieGroupKey,
    required this.qualified,
  });

  Map<String, Object?> toJson() => {
    'entry_id': entryId,
    'status': status.name,
    'position': position,
    'total': total,
    'tiebreak': tiebreak,
    'ends': ends,
    'tie_group_key': tieGroupKey,
    'qualified': qualified,
  };
}

final class TieGroup {
  final String key;
  final List<String> members;
  final int startPosition;
  final bool needsResolution;

  /// resolved | unresolved | stale | contradicted | not_needed
  final String state;
  const TieGroup({
    required this.key,
    required this.members,
    required this.startPosition,
    required this.needsResolution,
    required this.state,
  });

  Map<String, Object?> toJson() => {
    'key': key,
    'members': members,
    'start_position': startPosition,
    'needs_resolution': needsResolution,
    'state': state,
  };
}

final class QualificationState {
  final List<StandingRow> standings;
  final List<TieGroup> tieGroups;
  final List<StageFlag> flags;
  final List<String>? seeds;
  final SubjectLedger ledger;
  const QualificationState({
    required this.standings,
    required this.tieGroups,
    required this.flags,
    required this.seeds,
    required this.ledger,
  });

  Map<String, Object?> toJson() => {
    'standings': [for (final r in standings) r.toJson()],
    'tie_groups': [for (final g in tieGroups) g.toJson()],
    'flags': [for (final f in flags) f.toJson()],
    'seeds': seeds,
  };
}

bool _samePeople(List<String> a, List<String> b) {
  final sa = a.toSet();
  final sb = b.toSet();
  return a.length == sa.length &&
      b.length == sb.length &&
      sa.length == sb.length &&
      sa.containsAll(sb);
}

List<int> _tiebreak(List<ScoreValue?> ends, List<TiebreakElement> chain) {
  final out = <int>[];
  for (final t in chain) {
    switch (t) {
      case TotalTb():
        var sum = 0;
        for (final v in ends) {
          if (v != null) sum += v.total;
        }
        out.add(checkedInt(sum));
      case CountEndValueTb(:final value):
        out.add(ends.where((v) => v != null && v.total == value).length);
      case CountArrowValueTb(:final value):
        var n = 0;
        for (final v in ends) {
          if (v is ArrowsValue) n += v.arrows.where((a) => a == value).length;
        }
        out.add(n);
      case MarkerTb():
        // Дальше равенство разрешает только tie.resolved (§4.3).
        return out;
    }
  }
  return out;
}

/// Проверка значения подхода квалификации — общая для свёртки и для
/// предварительной проверки на клиенте (validateEvent, Task 14).
ValueValidator qualificationValueValidator(
  QualificationParams p,
  Set<String> entryIds,
) => (s, v) {
  if (s is! EndSubject || !entryIds.contains(s.entryId) || s.end > p.ends) {
    return 'unknown_subject';
  }
  return checkValue(
    v,
    arrows: p.arrowsPerEnd,
    allowed: p.arrowValues,
    input: p.input,
  );
};

QualificationState foldQualification(
  QualificationSnapshot snap,
  Iterable<Event> events,
) {
  final p = snap.params;
  final ledger = SubjectLedger(
    qualificationValueValidator(p, snap.entryIds.toSet()),
  );
  final status = {for (final id in snap.entryIds) id: EntryStatus.active};
  final resolutions = <String, _Resolution>{}; // group_key → решение
  final flags = <StageFlag>[];
  final eventFlags = EventKeyedFlags();

  final ordered = orderEvents(events.where((e) => e.stageId == snap.stageId));
  final annulments = StageAnnulments.of(ordered);
  for (final e in ordered) {
    // Аннулированное решение этапа — как отсутствующее; аннулирующий void
    // в книгу значений не идёт (§2.6).
    if (annulments.skips(e)) continue;
    switch (e.type) {
      case 'score.voided':
        if (!eventFlags.absorbVoid(e)) ledger.apply(e);
      case 'score.entered' || 'score.submitted' || 'score.corrected':
        ledger.apply(e);
      case 'entry.status_changed':
        final id = e.payload['entry_id']! as String;
        if (status.containsKey(id)) {
          status[id] = EntryStatus.parse(e.payload['status']! as String);
        } else {
          eventFlags.flag(FlagCode.invalidValue, e);
        }
      case 'tie.resolved':
        for (final g
            in (e.payload['groups']! as List).cast<Map<String, Object?>>()) {
          final members = (g['members']! as List).cast<String>();
          final order = (g['order']! as List).cast<String>();
          final scoresJson = (g['shootoff_scores'] as List?)
              ?.cast<Map<String, Object?>>();
          final phases = p.shootoff;
          final badScores =
              scoresJson != null &&
              (g['method'] != 'shootoff' ||
                  !_samePeople(members, [
                    for (final s in scoresJson) s['entry_id']! as String,
                  ]) ||
                  (phases != null &&
                      scoresJson.any(
                        (s) =>
                            boundaryShootoffScoreError(
                              phases,
                              total: s['total']! as int,
                              arrows: (s['arrows'] as List?)?.cast<int>(),
                            ) !=
                            null,
                      )));
          if (!_samePeople(members, order) || badScores) {
            eventFlags.flag(FlagCode.invalidValue, e);
            continue;
          }
          resolutions[g['group_key']! as String] = _Resolution(
            members,
            order,
            scoresJson == null
                ? null
                : {
                    for (final s in scoresJson)
                      s['entry_id']! as String: s['total']! as int,
                  },
          );
        }
    }
  }

  for (final s in ledger.subjects) {
    if (s.conflict) flags.add(StageFlag(FlagCode.scoreConflict, s.subject.key));
    if (s.invalid) flags.add(StageFlag(FlagCode.invalidValue, s.subject.key));
    final v = s.value;
    if (s.submitted && v != null && !isComplete(v, p.arrowsPerEnd)) {
      flags.add(StageFlag(FlagCode.incompleteValue, s.subject.key));
    }
  }
  for (final id in ledger.orphanEventIds) {
    flags.add(StageFlag(FlagCode.invalidValue, id));
  }
  flags.addAll(eventFlags.flags);

  final endValues = <String, List<ScoreValue?>>{};
  final vectors = <String, List<int>>{};
  for (final id in snap.entryIds) {
    final ends = [
      for (var n = 1; n <= p.ends; n++) ledger['end:$id:$n']?.value,
    ];
    endValues[id] = ends;
    vectors[id] = _tiebreak(ends, p.tiebreak);
  }

  // Кто стоит в таблице и кто допущен к отбору (таблица статусов выше).
  bool isRanked(String id) => switch (status[id]!) {
    EntryStatus.active || EntryStatus.withdrawn => true,
    EntryStatus.dns => false,
    EntryStatus.dsq => snap.dsqEffect == DsqEffect.forfeitRemaining,
  };
  bool eligible(String id) => status[id] == EntryStatus.active;

  final ranked = stableSorted(
    snap.entryIds.where(isRanked),
    (a, b) => compareIntLists(vectors[b]!, vectors[a]!),
  );

  final n = snap.advanceCount;
  final order = <String>[];
  final position = <String, int>{};
  final groupOf = <String, TieGroup>{};
  final eligibleStartOf = <String, int>{};
  final eligibleCountOf = <String, int>{};
  final tieGroups = <TieGroup>[];
  var eligibleBefore = 0;
  var i = 0;
  while (i < ranked.length) {
    var j = i + 1;
    while (j < ranked.length &&
        compareIntLists(vectors[ranked[i]]!, vectors[ranked[j]]!) == 0) {
      j++;
    }
    final members = ranked.sublist(i, j);
    final start = i + 1;
    final eligibleCount = members.where(eligible).length;
    final eligibleStart = eligibleBefore + 1;
    if (members.length == 1) {
      order.add(members.single);
      position[members.single] = start;
    } else {
      final key = 'tb:${vectors[members.first]!.join(',')}';
      final needs = n != null && eligibleCount >= 2 && eligibleStart <= n;
      final res = resolutions[key];
      final String state;
      if (res != null &&
          _samePeople(res.members, members) &&
          res.consistentWithScores) {
        state = 'resolved';
        for (var k = 0; k < res.order.length; k++) {
          order.add(res.order[k]);
          position[res.order[k]] = start + k;
        }
      } else {
        if (res == null) {
          state = needs ? 'unresolved' : 'not_needed';
        } else if (!_samePeople(res.members, members)) {
          state = 'stale';
        } else {
          state = 'contradicted';
        }
        for (final m in members) {
          order.add(m);
          position[m] = start;
        }
        if (state == 'contradicted') {
          // Запись противоречит сама себе — флаг независимо от отбора.
          flags.add(StageFlag(FlagCode.tieOrderContradictsScore, key));
        } else if (needs) {
          flags.add(
            StageFlag(
              state == 'stale'
                  ? FlagCode.tieResolutionStale
                  : FlagCode.tieUnresolved,
              key,
            ),
          );
        }
      }
      final group = TieGroup(
        key: key,
        members: members,
        startPosition: start,
        needsResolution: needs,
        state: state,
      );
      tieGroups.add(group);
      eligibleStartOf[key] = eligibleStart;
      eligibleCountOf[key] = eligibleCount;
      for (final m in members) {
        groupOf[m] = group;
      }
    }
    eligibleBefore += eligibleCount;
    i = j;
  }

  // Граница отбора и посев — только по допущенным: снявшегося заменяет следующий.
  final eligibleOrder = [
    for (final id in order)
      if (eligible(id)) id,
  ];
  final eligibleRank = {
    for (var k = 0; k < eligibleOrder.length; k++) eligibleOrder[k]: k + 1,
  };

  bool qualified(String id) {
    if (n == null || !eligible(id)) return false;
    final g = groupOf[id];
    if (g != null && g.state != 'resolved' && g.needsResolution) {
      return eligibleStartOf[g.key]! + eligibleCountOf[g.key]! - 1 <= n;
    }
    return eligibleRank[id]! <= n;
  }

  StandingRow row(String id, {required bool inTable}) => StandingRow(
    entryId: id,
    status: status[id]!,
    position: inTable ? position[id] : null,
    total: vectors[id]!.isEmpty ? 0 : vectors[id]!.first,
    tiebreak: vectors[id]!,
    ends: [for (final v in endValues[id]!) v?.total],
    tieGroupKey: inTable ? groupOf[id]?.key : null,
    qualified: inTable && qualified(id),
  );

  final standings = [
    for (final id in order) row(id, inTable: true),
    for (final id in snap.entryIds)
      if (!isRanked(id)) row(id, inTable: false),
  ];
  final allFlags = sortedFlags(flags);
  return QualificationState(
    standings: standings,
    tieGroups: tieGroups,
    flags: allFlags,
    seeds: n != null && allFlags.isEmpty
        ? eligibleOrder.take(n).toList()
        : null,
    ledger: ledger,
  );
}

/// Диагностика флага `invalid_value` на `tie.resolved`: почему счёт
/// перестрелки на границе отбора (элемент `shootoff_scores`) не укладывается
/// в фазы [phases] (`QualificationParams.shootoff`); `null` — укладывается.
/// Свёртка ставит только флаг; причину по этой функции показывают люди и
/// импорт (отчёт). Счёт — сумма стрел перестрелки, `arrows` — они же по
/// порядку.
///
/// Принимаемые формы `arrows` (значение каждой стрелы — по её фазе, как в
/// дуэли):
/// - с первой стрелы фазы 1 подряд по фазам;
/// - с первой стрелы любой более поздней стрелковой фазы (записан только
///   поздний этап перестрелки).
/// Если цепочка кончается стрелковой фазой (Жамбы, ответ владельца 2: при
/// новом равенстве — ещё окно), стрелы за концом цепочки — повторы
/// последней фазы: их число и итог не ограничены. Если цепочка кончается
/// решающей фазой (closest_to_center: замер или судья) или пуста, после неё
/// никто не стреляет: итог не больше суммы максимумов стрелковых фаз, стрел
/// не больше, чем в них.
///
/// Причины:
/// - `shootoff_total_exceeds_phases` — итог больше предела (только у цепочки
///   без повторов);
/// - `shootoff_total_mismatch` — `arrows` есть, но их сумма не равна итогу;
/// - `shootoff_arrows_exceed_phases` — стрел больше, чем помещается в
///   цепочку без повторов при любом начале;
/// - `shootoff_arrow_value_not_allowed` — ни при одном начале значения не
///   подходят своим фазам.
String? boundaryShootoffScoreError(
  List<ShootoffPhase> phases, {
  required int total,
  List<int>? arrows,
}) {
  final arrowPhases = [
    for (final p in phases)
      if (p is ArrowsPhase) p,
  ];
  final repeats = phases.isNotEmpty && phases.last is ArrowsPhase;
  if (!repeats) {
    var maxTotal = 0;
    for (final p in arrowPhases) {
      maxTotal += p.maxTotal;
    }
    if (total > maxTotal) return 'shootoff_total_exceeds_phases';
  }
  if (arrows == null) return null;
  var sum = 0;
  for (final a in arrows) {
    sum += a;
  }
  if (sum != total) return 'shootoff_total_mismatch';

  // Прочтение с начала фазы [start]: null — подходит, иначе причина.
  String? readFrom(int start) {
    final allowed = <List<int>>[
      for (final p in arrowPhases.skip(start))
        for (var i = 0; i < p.arrows; i++) p.arrowValues,
    ];
    if (arrows.length > allowed.length && !repeats) {
      return 'shootoff_arrows_exceed_phases';
    }
    for (var i = 0; i < arrows.length; i++) {
      final values = i < allowed.length
          ? allowed[i]
          : arrowPhases.last.arrowValues;
      if (!values.contains(arrows[i])) {
        return 'shootoff_arrow_value_not_allowed';
      }
    }
    return null;
  }

  if (arrowPhases.isEmpty) {
    return arrows.isEmpty ? null : 'shootoff_arrows_exceed_phases';
  }
  final first = readFrom(0);
  if (first == null) return null;
  for (var start = 1; start < arrowPhases.length; start++) {
    if (readFrom(start) == null) return null;
  }
  return first;
}

final class _Resolution {
  final List<String> members;
  final List<String> order;

  /// entry_id → счёт перестрелки из shootoff_scores; null — счёт не записан.
  final Map<String, int>? scores;
  const _Resolution(this.members, this.order, this.scores);

  /// Никто не стоит выше участника с бо́льшим счётом (равный — любой порядок).
  bool get consistentWithScores {
    final s = scores;
    if (s == null) return true;
    for (var k = 1; k < order.length; k++) {
      if (s[order[k]]! > s[order[k - 1]]!) return false;
    }
    return true;
  }
}
