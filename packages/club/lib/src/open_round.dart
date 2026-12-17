import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient;

import 'club_repository.dart' show ClubError, ClubRpc;

/// Регионы клуба (`club.region`, 20261231000100_open_round.sql): 17
/// областей и три города республиканского значения, в порядке показа.
const kzRegions = <String>[
  'astana',
  'almaty',
  'shymkent',
  'abai',
  'akmola',
  'aktobe',
  'almaty_region',
  'atyrau',
  'east_kz',
  'zhambyl',
  'zhetisu',
  'west_kz',
  'karaganda',
  'kostanay',
  'kyzylorda',
  'mangystau',
  'pavlodar',
  'north_kz',
  'turkistan',
  'ulytau',
];

/// Пол в таблицах открытого тура.
enum OpenRoundSex {
  men,
  women;

  static OpenRoundSex? tryWire(Object? s) => switch (s) {
    'm' => men,
    'f' => women,
    _ => null,
  };
}

/// Почему первая попытка недели не засчитана.
enum OpenRoundReason {
  notFinished,
  notFull,
  fewWitnesses,
  excluded,
  noSex,
  unknown;

  static OpenRoundReason? tryWire(Object? s) => switch (s) {
    null => null,
    'not_finished' => notFinished,
    'not_full' => notFull,
    'few_witnesses' => fewWitnesses,
    'excluded' => excluded,
    'no_sex' => noSex,
    _ => unknown,
  };
}

DateTime _date(Object? s) =>
    DateTime.parse('${(s! as String).substring(0, 10)}T00:00:00Z');

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Строка таблицы недели или сезона.
final class OpenRoundRow {
  const OpenRoundRow({
    required this.sex,
    required this.place,
    required this.score,
    required this.me,
    this.name,
    this.nysanaNo,
    this.club,
    this.region,
    this.weeks,
  });

  factory OpenRoundRow.fromJson(Map<String, Object?> j) => OpenRoundRow(
    sex: OpenRoundSex.tryWire(j['sex']) ?? OpenRoundSex.men,
    place: (j['place']! as num).toInt(),
    score: ((j['hits'] ?? j['points'])! as num).toInt(),
    me: j['me'] == true,
    name: j['name'] as String?,
    nysanaNo: j['nysana_no'] as String?,
    club: j['club'] as String?,
    region: j['region'] as String?,
    weeks: (j['weeks'] as num?)?.toInt(),
  );

  final OpenRoundSex sex;
  final int place;

  /// Попаданий за неделю (0–25) или очков сезона.
  final int score;
  final bool me;

  /// `null` — имя скрыто оператором.
  final String? name;
  final String? nysanaNo;
  final String? club;
  final String? region;

  /// Сколько недель засчитано (только в сезоне).
  final int? weeks;
}

/// Своя первая попытка недели.
final class OpenRoundMine {
  const OpenRoundMine({
    required this.hits,
    required this.counted,
    this.reason,
    this.place,
    this.of,
  });

  factory OpenRoundMine.fromJson(Map<String, Object?> j) => OpenRoundMine(
    hits: (j['hits']! as num).toInt(),
    counted: j['counted'] == true,
    reason: OpenRoundReason.tryWire(j['reason']),
    place: (j['place'] as num?)?.toInt(),
    of: (j['of'] as num?)?.toInt(),
  );

  final int hits;
  final bool counted;
  final OpenRoundReason? reason;
  final int? place;

  /// Сколько человек в таблице своего пола.
  final int? of;
}

/// Таблица недели (`open_round_week`).
final class OpenRoundWeek {
  const OpenRoundWeek({
    required this.week,
    required this.currentWeek,
    required this.endsAt,
    required this.clubShot,
    required this.rows,
    this.mySex,
    this.mine,
  });

