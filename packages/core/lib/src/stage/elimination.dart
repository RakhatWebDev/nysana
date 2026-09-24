import '../bracket/structure.dart';
import '../events/event.dart';
import '../formats/bracket_params.dart';
import '../scoring/event_order.dart';
import '../scoring/ledger.dart';
import '../scoring/subject.dart';
import 'annulment.dart';
import 'entry_status.dart';
import 'flags.dart';
import 'match_state.dart';

final class EliminationSnapshot {
  final String stageId;
  final BracketParams params;
  final int size;
  final List<String?> seeds;
  final Map<String, String> matchSlots;
  const EliminationSnapshot({
    required this.stageId,
    required this.params,
    required this.size,
    required this.seeds,
    required this.matchSlots,
  });
}

final class BracketMatch {
  final String matchId;
  final MatchSlot slot;
  final String? entry1;
  final String? entry2;
  final MatchResult result;
  const BracketMatch(
    this.matchId,
    this.slot,
    this.entry1,
    this.entry2,
    this.result,
  );

  String? get winner => switch (result.winnerSide) {
    1 => entry1,
    2 => entry2,
    _ => null,
  };

  /// Проигравший решённого матча; null для bye и несыгранного.
  String? get loser => switch (result.winnerSide) {
    1 => entry2,
    2 => entry1,
    _ => null,
  };

  Map<String, Object?> toJson() => {
    'match_id': matchId,
    'slot': slot.key,
    'entry1': entry1,
    'entry2': entry2,
    'result': result.toJson(),
  };
}

final class EliminationState {
  final BracketStructure structure;
  final List<BracketMatch> matches;
  final List<StageFlag> flags;
  final List<StageFlag> notes;
  final Map<String, EntryStatus> statuses;
  final SubjectLedger ledger;
  const EliminationState({
    required this.structure,
    required this.matches,
    required this.flags,
    required this.notes,
    required this.statuses,
    required this.ledger,
  });

  BracketMatch bySlot(String key) =>
      matches.firstWhere((m) => m.slot.key == key);

  Map<String, Object?> toJson() => {
    'matches': [for (final m in matches) m.toJson()],
    'flags': [for (final f in flags) f.toJson()],
    'notes': [for (final n in notes) n.toJson()],
  };
}

