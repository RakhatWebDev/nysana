import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';

void main() {
  group('LocalizedText', () {
    test('picks the language, then ru, en, kk', () {
      const t = LocalizedText({'kk': 'Ерлер', 'ru': 'Мужчины', 'en': 'Men'});
      expect(t.resolve('kk'), 'Ерлер');
      expect(t.resolve('en'), 'Men');
      expect(const LocalizedText({'en': 'Men'}).resolve('kk'), 'Men');
      expect(const LocalizedText({'kk': 'Ерлер'}).resolve('ru'), 'Ерлер');
      expect(const LocalizedText({}).resolve('ru'), '');
    });

    test('reads odd json without failing', () {
      expect(LocalizedText.fromJson(null).isEmpty, isTrue);
      expect(LocalizedText.fromJson('Atyrau').resolve('kk'), 'Atyrau');
      expect(
        LocalizedText.fromJson({'en': ' ', 'ru': 'Атырау', 'x': 1}).values,
        {'ru': 'Атырау'},
      );
    });
  });

  group('EntryDisplay', () {
    test('a published name; en prefers the Latin form', () {
      final d = EntryDisplay.fromJson({
        'family_name': 'Сапаров',
        'given_name': 'Арман',
        'latin_name': 'Arman Saparov',
      });
      expect(d.isHidden, isFalse);
      expect(d.name('ru'), 'Сапаров Арман');
      expect(d.name('en'), 'Arman Saparov');
    });

    test('a hidden name keeps only the bib', () {
      final d = EntryDisplay.fromJson({'placeholder': true, 'bib': '12'});
      expect(d.isHidden, isTrue);
      expect(d.name('ru'), isNull);
      expect(d.bib, '12');
    });

    test('a team name is a language map', () {
      final d = EntryDisplay.fromJson({'ru': 'Атырау', 'en': 'Atyrau'});
      expect(d.name('en'), 'Atyrau');
    });
  });

  test('a bracket match reads proj_match.state', () {
    final m = BracketMatch.fromJson({
      'match_id': 'm',
      'stage_id': 's',
      'kind': 'main',
      'round': 2,
      'position': 1,
      'entry1': 'a',
      'entry2': 'b',
      'status': 'decided',
      'winner_entry': 'b',
      'live': null,
      'state': {
        'status': 'decided',
        'winner_side': 2,
        'method': 'shootoff',
        'rounds1': [4, 4, 4],
        'rounds2': [5, 3, 4],
        'total1': 12,
        'total2': 12,
        'flags': <Object?>[],
        'notes': <Object?>[],
      },
    });
    expect(m.status, MatchStatus.decided);
    expect(m.method, MatchMethod.shootoff);
    expect(m.rounds2, [5, 3, 4]);
    expect(m.total1, 12);
    expect(m.sideOf('b'), 2);
    expect(m.sideOf('c'), isNull);
  });

  test('a bracket match without a result yet', () {
    final m = BracketMatch.fromJson({
      'match_id': 'm',
      'stage_id': 's',
      'kind': 'third',
      'round': 3,
      'position': 1,
      'entry1': null,
      'entry2': null,
      'state': null,
      'status': null,
      'winner_entry': null,
      'live': null,
    });
    expect(m.kind, BracketKind.third);
    expect(m.status, MatchStatus.pending);
    expect(m.rounds1, isEmpty);
  });

  test('a live match knows its round', () {
    final m = BracketMatch.fromJson({
      'match_id': 'm',
      'stage_id': 's',
      'kind': 'main',
      'round': 1,
      'position': 1,
      'status': 'in_progress',
      'live': {'round': 3},
      'state': {
        'method': 'none',
        'rounds1': [5, 4, null],
        'rounds2': [4, 4, null],
      },
    });
    expect(m.status, MatchStatus.inProgress);
    expect(m.liveRound, 3);
  });

  test('programs, stages, standings and own entries parse', () {
    final p = Program.fromJson({
      'competition_id': 'c',
      'kind': 'individual',
      'discipline_key': 'puta',
      'discipline_name': {'ru': 'Пута'},
      'category_key': 'women',
      'category_name': {'ru': 'Женщины'},
      'sex': 'f',
      'age_class': null,
      'distance': '30 м',
    });
    expect(p.label('ru'), 'Пута · Женщины');
    expect(p.isTeam, isFalse);

    final s = StageInfo.fromJson({
      'id': 's',
      'competition_id': 'c',
      'kind': 'elimination',
      'seq': 2,
      'lifecycle': 'certified',
      'started_at': '2027-01-29T04:00:00+00:00',
    });
    expect(s.kind, StageKind.elimination);
    expect(s.isFinal, isTrue);
    expect(s.isStarted, isTrue);

    final r = StandingRow.fromJson({
      'stage_id': 's',
      'entry_id': 'e',
      'rank': 3,
      'total': 288,
      'tie_group': null,
      'qualified': true,
      'seed': 3,
    });
    expect(r.qualified, isTrue);
    expect(r.seed, 3);

    expect(
      OwnEntry.fromJson({
        'tournament_id': 't',
        'competition_id': 'c',
        'entry_id': 'e',
      }),
      const OwnEntry(tournamentId: 't', competitionId: 'c', entryId: 'e'),
    );
    expect(
      TournamentStatus.parse('entries_open'),
      TournamentStatus.entriesOpen,
    );
  });

  group('Trophy', () {
    test('a medal and a badge parse', () {
      final medal = Trophy.fromJson({
        'kind': 'medal',
        'tournament_id': 't1',
        'tournament_slug': 'altyn-orda',
        'tournament_name': {'ru': 'Алтын Орда', 'kk': 'Алтын Орда'},
        'starts_on': '2026-11-20',
        'competition_id': 'c1',
        'discipline_name': {'ru': 'Пута'},
        'category_name': {'ru': 'Мужчины'},
        'place': 2,
      });
      expect(medal.kind, TrophyKind.medal);
      expect(medal.place, 2);
      expect(medal.disciplineName.resolve('ru'), 'Пута');
      expect(medal.startsOn.year, 2026);
      final badge = Trophy.fromJson({
        'kind': 'major',
        'tournament_id': 't1',
        'tournament_slug': 'altyn-orda',
        'tournament_name': {'ru': 'Алтын Орда'},
        'starts_on': '2026-11-20',
        'competition_id': null,
        'discipline_name': null,
        'category_name': null,
        'place': null,
      });
      expect(badge.kind, TrophyKind.major);
      expect(badge.place, isNull);
      expect(badge.competitionId, isNull);
    });
  });
}
