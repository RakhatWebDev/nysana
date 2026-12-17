import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

import '../../support/app_harness.dart';

const _slug = 'altyn-orda-demo';

const _profile = Profile(
  personId: 'p1',
  nysanaNo: 10001,
  names: PersonNames(
    base: NameForm(familyName: 'Сапаров', givenName: 'Арман'),
  ),
);

FakeCompetitionsRepository _repo({String? alias}) => FakeCompetitionsRepository(
  tournaments: [sampleTournament()],
  votes: {
    'm-f': const MatchVotes(matchId: 'm-f', votes1: 1, open: true, points: 3),
  },
  alias: alias,
  predictors: {
    't-1': const [
      PredictorRow(
        rank: 1,
        alias: 'Беркут',
        points: 5,
        correct: 2,
        decided: 3,
        votes: 4,
        isMe: true,
      ),
      PredictorRow(
        rank: 2,
        alias: 'Сұңқар',
        points: 2,
        correct: 1,
        decided: 3,
        votes: 3,
      ),
    ],
  },
);

void main() {
  testWidgets('the first vote asks a pseudonym, then shows the shares', (
    tester,
  ) async {
    final repo = _repo();
    await pumpApp(
      tester,
      id: FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
      ),
      competitions: repo,
      location: '/match/$_slug/m-f',
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('vote-2')), 200);
    expect(find.text('Кто победит?'), findsOneWidget);
    expect(find.text('За верный прогноз — 3 оч.'), findsOneWidget);
    // Before the own vote: no percentages.
    expect(find.byKey(const ValueKey('vote-share-1')), findsNothing);

    await tester.ensureVisible(find.byKey(const ValueKey('vote-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vote-2')));
    await tester.pumpAndSettle();
    expect(find.text('Ваше имя в таблице прогнозистов'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('alias-field')), 'Беркут');
    await tester.tap(find.byKey(const ValueKey('alias-save')));
    await tester.pumpAndSettle();

    expect(repo.alias, 'Беркут');
    expect(repo.votes['m-f']!.myEntry, 'p-1');
    expect(find.text('50%'), findsNWidgets(2));
    expect(find.text('Ваш голос'), findsOneWidget);
    expect(find.text('Голосов: 2'), findsOneWidget);

    // The vote changes until the first score.
    await tester.tap(find.byKey(const ValueKey('vote-change')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vote-1')));
    await tester.pumpAndSettle();
    expect(repo.votes['m-f']!.myEntry, 'p-2');
    expect(find.text('100%'), findsOneWidget);
  });

  testWidgets('a closed vote says so', (tester) async {
    final repo = _repo(alias: 'Беркут')..voteError = VoteError.closed;
    await pumpApp(
      tester,
      id: FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
      ),
      competitions: repo,
      location: '/match/$_slug/m-f',
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('vote-1')), 200);
    await tester.tap(find.byKey(const ValueKey('vote-1')));
    await tester.pumpAndSettle();
    expect(find.text('Голосование по этому матчу уже закрыто'), findsOneWidget);
  });

  testWidgets('a guest is asked to sign in', (tester) async {
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: _repo(),
      location: '/match/$_slug/m-f',
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('vote-sign-in')),
      200,
    );
    await tester.tap(find.byKey(const ValueKey('vote-sign-in')));
    await tester.pumpAndSettle();
    expect(app.location, '/sign-in');
  });

  testWidgets('the bracket invites to vote; the predictors table', (
    tester,
  ) async {
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: _repo(),
      location: '/tournaments/$_slug',
    );
    await tester.pumpAndSettle();
    expect(find.text('Кто победит? Голосуйте'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('open-predictors')));
    await tester.pumpAndSettle();
    expect(app.location, '/tournaments/$_slug/predictors');
    expect(find.text('Беркут · Вы'), findsOneWidget);
    expect(find.text('Сұңқар'), findsOneWidget);
    expect(find.text('Угадано 2 из 3 · голосов: 4'), findsOneWidget);
  });
}
