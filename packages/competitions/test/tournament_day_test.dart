import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';

void main() {
  final ru = lookupNysanaCompetitionsLocalizations(const Locale('ru'));

  group('ProgramFormat', () {
    test('maxima from ends, arrows and the best arrow', () {
      final f = ProgramFormat.fromJson(const {
        'competition_id': 'c',
        'qual_ends': 7,
        'qual_arrows': 9,
        'match_rounds': 3,
        'match_arrows': 9,
        'arrow_max': 1,
      });
      expect(f.qualMax, 63);
      expect(f.roundMax, 9);
      expect(
        ProgramFormat.fromJson(const {'competition_id': 'c'}).qualMax,
        isNull,
      );
    });
  });

  group('MatchPreview', () {
    test('reads trophies and meetings, tolerates nulls', () {
      final p = MatchPreview.fromJson(const {
        'side1': {
          'trophies': [
            {
              'kind': 'medal',
              'tournament_id': 't',
              'tournament_slug': 's',
              'tournament_name': {'ru': 'Кубок'},
              'starts_on': '2026-09-11',
              'place': 1,
            },
          ],
        },
        'side2': {'trophies': <Object?>[]},
        'h2h': {
          'played': 2,
          'won1': 1,
          'won2': 1,
          'last': {
            'tournament_slug': 's',
            'tournament_name': {'ru': 'Кубок'},
            'starts_on': '2026-09-11',
            'winner_side': 2,
          },
        },
      });
      expect(p.trophies1.single.place, 1);
      expect(p.trophies2, isEmpty);
      expect(p.headToHead.lastWinnerSide, 2);
      expect(
        headToHeadFact(p),
        const MatchFact(MatchFactKind.headToHead, a: 2, b: 1, c: 1),
      );
      expect(MatchPreview.fromJson(null).headToHead.played, 0);
      expect(headToHeadFact(const MatchPreview()), isNull);
    });
  });

  group('buildMatchCardView', () {
    final data = sampleTournament(finished: true);

    test('the final: paths, accuracy and facts of both sides', () {
      final v = buildMatchCardView(data, 'm-f')!;
      expect(v.label, const FinalRound());
      expect(v.side1.entry!.id, 'p-2');
      expect([for (final s in v.side1.path) s.match.id], ['m-qf1', 'm-sf1']);
      expect([for (final s in v.side2.path) s.match.id], ['m-qf4', 'm-sf2']);
      expect(v.side1.facts, const [
        MatchFact(MatchFactKind.bestQualification),
        MatchFact(MatchFactKind.noRoundLost, a: 6),
        MatchFact(MatchFactKind.perfectRounds, a: 4),
      ]);
      // p-1 lost the 2nd round of the semifinal, so no «without a loss».
      expect(v.side2.facts, const [
        MatchFact(MatchFactKind.perfectRounds, a: 2),
      ]);
      // 300 + 34 of 315 + 9 × 5.
      expect(v.side1.accuracy!.hits, 334);
      expect(v.side1.accuracy!.possible, 360);
      expect(v.side1.accuracy!.percent, 92);
      expect(v.qualificationSize, 8);
    });

    test('a lower seed that beat a higher one', () {
      // p-4 (seed 4) beat p-5 (seed 5) only; make p-5 seed 1 instead.
      final v = buildMatchCardView(data, 'm-qf2')!;
      expect(v.side2.path, isEmpty);
      final sf = buildMatchCardView(data, 'm-sf1')!;
      expect(sf.side2.entry!.id, 'p-4');
      expect(
        sf.side2.facts.where((f) => f.kind == MatchFactKind.beatHigherSeed),
        isEmpty,
      );
    });

    test('the bronze match takes every main match won', () {
      final v = buildMatchCardView(data, 'm-3')!;
      expect(v.label, const BronzeMatch());
      expect([for (final s in v.side1.path) s.match.id], ['m-qf2']);
    });

    test('no format, no accuracy; unknown match, null', () {
      final bare = TournamentData(
        tournament: data.tournament,
        programs: data.programs,
        stages: data.stages,
        entries: data.entries.values.toList(),
        standings: data.standings,
        matches: data.matches,
        finalPlaces: data.finalPlaces,
        loadedAt: data.loadedAt,
      );
      expect(buildMatchCardView(bare, 'm-f')!.side1.accuracy, isNull);
      expect(buildMatchCardView(data, 'nope'), isNull);
    });
  });

  group('buildPerformanceStory', () {
    final data = sampleTournament(finished: true);
    PerformanceStory? story(String entry) =>
        buildPerformanceStory(data, buildMyTournament(data, {entry}).single);

    test('silver: rounds won and the lost final', () {
      final s = story('p-1')!;
      expect(s.place, 2);
      expect(s.wonRounds, const [FractionRound(4), SemifinalRound()]);
      expect(s.ending, isA<LostEnding>());
      expect(s.bestRound, 5);
      expect(s.roundMax, 5);
      expect(
        storyText(ru, s),
        'Квалификация 293 из 315, 2-е место. Победы: 1/4 финала, '
        'Полуфинал. Поражение: Финал. Итог — 2-е место.',
      );
    });

    test('bronze', () {
      final s = story('p-3')!;
      expect(s.ending, isA<BronzeEnding>());
      expect(storyText(ru, s), contains('Победа в матче за 3-е место.'));
    });

    test('out in the 1/4 to the future champion', () {
      final s = story('p-8')!;
      expect(s.place, isNull);
      expect(
        storyText(ru, s),
        'Квалификация 251 из 315, 8-е место. '
        'Поражение: 1/4 финала, от будущего чемпиона.',
      );
    });

    test('the champion', () {
      expect(story('p-2')!.ending, isA<ChampionEnding>());
      expect(storyText(ru, story('p-2')!), contains('Победа в финале.'));
    });

    test('no story while still shooting', () {
      final live = sampleTournament();
      expect(
        buildPerformanceStory(live, buildMyTournament(live, {'p-1'}).single),
        isNull,
      );
    });

    test('the picture content', () {
      final c = storyImageContent(
        ru,
        story('p-1')!,
        tournamentName: 'Кубок',
        languageCode: 'ru',
        url: 'nysana-live.pages.dev/t/altyn-orda-demo',
      );
      expect(c.name, 'Сапаров Арман');
      expect(c.headline, '2 место');
      expect(c.stats.first, ('Квалификация', '293/315'));
      expect(c.matches, hasLength(3));
    });
  });

  testWidgets('the picture is a 1080×1350 PNG', (tester) async {
    final data = sampleTournament(finished: true);
    final s = buildPerformanceStory(
      data,
      buildMyTournament(data, {'p-1'}).single,
    )!;
    final bytes = await tester.runAsync(
      () => renderStoryImage(
        storyImageContent(
          ru,
          s,
          tournamentName: 'Кубок',
          languageCode: 'ru',
          url: 'example.org/t/x',
        ),
      ),
    );
    // PNG signature, then IHDR width and height.
    expect(bytes!.sublist(1, 4), [0x50, 0x4E, 0x47]);
    int be(int o) =>
        (bytes[o] << 24) |
        (bytes[o + 1] << 16) |
        (bytes[o + 2] << 8) |
        bytes[o + 3];
    expect(be(16), 1080);
    expect(be(20), 1350);
  });
}
