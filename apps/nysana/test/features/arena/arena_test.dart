import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/tournaments/arena/arena_repository.dart';
import 'package:nysana/features/tournaments/arena/arena_view.dart';
import 'package:nysana/shared/lessons.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';
import 'package:nysana_id/testing.dart';

import '../../support/app_harness.dart';

class _Video implements ArenaRepository {
  _Video(this.uri);
  Uri? uri;
  int reads = 0;

  @override
  Future<Uri?> video(String tournamentId) async {
    reads++;
    return uri;
  }
}

void main() {
  test('only canonical YouTube links are opened', () {
    expect(
      arenaVideoUri('https://www.youtube.com/watch?v=abcdefghijk'),
      isNotNull,
    );
    for (final bad in [
      null,
      'javascript:alert(1)',
      'http://www.youtube.com/watch?v=abcdefghijk',
      'https://www.youtube.com.evil.test/watch?v=abcdefghijk',
      'https://www.youtube.com/watch?v=abcdefghijk&redirect=bad',
    ]) {
      expect(arenaVideoUri(bad), isNull);
    }
  });

  test('live matches first, no cross-program matches or invented scores', () {
    final data = sampleTournament();
    final matches = arenaMatches(data, 'c-puta');
    expect(matches.first.id, 'm-f');
    expect(matches.first.status, MatchStatus.inProgress);
    expect(arenaMatches(data, 'c-qalqan'), isEmpty);
    expect(matches.every((m) => m.entry1 != null && m.entry2 != null), isTrue);
  });

  testWidgets('guest can enter Arena and switch programmes', (tester) async {
    final repo = FakeCompetitionsRepository(tournaments: [sampleTournament()]);
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: repo,
      location: '/arena',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('arena-altyn-orda-demo')));
    await tester.pumpAndSettle();
    expect(app.location, '/arena/altyn-orda-demo');
    expect(find.byKey(const ValueKey('arena-watch')), findsNothing);
    expect(find.byKey(const ValueKey('arena-match-m-f')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('arena-program-c-qalqan')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arena-match-m-f')), findsNothing);
    expect(
      find.text('Поединков с определёнными соперниками пока нет.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('video is rechecked on tap; poll refreshes results', (
    tester,
  ) async {
    final repo = FakeCompetitionsRepository(tournaments: [sampleTournament()]);
    final video = _Video(
      Uri.parse('https://www.youtube.com/watch?v=abcdefghijk'),
    );
    final opened = <Uri>[];
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      competitions: repo,
      location: '/arena/altyn-orda-demo',
      overrides: [
        arenaRepositoryProvider.overrideWithValue(video),
        linkOpenerProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return true;
        }),
      ],
    );
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('arena-watch'));
    expect(button, findsOneWidget);
    final before = video.reads;
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(video.reads, greaterThan(before));
    expect(opened.single, video.uri);
    // Server removes the link before a second tap. Never open stale URL.
    video.uri = null;
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(opened, hasLength(1));
    expect(button, findsNothing);
    final reads = repo.reads;
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(repo.reads, greaterThan(reads));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