EliminationState foldElimination(
  EliminationSnapshot snap,
  Iterable<Event> events,
) {
  final structure = BracketStructure(
    snap.size,
    thirdPlace: snap.params.thirdPlace,
  );
  final slotToMatch = {for (final e in snap.matchSlots.entries) e.value: e.key};
  for (final s in structure.slots) {
    if (!slotToMatch.containsKey(s.key)) {
      throw ArgumentError('snapshot has no match for slot ${s.key}');
    }
  }
  final seeds = List<String?>.generate(
    snap.size,
    (i) => i < snap.seeds.length ? snap.seeds[i] : null,
  );
  final status = {
    for (final s in seeds)
      if (s != null) s: EntryStatus.active,
  };
  bool knownMatch(String m) => snap.matchSlots.containsKey(m);

  final ledger = SubjectLedger(
    matchValueValidator(snap.params.match, snap.matchSlots.keys.toSet()),
  );
  final flags = <StageFlag>[];
  final eventFlags = EventKeyedFlags();
  final overrides = <String, String?>{};
  // Действующие match.completed матча в порядке свёртки: id → effective_at.
  final completed = <String, Map<String, int>>{};
  final measured = <String, Map<int, (int, String)>>{};
  final judged = <String, (int, String)>{};
  final legacy = <String, String>{};
  // eventId → matchId для событий, которые может снять score.voided.
  final matchEventOf = <String, String>{};

  final ordered = orderEvents(events.where((e) => e.stageId == snap.stageId));
  final annulments = StageAnnulments.of(ordered);
  for (final e in ordered) {
    // Аннулированное решение этапа — как отсутствующее; аннулирующий void
    // в книгу значений не идёт (§2.6).
    if (annulments.skips(e)) continue;
    final p = e.payload;
    switch (e.type) {
      case 'score.entered' || 'score.submitted' || 'score.corrected':
        ledger.apply(e);
      case 'score.voided':
        final target = e.supersedesEventId;
        final m = matchEventOf[target];
        if (eventFlags.absorbVoid(e)) {
          // Снят флаг invalid_value события с неизвестной ссылкой.
        } else if (m == null) {
          ledger.apply(e);
        } else {
          completed[m]?.remove(target);
          measured[m]?.removeWhere((_, v) => v.$2 == target);
          if (judged[m]?.$2 == target) judged.remove(m);
          // Как в книге: сам void регистрируется за матчем, поэтому
          // повторный void и void-of-void — no-op, а не сирота.
          matchEventOf[e.eventId] = m;
        }
      case 'match.completed':
        final m = p['match_id']! as String;
        if (!knownMatch(m)) {
          eventFlags.flag(FlagCode.invalidValue, e);
        } else {
          (completed[m] ??= {})[e.eventId] = e.effectiveAtMs;
          matchEventOf[e.eventId] = m;
        }
      case 'shootoff.measured':
        final m = p['match_id']! as String;
        if (!knownMatch(m)) {
          eventFlags.flag(FlagCode.invalidValue, e);
        } else {
          (measured[m] ??= {})[p['side']! as int] = (
            p['distance_mm']! as int,
            e.eventId,
          );
          matchEventOf[e.eventId] = m;
        }
      case 'shootoff.judged':
        final m = p['match_id']! as String;
        if (!knownMatch(m)) {
          eventFlags.flag(FlagCode.invalidValue, e);
        } else {
          judged[m] = (p['winner_side']! as int, e.eventId);
          matchEventOf[e.eventId] = m;
        }
      case 'match.legacy_result':
        final m = p['match_id']! as String;
        if (!knownMatch(m)) {
          eventFlags.flag(FlagCode.invalidValue, e);
        } else {
          legacy[m] = p['winner_entry_id']! as String;
        }
      case 'entry.status_changed':
        final id = p['entry_id']! as String;
        if (status.containsKey(id)) {
          status[id] = EntryStatus.parse(p['status']! as String);
        } else {
          eventFlags.flag(FlagCode.invalidValue, e);
        }
      case 'bracket.override':
        final m = p['match_id']! as String;
        final who = p['entry_id'] as String?;
        if (!knownMatch(m) || (who != null && !status.containsKey(who))) {
          eventFlags.flag(FlagCode.invalidValue, e);
        } else {
          overrides['$m:${p['side']}'] = who;
        }
      case 'seed.swapped':
        final a = p['seed_a']! as int;
        final b = p['seed_b']! as int;
        if (a < 1 || b < 1 || a > snap.size || b > snap.size) {
          eventFlags.flag(FlagCode.invalidValue, e);
        } else {
          final t = seeds[a - 1];
          seeds[a - 1] = seeds[b - 1];
          seeds[b - 1] = t;
        }
    }
  }

  for (final s in ledger.subjects) {
    if (s.conflict) flags.add(StageFlag(FlagCode.scoreConflict, s.subject.key));
    if (s.invalid) flags.add(StageFlag(FlagCode.invalidValue, s.subject.key));
  }
  for (final id in ledger.orphanEventIds) {
    flags.add(StageFlag(FlagCode.invalidValue, id));
  }
  flags.addAll(eventFlags.flags);

  Set<String> scoredEntries(String matchId, int side) => {
    for (final s in ledger.subjects)
      if (switch (s.subject) {
        RoundSubject(matchId: final m, side: final sd) ||
        ShootoffSubject(
          matchId: final m,
          side: final sd,
        ) => m == matchId && sd == side,
        EndSubject() => false,
      })
        ...s.entryIds,
  };

  final bySlot = <String, BracketMatch>{};
  final notes = <StageFlag>[];
  bool resolved(BracketMatch m) =>
      m.result.status == 'decided' || m.result.status == 'void';
  for (final slot in structure.slots) {
    final matchId = slotToMatch[slot.key]!;
    final who = <int, String?>{};
    var sidePending = false;
    for (final side in const [1, 2]) {
      // Слоты идут по кругам, поэтому матч-источник уже посчитан.
      final (computed, sourcePending) = switch (structure.feed(slot, side)) {
        SeedFeed(:final seed) => (seeds[seed - 1], false),
        WinnerFeed(:final from) => (
          bySlot[from.key]!.winner,
          !resolved(bySlot[from.key]!),
        ),
        LoserFeed(:final from) => (
          bySlot[from.key]!.loser,
          !resolved(bySlot[from.key]!),
        ),
      };
      final scored = scoredEntries(matchId, side);
      final key = '$matchId:$side';
      final String? occupant;
      if (overrides.containsKey(key)) {
        occupant = overrides[key];
      } else if (scored.length == 1 && scored.first != computed) {
        occupant = scored.first;
      } else {
        occupant = computed;
      }
      // Конфликт сверяется с «законным» участником: override, а без него —
      // расчётным. Прилипший по очкам участник без override — конфликт
      // (без тихой перезаписи, но и без тихого принятия).
      final lawful = overrides.containsKey(key) ? occupant : computed;
      if (scored.isNotEmpty &&
          !(scored.length == 1 && scored.first == lawful)) {
        flags.add(StageFlag(FlagCode.bracketConflict, key));
      }
      if (occupant == null && sourcePending && !overrides.containsKey(key)) {
        sidePending = true;
      }
      who[side] = occupant;
    }
    bool available(String? id) =>
        id != null && status[id] == EntryStatus.active;
    final done = completed[matchId];
    final inForce = done == null || done.isEmpty ? null : done.entries.last;
    final result = decideMatch(
      MatchInputs(
        matchId: matchId,
        entry1: who[1],
        entry2: who[2],
        available1: available(who[1]),
        available2: available(who[2]),
        sidePending: sidePending,
        measuredMm: {
          for (final e in (measured[matchId] ?? {}).entries) e.key: e.value.$1,
        },
        judgedWinnerSide: judged[matchId]?.$1,
        legacyWinnerEntry: legacy[matchId],
        // Действует последнее не аннулированное match.completed (§2.5).
        completedEventId: inForce?.key,
        completedAtMs: inForce?.value,
      ),
      snap.params.match,
      ledger,
    );
    flags.addAll(result.flags);
    notes.addAll(result.notes);
    bySlot[slot.key] = BracketMatch(matchId, slot, who[1], who[2], result);
  }

  // Один участник не может занимать два живых слота: два матча одного круга
  // или одновременно финал и бой за 3-е (override или «прилипание» по очкам).
  final seenInRound = <int, Set<String>>{};
  for (final m in bySlot.values) {
    if (m.slot.third) continue;
    final seen = seenInRound[m.slot.round] ??= {};
    for (final id in [m.entry1, m.entry2].whereType<String>()) {
      if (!seen.add(id)) {
        flags.add(StageFlag(FlagCode.bracketConflict, 'entry:$id'));
      }
    }
  }
  if (structure.thirdPlace && structure.rounds >= 2) {
    final fin = bySlot['r${structure.rounds}:p1']!;
    final third = bySlot[MatchSlot.thirdPlace.key]!;
    final inFinal = {fin.entry1, fin.entry2}.whereType<String>().toSet();
    for (final id in {third.entry1, third.entry2}.whereType<String>()) {
      if (inFinal.contains(id)) {
        flags.add(StageFlag(FlagCode.bracketConflict, 'entry:$id'));
      }
    }
  }

  return EliminationState(
    structure: structure,
    matches: [for (final s in structure.slots) bySlot[s.key]!],
    flags: sortedFlags(flags),
    notes: sortedFlags(notes),
    statuses: status,
    ledger: ledger,
  );
}