  factory OpenRoundWeek.fromJson(Map<String, Object?> j) => OpenRoundWeek(
    week: _date(j['week']),
    currentWeek: _date(j['current_week']),
    endsAt: DateTime.parse(j['ends_at']! as String),
    clubShot: j['club_shot'] == true,
    mySex: OpenRoundSex.tryWire(j['my_sex']),
    mine: switch (j['me']) {
      final Map<Object?, Object?> m => OpenRoundMine.fromJson(
        m.cast<String, Object?>(),
      ),
      _ => null,
    },
    rows: [
      for (final r in (j['rows'] as List<Object?>? ?? const []))
        OpenRoundRow.fromJson((r! as Map).cast<String, Object?>()),
    ],
  );

  /// Понедельник недели (дата в UTC).
  final DateTime week;
  final DateTime currentWeek;

  /// Конец недели: следующий понедельник 00:00 по Казахстану.
  final DateTime endsAt;

  /// Один из моих клубов уже стрелял тур этой недели.
  final bool clubShot;
  final OpenRoundSex? mySex;
  final OpenRoundMine? mine;
  final List<OpenRoundRow> rows;

  bool get isCurrent => week == currentWeek;

  List<OpenRoundRow> of(OpenRoundSex sex) => [
    for (final r in rows)
      if (r.sex == sex) r,
  ];
}

/// Сезон: даты по календарю федерации и сколько лучших недель в зачёте.
final class OpenRoundSeasonInfo {
  const OpenRoundSeasonInfo({
    required this.id,
    required this.name,
    required this.startsOn,
    required this.endsOn,
    required this.bestWeeks,
  });

  factory OpenRoundSeasonInfo.fromJson(Map<String, Object?> j) =>
      OpenRoundSeasonInfo(
        id: j['id']! as String,
        name: j['name']! as String,
        startsOn: _date(j['starts_on']),
        endsOn: _date(j['ends_on']),
        bestWeeks: (j['best_weeks']! as num).toInt(),
      );

  final String id;
  final String name;
  final DateTime startsOn;
  final DateTime endsOn;
  final int bestWeeks;
}

/// Таблица сезона (`open_round_season`).
final class OpenRoundSeason {
  const OpenRoundSeason({
    required this.seasons,
    required this.rows,
    this.season,
  });

  factory OpenRoundSeason.fromJson(Map<String, Object?> j) => OpenRoundSeason(
    season: switch (j['season']) {
      final Map<Object?, Object?> m => OpenRoundSeasonInfo.fromJson(
        m.cast<String, Object?>(),
      ),
      _ => null,
    },
    seasons: [
      for (final r in (j['seasons'] as List<Object?>? ?? const []))
        OpenRoundSeasonInfo.fromJson((r! as Map).cast<String, Object?>()),
    ],
    rows: [
      for (final r in (j['rows'] as List<Object?>? ?? const []))
        OpenRoundRow.fromJson((r! as Map).cast<String, Object?>()),
    ],
  );

  /// `null` — сезон не объявлен.
  final OpenRoundSeasonInfo? season;
  final List<OpenRoundSeasonInfo> seasons;
  final List<OpenRoundRow> rows;

  List<OpenRoundRow> of(OpenRoundSex sex) => [
    for (final r in rows)
      if (r.sex == sex) r,
  ];
}

/// Строка кубка областей.
final class RegionCupRow {
  const RegionCupRow({
    required this.region,
    required this.place,
    required this.points,
    required this.people,
    this.top5Avg,
  });

  factory RegionCupRow.fromJson(Map<String, Object?> j) => RegionCupRow(
    region: j['region']! as String,
    place: (j['place']! as num).toInt(),
    points: (j['points']! as num).toInt(),
    people: (j['people']! as num).toInt(),
    top5Avg: (j['top5_avg'] as num?)?.toDouble(),
  );

  final String region;
  final int place;

  /// Засчитанных участий: один лучник за одну неделю — одно очко.
  final int points;
  final int people;

  /// Справочно: средний лучший результат месяца пяти лучших.
  final double? top5Avg;
}

/// Кубок областей за месяц (`region_cup`).
final class RegionCup {
  const RegionCup({
    required this.month,
    required this.visible,
    required this.rows,
  });

