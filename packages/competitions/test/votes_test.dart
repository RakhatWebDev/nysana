import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';

void main() {
  final ru = lookupNysanaCompetitionsLocalizations(const Locale('ru'));

  test('shares sum to 100; none without votes', () {
    const v = MatchVotes(matchId: 'm', votes1: 2, votes2: 1);
    expect(v.percent1, 67);
    expect(v.percent2, 33);
    expect(const MatchVotes(matchId: 'm').percent1, isNull);
  });

  test('reads the tally', () {
    final v = MatchVotes.fromJson(const {
      'match_id': 'm',
      'votes1': 3,
      'votes2': 1,
      'my_entry': 'e1',
      'open': true,
      'points': 3,
    });
    expect(
      v,
      const MatchVotes(
        matchId: 'm',
        votes1: 3,
        votes2: 1,
        myEntry: 'e1',
        open: true,
        points: 3,
      ),
    );
  });

  test('the bracket line: shares only after the own vote or the close', () {
    const open = MatchVotes(matchId: 'm', votes1: 3, votes2: 1, open: true);
    expect(voteLine(ru, open), 'Кто победит? Голосуйте');
    expect(
      voteLine(
        ru,
        const MatchVotes(
          matchId: 'm',
          votes1: 3,
          votes2: 1,
          myEntry: 'e',
          open: true,
        ),
      ),
      'Голоса: 75% – 25%',
    );
    expect(
      voteLine(ru, const MatchVotes(matchId: 'm', votes1: 3, votes2: 1)),
      'Голоса: 75% – 25%',
    );
    expect(voteLine(ru, const MatchVotes(matchId: 'm')), isNull);
    expect(voteLine(ru, null), isNull);
  });

  test('server refusals', () {
    expect(VoteError.parse('alias_taken'), VoteError.aliasTaken);
    expect(VoteError.parse('vote_invalid'), VoteError.closed);
    expect(VoteError.parse('boom'), VoteError.failed);
  });
}
