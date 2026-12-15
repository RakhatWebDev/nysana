import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

/// 2 подхода по 2 стрелы, попадание 1 / промах 0.
const params = RoundRobinParams(
  match: MatchSetsParams(
    ends: 2,
    arrowsPerEnd: 2,
    arrowValues: [0, 1],
    input: 'per_arrow',
    entryMode: 'single',
  ),
);

const entries = ['a', 'b', 'c', 'd'];

/// Матчи этапа по расписанию: id = t<тур>p<позиция>.
Map<String, (int, int)> matchTable(List<String> es) => {
  for (final f in roundRobinSchedule(es))
    't${f.tour}p${f.pairIndex + 1}': (f.tour, f.pairIndex + 1),
};

LeagueState fold(List<Event> events, {List<String> es = entries}) => foldLeague(
  LeagueSnapshot(
    stageId: 'stage-1',
    params: params,
    entries: es,
    matches: matchTable(es),
  ),
  events,
);

String idOf(String x, String y) {
  for (final f in roundRobinSchedule(entries)) {
    if ((f.entry1 == x && f.entry2 == y) || (f.entry1 == y && f.entry2 == x)) {
      return 't${f.tour}p${f.pairIndex + 1}';
    }
  }
  throw StateError('no match $x-$y');
}

/// Матч [x]–[y] со счётом подходов: ends[i] = (стрел x, стрел y).
List<Event> play(
  EventBuilder b,
  String x,
  String y,
  List<(int, int)> ends, {
  bool complete = true,
}) {
  final id = idOf(x, y);
  final f = roundRobinSchedule(
    entries,
  ).firstWhere((f) => 't${f.tour}p${f.pairIndex + 1}' == id);
  final xIs1 = f.entry1 == x;
  List<int> arrows(int hits) => [for (var i = 0; i < 2; i++) i < hits ? 1 : 0];
  return [
    for (var r = 0; r < ends.length; r++) ...[
      ...b.round(
        id,
        r + 1,
        1,
        f.entry1,
        arrows(xIs1 ? ends[r].$1 : ends[r].$2),
      ),
      ...b.round(
        id,
        r + 1,
        2,
        f.entry2,
        arrows(xIs1 ? ends[r].$2 : ends[r].$1),
      ),
    ],
    if (complete) b.matchCompleted(id),
  ];
}

List<Object?> table(LeagueState s) => [
  for (final r in s.standing) [r.entryId, r.place, r.points, r.sets, r.hits],
];

void main() {
  test('schedule comes from the stage.started order; nothing played', () {
    final s = fold(const []);
    expect(s.matches, hasLength(6));
    expect(s.matches.every((m) => m.status == 'pending'), isTrue);
    expect(s.flags, isEmpty);
    expect(table(s), [
      ['a', 1, 0, 0, 0],
      ['b', 2, 0, 0, 0],
      ['c', 3, 0, 0, 0],
      ['d', 4, 0, 0, 0],
    ]);
  });

  test('win by sets, draw on level sets, points 3/1/0', () {
    final b = EventBuilder();
    final s = fold([
      // a beats b 2:0 by sets
      ...play(b, 'a', 'b', [(2, 1), (1, 0)]),
      // c and d: one set each → draw
      ...play(b, 'c', 'd', [(2, 0), (0, 1)]),
    ]);
    expect(s.flags, isEmpty);
    final ab = s.matches.firstWhere((m) => m.matchId == idOf('a', 'b'));
    expect(ab.status, 'decided');
    expect(ab.counts, isTrue);
    expect(table(s), [
      ['a', 1, 3, 2, 3],
      ['c', 2, 1, 1, 2],
      ['d', 3, 1, 1, 1],
      ['b', 4, 0, 0, 1],
    ]);
  });

  test('a decided match counts only after match.completed', () {
    final b = EventBuilder();
    final s = fold(play(b, 'a', 'b', [(2, 1), (1, 0)], complete: false));
    final ab = s.matches.firstWhere((m) => m.matchId == idOf('a', 'b'));
    expect(ab.status, 'decided');
    expect(ab.counts, isFalse);
    expect([
      for (final f in s.flags) f.code,
    ], contains(FlagCode.matchCompletionMissing));
    expect(s.standing.first.points, 0);
  });

  test('half-entered match is in progress, completing it is invalid', () {
    final b = EventBuilder();
    final id = idOf('a', 'b');
    final f = roundRobinSchedule(
      entries,
    ).firstWhere((f) => 't${f.tour}p${f.pairIndex + 1}' == id);
    final s = fold([
      ...b.round(id, 1, 1, f.entry1, [1, 1]),
      b.matchCompleted(id),
    ]);
    final m = s.matches.firstWhere((m) => m.matchId == id);
    expect(m.status, 'in_progress');
    expect([
      for (final f in s.flags) f.code,
    ], contains(FlagCode.matchCompletionInvalid));
  });

  test('score entered for the wrong archer is a conflict', () {
    final b = EventBuilder();
    final id = idOf('a', 'b');
    final s = fold([
      ...b.round(id, 1, 1, 'c', [1, 1]),
    ]);
    expect([
      for (final f in s.flags) '${f.code}:${f.ref}',
    ], contains('${FlagCode.bracketConflict}:$id:1'));
  });

  test('arrow value outside the target is invalid', () {
    final b = EventBuilder();
    final id = idOf('a', 'b');
    final f = roundRobinSchedule(
      entries,
    ).firstWhere((f) => 't${f.tour}p${f.pairIndex + 1}' == id);
    final s = fold([
      ...b.round(id, 1, 1, f.entry1, [5, 1]),
    ]);
    expect([for (final f in s.flags) f.code], contains(FlagCode.invalidValue));
  });

  test('withdrawn archer: open matches void, out of the table', () {
    final b = EventBuilder();
    final s = fold([
      ...play(b, 'a', 'b', [(2, 1), (1, 0)]),
      b.statusChanged('b', 'withdrawn'),
    ]);
    final open = s.matches.where(
      (m) => m.fixture.entry1 == 'b' || m.fixture.entry2 == 'b',
    );
    expect(open.where((m) => m.status == 'void'), hasLength(2));
    expect(open.where((m) => m.counts), hasLength(1));
    expect([for (final r in s.standing) r.entryId], ['a', 'c', 'd']);
    expect(s.standing.first.points, 3);
  });

  test('finished when every match is completed', () {
    final b = EventBuilder();
    final events = <Event>[];
    for (final f in roundRobinSchedule(entries)) {
      events.addAll(play(b, f.entry1, f.entry2, [(2, 0), (2, 0)]));
    }
    final s = fold(events);
    expect(s.finished, isTrue);
    expect(s.flags, isEmpty);
  });

  test('missing match row is a broken snapshot', () {
    final table = matchTable(entries)..remove('t1p1');
    expect(
      () => foldLeague(
        LeagueSnapshot(
          stageId: 'stage-1',
          params: params,
          entries: entries,
          matches: table,
        ),
        const [],
      ),
      throwsArgumentError,
    );
  });
}
