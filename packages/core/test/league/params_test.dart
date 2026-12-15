import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

Map<String, Object?> league({
  Map<String, Object?>? points,
  String entryMode = 'single',
  int ends = 5,
}) => {
  'match': {
    'format': 'match.sets@1',
    'params': {
      'ends': ends,
      'arrows_per_end': 5,
      'arrow_values': [0, 1],
      'input': 'end_total',
      'entry_mode': entryMode,
    },
  },
  'points': points ?? {'win': 3, 'draw': 1, 'loss': 0},
};

void main() {
  test('a Jamby league (5 x 5, 3/1/0) parses', () {
    final r = parseRoundRobinParams(league());
    expect(r, isA<ParamsOk<RoundRobinParams>>());
    final p = (r as ParamsOk<RoundRobinParams>).value;
    expect(p.match.ends, 5);
    expect(p.match.maxEndTotal, 5);
    expect((p.points.win, p.points.draw, p.points.loss), (3, 1, 0));
  });

  test('points must keep win > draw >= loss', () {
    final r = parseRoundRobinParams(
      league(points: {'win': 1, 'draw': 1, 'loss': 0}),
    );
    expect(
      (r as ParamsInvalid<RoundRobinParams>).errors.single.path,
      r'$.points',
    );
  });

  test('double entry is after v1', () {
    final r = parseRoundRobinParams(league(entryMode: 'double'));
    expect(
      (r as ParamsInvalid<RoundRobinParams>).errors.single.code,
      'not_enabled_in_v1',
    );
  });

  test('schema errors come first', () {
    expect(
      parseRoundRobinParams(<String, Object?>{'match': <String, Object?>{}}),
      isA<ParamsInvalid<RoundRobinParams>>(),
    );
    expect(
      parseRoundRobinParams(league(ends: 0)),
      isA<ParamsInvalid<RoundRobinParams>>(),
    );
  });

  test('sets: equal ends go to nobody; outcome by sets, not hits', () {
    expect(setsWon([(5, 0), (0, 1), (0, 1), (0, 1), (2, 2)]), (1, 3));
    expect(setsOutcome([(5, 0), (0, 1), (0, 1), (0, 1), (0, 1)]), -1);
    expect(setsOutcome([(1, 1), (2, 2)]), 0);
  });

  test('custom points are used in the table and in head-to-head', () {
    final rows = leagueStanding(
      entries: const ['a', 'b'],
      matches: const [
        LeagueMatchInput(
          matchId: 'm',
          entry1: 'a',
          entry2: 'b',
          ends: [(1, 0)],
          completed: true,
        ),
      ],
      points: const LeaguePoints(win: 2, draw: 1, loss: 0),
    );
    expect([for (final r in rows) (r.entryId, r.points)], [('a', 2), ('b', 0)]);
  });

  test('a league discipline parses; match.sets is allowed there', () {
    final r = parseDisciplineParams({
      'stages': [
        {'format': 'league.round_robin@1', 'params': league()},
      ],
    });
    expect(r, isA<ParamsOk<DisciplineParams>>());
    final d = (r as ParamsOk<DisciplineParams>).value;
    expect(d.league, isNotNull);
    expect(d.qualificationOrNull, isNull);
    expect(() => d.qualification, throwsStateError);
  });

  test('a league has exactly one stage', () {
    final r = parseDisciplineParams({
      'stages': [
        {'format': 'league.round_robin@1', 'params': league()},
        {'format': 'league.round_robin@1', 'params': league()},
      ],
    });
    expect(r, isA<ParamsInvalid<DisciplineParams>>());
  });
}
