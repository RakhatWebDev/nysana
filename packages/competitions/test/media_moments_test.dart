import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';

/// [data] with a format for Puta: 3 rounds of 5 arrows, best arrow 1.
TournamentData _withFormat(TournamentData data, {int arrowMax = 1}) =>
    TournamentData(
      tournament: data.tournament,
      programs: data.programs,
      stages: data.stages,
      entries: data.entries.values.toList(),
      standings: data.standings,
      matches: data.matches,
      finalPlaces: data.finalPlaces,
      loadedAt: data.loadedAt,
      formats: [
        ProgramFormat(
          competitionId: 'c-puta',
          qualEnds: 10,
          qualArrows: 5,
          matchRounds: 3,
          matchArrows: 5,
          arrowMax: arrowMax,
        ),
      ],
    );

/// [data] with [matches] instead of its own.
TournamentData _withMatches(TournamentData data, List<BracketMatch> matches) =>
    TournamentData(
      tournament: data.tournament,
      programs: data.programs,
      stages: data.stages,
      entries: data.entries.values.toList(),
      standings: data.standings,
      matches: matches,
      finalPlaces: data.finalPlaces,
      loadedAt: data.loadedAt,
      formats: data.formats.values.toList(),
    );

DateTime _t(int h, int m) => DateTime(2027, 1, 29, h, m);

