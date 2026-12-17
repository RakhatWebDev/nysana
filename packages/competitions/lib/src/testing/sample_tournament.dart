import '../data/models.dart';

/// The athlete «me» of [sampleTournament]: entry `p-1` in Puta and `q-1` in
/// Qalqan.
const sampleOwnEntries = [
  OwnEntry(tournamentId: 't-1', competitionId: 'c-puta', entryId: 'p-1'),
  OwnEntry(tournamentId: 't-1', competitionId: 'c-qalqan', entryId: 'q-1'),
];

/// A synthetic tournament (pseudonyms only) with two programmes:
///
/// * Puta, men: 8 athletes; qualification done; a bracket of 8 (1/4,
///   semifinal, final, bronze). `p-1` («Арман Сапаров») is 2nd in
///   qualification, wins the 1/4 on points and the semifinal in a
///   shoot-off. With [finished] the final is lost 5:6 and the places are
///   published; otherwise the final is in its 2nd round. `p-6` has no
///   published name (bib 16).
/// * Qalqan, men: 4 athletes, qualification under way, no bracket.
TournamentData sampleTournament({
  bool finished = false,
  String slug = 'altyn-orda-demo',
  DateTime? loadedAt,
}) {
  const puta = 'c-puta';
  const qalqan = 'c-qalqan';
  const names = [
    ('Сапаров', 'Арман', 'Arman Saparov', 'Атырау'),
    ('Ахметов', 'Нурлан', 'Nurlan Akhmetov', 'Алматы'),
    ('Беков', 'Ерлан', 'Erlan Bekov', 'Астана'),
    ('Касымов', 'Дамир', 'Damir Kassymov', 'Атырау'),
    ('Омаров', 'Тимур', 'Timur Omarov', 'Шымкент'),
    (null, null, null, 'Актобе'),
    ('Жанов', 'Ален', 'Alen Zhanov', 'Алматы'),
    ('Серіков', 'Әли', 'Ali Serikov', 'Атырау'),
  ];
  EntryInfo entry(String id, String comp, int i) {
    final (family, given, latin, region) = names[i];
    return EntryInfo(
      id: id,
      competitionId: comp,
      bib: '${10 + i}',
      delegationName: LocalizedText({'ru': region}),
      country: 'KZ',
      display: family == null
          ? EntryDisplay(bib: '${10 + i}')
          : EntryDisplay(
              familyName: family,
              givenName: given,
              latinName: latin,
            ),
    );
  }

  final entries = [
    for (var i = 0; i < 8; i++) entry('p-${i + 1}', puta, i),
    for (var i = 0; i < 4; i++) entry('q-${i + 1}', qalqan, i),
  ];

  // Qualification: rank order p-2, p-1, p-3 … p-8.
  const putaOrder = ['p-2', 'p-1', 'p-3', 'p-4', 'p-5', 'p-6', 'p-7', 'p-8'];
  final standings = [
    for (var i = 0; i < putaOrder.length; i++)
      StandingRow(
        stageId: 's-puta-q',
        entryId: putaOrder[i],
        rank: i + 1,
        total: 300 - i * 7,
        qualified: true,
        seed: i + 1,
      ),
    const StandingRow(
      stageId: 's-qalqan-q',
      entryId: 'q-2',
      rank: 1,
      total: 140,
    ),
    const StandingRow(
      stageId: 's-qalqan-q',
      entryId: 'q-1',
      rank: 2,
      total: 133,
      tieGroup: 'g1',
    ),
    const StandingRow(
      stageId: 's-qalqan-q',
      entryId: 'q-3',
      rank: 2,
      total: 133,
      tieGroup: 'g1',
    ),
    const StandingRow(stageId: 's-qalqan-q', entryId: 'q-4'),
  ];

  BracketMatch m(
    String id,
    int round,
    int pos,
    String? e1,
    String? e2, {
    BracketKind kind = BracketKind.main,
    MatchStatus status = MatchStatus.decided,
    String? winner,
    MatchMethod method = MatchMethod.score,
    List<int?> r1 = const [],
    List<int?> r2 = const [],
    int? live,
  }) => BracketMatch(
    id: id,
    stageId: 's-puta-e',
    kind: kind,
    round: round,
    position: pos,
    entry1: e1,
    entry2: e2,
    status: status,
    winnerEntry: winner,
    method: status == MatchStatus.decided ? method : MatchMethod.none,
    rounds1: r1,
    rounds2: r2,
    total1: r1.isEmpty ? null : r1.whereType<int>().fold<int>(0, _sum),
    total2: r2.isEmpty ? null : r2.whereType<int>().fold<int>(0, _sum),
    liveRound: live,
  );

  final matches = [
    m('m-qf1', 1, 1, 'p-2', 'p-8', winner: 'p-2', r1: [5, 4, 5], r2: [3, 4, 2]),
    m('m-qf2', 1, 2, 'p-5', 'p-4', winner: 'p-4', r1: [3, 3, 4], r2: [4, 4, 4]),
    m('m-qf3', 1, 3, 'p-3', 'p-6', winner: 'p-3', r1: [5, 5, 3], r2: [4, 3, 3]),
    m('m-qf4', 1, 4, 'p-7', 'p-1', winner: 'p-1', r1: [3, 4, 3], r2: [5, 4, 4]),
    m('m-sf1', 2, 1, 'p-2', 'p-4', winner: 'p-2', r1: [5, 5, 4], r2: [4, 4, 4]),
    m(
      'm-sf2',
      2,
      2,
      'p-3',
      'p-1',
      winner: 'p-1',
      method: MatchMethod.shootoff,
      r1: [4, 4, 4],
      r2: [5, 3, 4],
    ),
    if (finished)
      m('m-f', 3, 1, 'p-2', 'p-1', winner: 'p-2', r1: [2, 2, 2], r2: [2, 1, 2])
    else
      m(
        'm-f',
        3,
        1,
        'p-2',
        'p-1',
        status: MatchStatus.inProgress,
        r1: [3, null, null],
        r2: [4, null, null],
        live: 2,
      ),
    m(
      'm-3',
      3,
      1,
      'p-4',
      'p-3',
      kind: BracketKind.third,
      winner: 'p-3',
      r1: [3, 3, 3],
      r2: [4, 4, 3],
    ),
  ];

  final places = finished
      ? const [
          FinalPlace(competitionId: puta, entryId: 'p-2', place: 1),
          FinalPlace(competitionId: puta, entryId: 'p-1', place: 2),
          FinalPlace(competitionId: puta, entryId: 'p-3', place: 3),
          FinalPlace(competitionId: puta, entryId: 'p-4', place: 4),
        ]
      : const <FinalPlace>[];

  return TournamentData(
    tournament: TournamentSummary(
      id: 't-1',
      slug: slug,
      name: const LocalizedText({
        'ru': 'Кубок Алтын Орда — демо',
        'kk': 'Алтын Орда кубогы — демо',
        'en': 'Altyn Orda Cup — demo',
      }),
      startsOn: DateTime(2027, 1, 28),
      endsOn: DateTime(2027, 1, 30),
      venue: 'Атырау',
      status: finished ? TournamentStatus.closed : TournamentStatus.running,
    ),
    programs: const [
      Program(
        competitionId: puta,
        disciplineKey: 'puta',
        disciplineName: LocalizedText({'ru': 'Пута', 'kk': 'Пута'}),
        categoryKey: 'men',
        categoryName: LocalizedText({
          'ru': 'Мужчины',
          'kk': 'Ерлер',
          'en': 'Men',
        }),
        distance: '30 м',
      ),
      Program(
        competitionId: qalqan,
        disciplineKey: 'qalqan',
        disciplineName: LocalizedText({'ru': 'Қалқан', 'kk': 'Қалқан'}),
        categoryKey: 'men',
        categoryName: LocalizedText({
          'ru': 'Мужчины',
          'kk': 'Ерлер',
          'en': 'Men',
        }),
      ),
    ],
    stages: [
      StageInfo(
        id: 's-puta-q',
        competitionId: puta,
        kind: StageKind.qualification,
        seq: 1,
        lifecycle: 'certified',
        startedAt: DateTime(2027, 1, 28, 9),
      ),
      StageInfo(
        id: 's-puta-e',
        competitionId: puta,
        kind: StageKind.elimination,
        seq: 2,
        lifecycle: finished ? 'certified' : 'open',
        startedAt: DateTime(2027, 1, 29, 9),
      ),
      StageInfo(
        id: 's-qalqan-q',
        competitionId: qalqan,
        kind: StageKind.qualification,
        seq: 1,
        lifecycle: 'open',
        startedAt: DateTime(2027, 1, 29, 10),
      ),
    ],
    entries: entries,
    standings: standings,
    matches: matches,
    finalPlaces: places,
    loadedAt: loadedAt ?? DateTime(2027, 1, 29, 12, 30),
    // Puta: qualification out of 315, a bracket round out of 5 (1 per hit).
    formats: const [
      ProgramFormat(
        competitionId: puta,
        qualEnds: 7,
        qualArrows: 45,
        matchRounds: 3,
        matchArrows: 5,
        arrowMax: 1,
      ),
    ],
  );
}

int _sum(int a, int b) => a + b;