  factory RegionCup.fromJson(Map<String, Object?> j) => RegionCup(
    month: _date(j['month']),
    visible: j['visible'] == true,
    rows: [
      for (final r in (j['rows'] as List<Object?>? ?? const []))
        RegionCupRow.fromJson((r! as Map).cast<String, Object?>()),
    ],
  );

  final DateTime month;

  /// Клубы есть хотя бы из трёх областей; иначе кубок скрыт.
  final bool visible;
  final List<RegionCupRow> rows;
}

/// Открытый тур недели и кубок областей (`20261231000100_open_round.sql`).
abstract interface class OpenRoundRepository {
  /// Таблица недели, в которую попадает [week] (`null` — текущей).
  Future<OpenRoundWeek> week([DateTime? week]);

  /// Таблица сезона [seasonId] (`null` — идущего).
  Future<OpenRoundSeason> season([String? seasonId]);

  /// Кубок областей за месяц [month] (`null` — текущий).
  Future<RegionCup> regionCup([DateTime? month]);

  /// Руководитель клуба задаёт область (`null` — снять).
  Future<void> setRegion(String clubId, String? region);
}

/// [OpenRoundRepository] поверх функций Postgres.
final class OpenRoundRpcRepository implements OpenRoundRepository {
  OpenRoundRpcRepository(this._rpc, {this.isNetworkError = _always});

  factory OpenRoundRpcRepository.supabase(
    SupabaseClient client, {
    bool Function(Object error) isNetworkError = _always,
  }) => OpenRoundRpcRepository(
    (fn, params) => client.rpc<Object?>(fn, params: params),
    isNetworkError: isNetworkError,
  );

  final ClubRpc _rpc;
  final bool Function(Object error) isNetworkError;

  static bool _always(Object _) => true;

  Future<Map<String, Object?>> _call(
    String fn,
    Map<String, Object?> params,
  ) async {
    try {
      final r = await _rpc(fn, params);
      return (r as Map?)?.cast<String, Object?>() ?? const {};
    } on PostgrestException catch (e) {
      throw ClubError.ofCode(e.message);
    } on ClubError {
      rethrow;
    } on TimeoutException {
      throw ClubError.network;
    } catch (e) {
      throw isNetworkError(e) ? ClubError.network : ClubError.unknown;
    }
  }

  @override
  Future<OpenRoundWeek> week([DateTime? week]) async => OpenRoundWeek.fromJson(
    await _call('open_round_week', {'p_week': week == null ? null : _ymd(week)}),
  );

  @override
  Future<OpenRoundSeason> season([String? seasonId]) async =>
      OpenRoundSeason.fromJson(
        await _call('open_round_season', {'p_season': seasonId}),
      );

  @override
  Future<RegionCup> regionCup([DateTime? month]) async => RegionCup.fromJson(
    await _call('region_cup', {
      'p_month': month == null ? null : _ymd(month),
    }),
  );

  @override
  Future<void> setRegion(String clubId, String? region) async {
    await _call('club_set_region', {'p_club': clubId, 'p_region': region});
  }
}

/// Для тестов: отвечает тем, что положили.
final class FakeOpenRoundRepository implements OpenRoundRepository {
  FakeOpenRoundRepository({
    required this.currentWeek,
    this.weeks = const {},
    this.seasonTable,
    this.cup,
  });

  final OpenRoundWeek currentWeek;
  final Map<DateTime, OpenRoundWeek> weeks;
  OpenRoundSeason? seasonTable;
  RegionCup? cup;
  final regions = <String, String?>{};

  @override
  Future<OpenRoundWeek> week([DateTime? week]) async =>
      week == null ? currentWeek : weeks[week] ?? currentWeek;

  @override
  Future<OpenRoundSeason> season([String? seasonId]) async =>
      seasonTable ?? const OpenRoundSeason(seasons: [], rows: []);

  @override
  Future<RegionCup> regionCup([DateTime? month]) async =>
      cup ??
      RegionCup(month: DateTime.utc(2026, 12), visible: false, rows: const []);

  @override
  Future<void> setRegion(String clubId, String? region) async {
    regions[clubId] = region;
  }
}