void main() {
  final ru = lookupNysanaCompetitionsLocalizations(const Locale('ru'));
  final kk = lookupNysanaCompetitionsLocalizations(const Locale('kk'));

  group('MediaFeed', () {
    test('folds units into match times, local time without offset', () {
      final f = MediaFeed.fromJson(const {
        'slug': 's',
        'timezone': 'Asia/Almaty',
        'visibility': 'public',
        'units': [
          {
            'match_id': 'm',
            'kind': 'round',
            'seq': 1,
            'first_at': '2027-01-29T10:00:00',
            'last_at': '2027-01-29T10:02:00',
          },
          {
            'match_id': 'm',
            'kind': 'round',
            'seq': 2,
            'first_at': '2027-01-29T10:05:00',
            'last_at': '2027-01-29T10:06:00',
          },
          {
            'match_id': 'm',
            'kind': 'shootoff',
            'seq': 1,
            'first_at': '2027-01-29T10:09:00',
            'last_at': '2027-01-29T10:09:30',
          },
          {'match_id': 'broken', 'kind': 'round'},
        ],
        'qualification': [
          {'entry_id': 'p-1', 'ends': 10, 'last_at': '2027-01-28T12:00:00'},
        ],
        'records': [
          {
            'entry_id': 'p-2',
            'category_key': 'puta_30',
            'total': 48,
            'kind': 'equal',
          },
        ],
      });
      final m = f.matches['m']!;
      expect(m.start, _t(10, 0));
      expect(m.end, DateTime(2027, 1, 29, 10, 9, 30));
      expect(m.rounds[2], _t(10, 6));
      expect(m.shootoff, DateTime(2027, 1, 29, 10, 9, 30));
      expect(f.matches.containsKey('broken'), isFalse);
      expect(f.qualificationDone['p-1'], DateTime(2027, 1, 28, 12));
      expect(f.records.single.equalled, isTrue);
      expect(parseLocalTime('2027-01-29T10:00:00+05:00'), _t(10, 0));
      expect(parseLocalTime(null), isNull);
    });
  });

  group('buildMediaMoments', () {
    final data = _withFormat(sampleTournament(finished: true));
    final feed = MediaFeed(
      slug: data.tournament.slug,
      matches: {
        'm-sf2': MatchTimes(
          rounds: {1: _t(11, 0), 2: _t(11, 4), 3: _t(11, 8)},
          shootoff: _t(11, 12),
          start: _t(10, 58),
          end: _t(11, 12),
        ),
        'm-f': MatchTimes(
          rounds: {1: _t(15, 2), 2: _t(15, 6), 3: _t(15, 10)},
          start: _t(15, 0),
          end: _t(15, 10),
        ),
        'm-qf1': MatchTimes(rounds: {1: _t(9, 0)}, end: _t(9, 10)),
      },
      qualificationDone: {'p-2': DateTime(2027, 1, 28, 12, 30)},
      records: const [
        MediaRecord(entryId: 'p-2', categoryKey: 'puta', total: 300),
      ],
    );
    final moments = buildMediaMoments(data, feed);
    List<MomentKind> kinds(String matchId) => [
      for (final m in moments)
        if (m.match?.id == matchId) m.kind,
    ];

    test('the semifinal went to a shoot-off at its time', () {
      final m = moments.firstWhere((m) => m.kind == MomentKind.shootoff);
      expect(m.match!.id, 'm-sf2');
      expect(m.at, _t(11, 12));
      expect((m.a, m.b), (12, 12));
      expect(m.label, const SemifinalRound());
    });

    test('the final: start and end, and one arrow at the last round', () {
      expect(kinds('m-f'), [MomentKind.finalMatch, MomentKind.oneArrow]);
      final f = moments.firstWhere((m) => m.kind == MomentKind.finalMatch);
      expect((f.at, f.until), (_t(15, 0), _t(15, 10)));
      final one = moments.firstWhere((m) => m.kind == MomentKind.oneArrow);
      expect(one.at, _t(15, 10));
      expect((one.a, one.b), (6, 5));
    });

    test('bronze is listed even without times', () {
      final b = moments.firstWhere((m) => m.kind == MomentKind.bronzeMatch);
      expect(b.match!.id, 'm-3');
      expect(b.at, isNull);
    });

    test('perfect rounds come last, with the round number', () {
      final firstPerfect = moments.indexWhere(
        (m) => m.kind == MomentKind.perfectRound,
      );
      expect(firstPerfect, greaterThan(0));
      expect(
        moments
            .skip(firstPerfect)
            .every((m) => m.kind == MomentKind.perfectRound),
        isTrue,
      );
      // p-2 shot 5 in rounds 1 and 3 of the 1/4 (a 5-arrow round of 1s).
      final qf1 = moments
          .where((m) => m.kind == MomentKind.perfectRound)
          .where((m) => m.match!.id == 'm-qf1')
          .toList();
      expect([for (final m in qf1) (m.entryId, m.a)], [('p-2', 1), ('p-2', 3)]);
      expect(qf1.first.at, _t(9, 0));
    });

    test('the record at the end of qualification, first in time', () {
      expect(moments.first.kind, MomentKind.record);
      expect(moments.first.at, DateTime(2027, 1, 28, 12, 30));
      expect(moments.first.entryId, 'p-2');
    });

    test('timed moments by time, untimed after them', () {
      final timed = moments
          .where((m) => m.kind != MomentKind.perfectRound)
          .toList();
      final firstUntimed = timed.indexWhere((m) => m.at == null);
      for (var i = 1; i < firstUntimed; i++) {
        expect(timed[i - 1].at!.isAfter(timed[i].at!), isFalse);
      }
      expect(timed.skip(firstUntimed).every((m) => m.at == null), isTrue);
    });

    test('an upset by seed, a comeback, the top seed out', () {
      final base = sampleTournament(finished: true);
      BracketMatch m(
        String id,
        String e1,
        String e2,
        String w,
        List<int> r1,
        List<int> r2,
      ) => BracketMatch(
        id: id,
        stageId: 's-puta-e',
        kind: BracketKind.main,
        round: 1,
        position: 1,
        entry1: e1,
        entry2: e2,
        status: MatchStatus.decided,
        winnerEntry: w,
        method: MatchMethod.score,
        rounds1: r1,
        rounds2: r2,
        total1: r1.fold<int>(0, (a, b) => a + b),
        total2: r2.fold<int>(0, (a, b) => a + b),
      );
      final d = _withFormat(
        _withMatches(base, [
          // Seed 8 (p-8) beat seed 2 (p-1): gap 6, not an upset.
          m('x1', 'p-1', 'p-8', 'p-8', [3, 3, 3], [5, 5, 5]),
          // Seed 7 (p-7) beat seed 1 (p-2): the top seed out; came back.
          m('x2', 'p-2', 'p-7', 'p-7', [5, 5, 0], [3, 3, 5]),
          // Not drawn yet: makes round 1 a semifinal, not the final.
          const BracketMatch(
            id: 'x3',
            stageId: 's-puta-e',
            kind: BracketKind.main,
            round: 2,
            position: 1,
          ),
        ]),
        arrowMax: 1,
      );
      final ms = buildMediaMoments(d, MediaFeed(slug: d.tournament.slug));
      expect(
        [for (final x in ms) (x.match?.id, x.kind)],
        [
          ('x2', MomentKind.comeback),
          ('x2', MomentKind.upset),
          ('x1', MomentKind.perfectRound),
          ('x1', MomentKind.perfectRound),
          ('x1', MomentKind.perfectRound),
          ('x2', MomentKind.perfectRound),
          ('x2', MomentKind.perfectRound),
          ('x2', MomentKind.perfectRound),
        ],
      );
      final up = ms.firstWhere((x) => x.kind == MomentKind.upset);
      expect((up.a, up.b), (7, 1));
      final back = ms.firstWhere((x) => x.kind == MomentKind.comeback);
      expect((back.a, back.b), (6, 10));
    });
  });

  group('texts', () {
    final data = _withFormat(sampleTournament(finished: true));
    final feed = MediaFeed(
      slug: data.tournament.slug,
      matches: {
        'm-sf2': MatchTimes(
          shootoff: _t(11, 12),
          start: _t(10, 58),
          end: _t(11, 12),
        ),
      },
    );
    final moments = buildMediaMoments(data, feed);

    test('a line for the messenger', () {
      final so = moments.firstWhere((m) => m.kind == MomentKind.shootoff);
      expect(
        momentLine(ru, data, so, 'ru'),
        'около 11:12 · Пута · Мужчины · Полуфинал · '
        'Беков Ерлан — Сапаров Арман: перестрелка после 12:12',
      );
      final text = momentsText(ru, data, moments, 'ru');
      expect(text, startsWith('Моменты · Кубок Алтын Орда — демо\n'));
      expect(text, contains('время неизвестно · Пута · Мужчины · Финал'));
    });

    test('CSV quotes every cell', () {
      final csv = momentsCsv(ru, data, moments, 'ru').split('\n');
      expect(csv, hasLength(moments.length));
      expect(csv.first, startsWith('"29.01.2027 11:12","",'));
    });

    test('video title and description of the final', () {
      final final_ = data.matches.firstWhere((m) => m.id == 'm-f');
      final v = videoTextFor(
        ru,
        data,
        final_,
        'ru',
        tournamentUrl: 'https://x/t/s',
        matchUrl: 'https://x/match/s/m-f',
      )!;
      expect(v.title, 'Финал · Пута · Мужчины · Кубок Алтын Орда — демо 2027');
      expect(v.description, contains('Счёт: 6:5'));
      expect(v.description, contains('По раундам: 2:2, 2:1, 2:2'));
      expect(v.description, contains('Победитель: Ахметов Нурлан'));
      expect(v.description, contains('Призёры\n1. Ахметов Нурлан'));
      expect(v.description, contains('Карточка матча: https://x/match/s/m-f'));
    });

    test('a match title in Kazakh; a hidden name gives none', () {
      final sf = data.matches.firstWhere((m) => m.id == 'm-sf2');
      final v = videoTextFor(
        kk,
        data,
        sf,
        'kk',
        tournamentUrl: 'u',
        matchUrl: 'v',
      )!;
      expect(
        v.title,
        'Беков Ерлан – Сапаров Арман · Жартылай финал · Пута · Ерлер · '
        'Алтын Орда кубогы — демо 2027',
      );
      expect(v.description, contains('қосымша атуда'));
      final hidden = data.matches.firstWhere((m) => m.id == 'm-qf3');
      expect(
        videoTextFor(ru, data, hidden, 'ru', tournamentUrl: 'u', matchUrl: 'v'),
        isNull,
      );
    });
  });
}
