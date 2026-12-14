import 'diary.dart';
import 'match.dart';
import 'routine.dart';

/// Счёт доигранных матчей (волна 2, часть 4: карточка «Матчи»).
///
/// «После 1-го подхода» — разница после первого подхода вместе со
/// стартовой разницей виртуального соперника: так видно, как часто
/// отыгрываешься и как часто удерживаешь ведение.
final class MatchCounts {
  const MatchCounts({
    this.wins = 0,
    this.losses = 0,
    this.trailedAfterFirst = 0,
    this.comebacks = 0,
    this.ledAfterFirst = 0,
    this.heldLeads = 0,
    this.topTag,
  });

  final int wins;
  final int losses;

  /// Отставал после первого подхода / из них выиграл.
  final int trailedAfterFirst;
  final int comebacks;

  /// Вёл после первого подхода / из них выиграл.
  final int ledAfterFirst;
  final int heldLeads;

  /// Самый частый тег разбора «Где поплыл?»; разборов нет — `null`.
  final String? topTag;

  int get matches => wins + losses;
}

/// [MatchCounts] всех матчей и отдельно живых и виртуальных.
final class MatchStats extends MatchCounts {
  const MatchStats({
    super.wins,
    super.losses,
    super.trailedAfterFirst,
    super.comebacks,
    super.ledAfterFirst,
    super.heldLeads,
    super.topTag,
    this.live = const MatchCounts(),
    this.virtual = const MatchCounts(),
  });

  final MatchCounts live;
  final MatchCounts virtual;
}

/// Статистика доигранных матчей из [sessions]; не доигранные не считаются.
MatchStats computeMatchStats(List<TrainingSessionView> sessions) {
  final all = _Tally();
  final live = _Tally();
  final virtual = _Tally();
  for (final s in sessions) {
    if (s.session.statsHidden) continue;
    for (final b in s.blocks) {
      if (b.kind != BlockKind.match) continue;
      final score = matchScore(b);
      if (!score.finished) continue;
      final first = b.ends.isEmpty
          ? b.startDiff
          : b.ends.first.points - b.ends.first.opponentPoints + b.startDiff;
      final won = score.winner == MatchSide.me;
      for (final t in [
        all,
        if (b.opponentKind == OpponentKind.virtual) virtual else live,
      ]) {
        t.add(won: won, first: first, tags: b.reflectionTags);
      }
    }
  }
  final a = all.counts();
  return MatchStats(
    wins: a.wins,
    losses: a.losses,
    trailedAfterFirst: a.trailedAfterFirst,
    comebacks: a.comebacks,
    ledAfterFirst: a.ledAfterFirst,
    heldLeads: a.heldLeads,
    topTag: a.topTag,
    live: live.counts(),
    virtual: virtual.counts(),
  );
}

final class _Tally {
  int wins = 0;
  int losses = 0;
  int trailed = 0;
  int comebacks = 0;
  int led = 0;
  int held = 0;
  final tags = <String, int>{};

  void add({
    required bool won,
    required int first,
    required List<String> tags,
  }) {
    won ? wins++ : losses++;
    if (first < 0) {
      trailed++;
      if (won) comebacks++;
    } else if (first > 0) {
      led++;
      if (won) held++;
    }
    for (final t in tags) {
      this.tags[t] = (this.tags[t] ?? 0) + 1;
    }
  }

  MatchCounts counts() {
    String? top;
    // Равные — по порядку тегов на экране.
    for (final t in matchReflectionTags) {
      final c = tags[t] ?? 0;
      if (c > 0 && (top == null || c > tags[top]!)) top = t;
    }
    return MatchCounts(
      wins: wins,
      losses: losses,
      trailedAfterFirst: trailed,
      comebacks: comebacks,
      ledAfterFirst: led,
      heldLeads: held,
      topTag: top,
    );
  }
}

/// Строка журнала тренировок.
sealed class JournalEntry {
  const JournalEntry(this.at);

  /// Когда: начало тренировки или день упражнения.
  final DateTime at;
}

/// Тренировка: самочувствие до и после, стрелы, заметка.
final class JournalSession extends JournalEntry {
  JournalSession(this.view) : super(view.session.startedAt);

  final TrainingSessionView view;
}

/// Матч тренировки с разбором; идёт сразу после своей тренировки.
final class JournalMatch extends JournalEntry {
  JournalMatch(this.session, this.block) : super(session.session.startedAt);

  final TrainingSessionView session;
  final TrainingBlockInfo block;
}

/// Упражнение библиотеки, отмеченное «Сделал».
final class JournalDrill extends JournalEntry {
  JournalDrill(this.drill) : super(drill.doneOn);

  final DrillLogEntry drill;
}

/// Журнал: тренировки (за каждой — её матчи) и упражнения, новые первыми.
List<JournalEntry> journalEntries(
  List<TrainingSessionView> sessions,
  List<DrillLogEntry> drills,
) {
  final groups = <List<JournalEntry>>[
    for (final s in sessions)
      [
        JournalSession(s),
        for (final b in s.blocks)
          if (b.kind == BlockKind.match) JournalMatch(s, b),
      ],
    for (final d in drills) [JournalDrill(d)],
  ]..sort((a, b) => b.first.at.compareTo(a.first.at));
  return [for (final g in groups) ...g];
}
