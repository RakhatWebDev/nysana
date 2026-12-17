part of 'diary.dart';

/// Участник соревнования при запуске: член клуба ([memberUserId]) или
/// гость по имени.
final class CompEntrant {
  const CompEntrant({required this.displayName, this.memberUserId});

  final String displayName;
  final String? memberUserId;
}

/// Настройки клубного соревнования.
final class CompSetup {
  const CompSetup({
    required this.clubId,
    required this.entrants,
    this.targetKey,
    this.targetLabel,
    this.distanceM,
    this.ends = 5,
    this.arrows = 5,
    this.bracket,
    this.bronze = true,
    this.originBoardId,
    this.finalFormat = FinalFormat.bracket,
    this.ladderSize,
  });

  final String clubId;

  /// Мишень каталога; `null` — своя с названием [targetLabel] (попал / мимо).
  final String? targetKey;
  final String? targetLabel;
  final double? distanceM;

  /// Квалификация: подходов и стрел в подходе.
  final int ends;
  final int arrows;

  /// Сетка; `null` — как предлагает [suggestBracket].
  final BracketSize? bracket;
  final bool bronze;

  /// Финал: сетка или лесенка.
  final FinalFormat finalFormat;

  /// Мест в лесенке ([ladderMin]–[ladderMax]); `null` — как предлагает
  /// [suggestLadder].
  final int? ladderSize;
  final List<CompEntrant> entrants;

  /// Доска, из последнего круга которой заведено соревнование («Сыграть
  /// сетку»): такое соревнование ведёт любой член клуба.
  final String? originBoardId;
}

/// Статус соревнования (как `training_comp.status`).
enum CompStatus {
  qual,
  shootoff,
  bracket,
  finished;

  static CompStatus fromWire(Object? s) {
    for (final v in values) {
      if (v.name == s) return v;
    }
    return qual;
  }
}

/// Подход квалификации или матча: число попаданий или очки стрел.
final class CompEnd {
  const CompEnd({this.hits, this.scores});

  final int? hits;
  final List<int>? scores;

  int get points => hits ?? scores?.fold<int>(0, (a, b) => a + b) ?? 0;

  Map<String, Object?> toJson() =>
      hits != null ? {'hits': hits} : {'scores': scores};

  static CompEnd fromJson(Object? j) {
    final m = j is Map ? j : const <String, Object?>{};
    return CompEnd(
      hits: _int(m['hits']),
      scores: switch (m['scores']) {
        final List<Object?> l => [for (final x in l) _int(x) ?? 0],
        _ => null,
      },
    );
  }
}

/// Участник в виде соревнования.
final class CompEntryInfo {
  CompEntryInfo._(this.row, this.ends, this.maxZone);

  final TrainingRow row;

  /// Подходы квалификации по номеру (с 1).
  final Map<int, CompEnd> ends;
  final int maxZone;

  String get id => row.key;
  String get name => row.data['display_name'] as String? ?? '';
  String? get memberUserId => row.data['member_user_id'] as String?;
  bool get guest => memberUserId == null;
  int? get seed => _int(row.data['seed']);

  int get total => ends.values.fold(0, (a, e) => a + e.points);

  /// Стрел в старшей зоне (для «попал / мимо» — 0).
  int get centre => maxZone <= 1
      ? 0
      : ends.values.fold(
          0,
          (a, e) => a + (e.scores?.where((s) => s == maxZone).length ?? 0),
        );
}

/// Клубное соревнование целиком: таблица, перестрелка, сетка, места.
final class CompView {
  CompView._({
    required this.row,
    required this.entries,
    required this.table,
    required this.shootoffRounds,
    required this.shootoff,
    required this.cut,
    required this.bracket,
    required this.places,
    required this.rejected,
    required this.unsent,
  });

  final TrainingRow row;
  final List<CompEntryInfo> entries;

  /// Таблица квалификации.
  final List<Standing> table;
  final List<ShootoffRound> shootoffRounds;

  /// Нужна перестрелка: кто и на сколько мест; `null` — не нужна.
  final CompError? shootoff;

  /// Прошедшие и оставшиеся в таблице (когда черта решена).
  final CutResult? cut;

  /// Сетка, когда она построена.
  final List<BracketMatch>? bracket;

  /// Места, когда все матчи сыграны.
  final List<FinalPlace>? places;

  /// Сервер отклонил строку соревнования (`club_not_leader` …).
  final String? rejected;

  /// Есть неотправленные правки.
  final bool unsent;

  String get id => row.key;
  String get clubId => row.data['club_id']! as String;
  String? get targetKey => row.data['discipline_key'] as String?;
  String? get targetLabel => row.data['discipline_label'] as String?;
  TrainingTarget? get target => targetOf(targetKey);
  double? get distanceM => _double(row.data['distance_m']);
  int get ends => _int(row.data['ends']) ?? 0;
  int get arrows => _int(row.data['arrows']) ?? 0;
  Scoring get scoring => Scoring.fromWire(row.data['scoring']) ?? Scoring.hits;
  BracketSize get bracketSize =>
      BracketSize.fromSlots(_int(row.data['bracket_size'])) ?? BracketSize.semi;
  FinalFormat get finalFormat => FinalFormat.fromWire(row.data['final_format']);
  bool get isLadder => finalFormat == FinalFormat.ladder;

  /// Мест в финале: в сетке — её размер, в лесенке — число ступеней + 1.
  int get finalSize => isLadder
      ? (_int(row.data['bracket_size']) ?? ladderMax)
      : bracketSize.slots;
  bool get bronze => row.data['bronze'] as bool? ?? true;
  CompStatus get status => CompStatus.fromWire(row.data['status']);
  DateTime get startedAt => _time(row.data['started_at'])!;
  DateTime? get finishedAt => _time(row.data['finished_at']);

  CompEntryInfo? entry(String id) {
    for (final e in entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Все подходы квалификации записаны у всех.
  bool get qualDone => entries.every(
    (e) => List.generate(ends, (i) => i + 1).every(e.ends.containsKey),
  );
}

/// Клубное соревнование в дневнике ведущего (T33): строки
/// `training_comp*` ходят тем же каналом, без сети всё работает.
extension ClubCompDiary on TrainingDiary {
  /// Запускает соревнование; ответ — его id.
  Future<String> startComp(CompSetup s, {String? sessionId}) async {
    if (s.entrants.length < 2) {
      throw ArgumentError('at least two entrants');
    }
    if (s.ends < 1 || s.ends > 30) throw RangeError.range(s.ends, 1, 30);
    if (s.arrows < 1 || s.arrows > 36) throw RangeError.range(s.arrows, 1, 36);
    final ladder = s.finalFormat == FinalFormat.ladder;
    if (ladder && s.entrants.length < ladderMin) {
      throw ArgumentError('a ladder needs at least $ladderMin entrants');
    }
    final ladderSize = s.ladderSize ?? suggestLadder(s.entrants.length);
    if (ladder && (ladderSize < ladderMin || ladderSize > ladderMax)) {
      throw RangeError.range(ladderSize, ladderMin, ladderMax, 'ladderSize');
    }
    final target = targetOf(s.targetKey);
    final id = _newId();
    await _channel.save(TrainingTable.comps, {
      'id': id,
      'session_id': sessionId,
      'club_id': s.clubId,
      'discipline_key': target?.key,
      'discipline_label': target == null ? _clip(s.targetLabel, 100) : null,
      'distance_m': s.distanceM ?? target?.distanceM,
      'ends': s.ends,
      'arrows': s.arrows,
      'scoring': target == null || target.hitsOnly ? 'hits' : 'zones',
      'bracket_size': ladder
          ? ladderSize
          : (s.bracket ?? suggestBracket(s.entrants.length)).slots,
      'final_format': s.finalFormat.name,
      'bronze': ladder ? false : s.bronze,
      'origin_board_id': ?s.originBoardId,
      'status': CompStatus.qual.name,
      'shootoffs': const <Object?>[],
      'started_at': _iso(_clock.now()),
      'finished_at': null,
      'deleted_at': null,
    });
    for (final e in s.entrants) {
      final name = _clip(e.displayName, 100);
      if (name == null) throw ArgumentError('entrant name');
      await _channel.save(TrainingTable.compEntries, {
        'id': _newId(),
        'comp_id': id,
        'member_user_id': e.memberUserId,
        'display_name': name,
        'guest': e.memberUserId == null,
        'seed': null,
        'deleted_at': null,
      });
    }
    _changed();
    return id;
  }

  /// Соревнование [compId]; нет или удалено — `null`.
  Future<CompView?> comp(String compId) async {
    final c = await _store.row(ownerId, TrainingTable.comps, compId);
    if (c == null || c.deleted || !_isComp(c)) return null;
    return _compView(c);
  }

  /// Соревнования клуба [clubId] (или все), новые сверху.
  Future<List<CompView>> comps({String? clubId}) async {
    final out = <CompView>[];
    for (final c in await _store.rows(ownerId, TrainingTable.comps)) {
      if (c.deleted || !_isComp(c)) continue;
      if (clubId != null && c.data['club_id'] != clubId) continue;
      out.add(await _compView(c));
    }
    return out..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }

  /// Вид соревнования сейчас и после каждой правки.
  Stream<CompView?> watchComp(String compId) async* {
    yield await comp(compId);
    await for (final _ in changes) {
      yield await comp(compId);
    }
  }

  /// Подход квалификации номер [endNo] участника [entryId]. Сетка без
  /// подходов строится заново; с подходами — [CompError.bracketStarted].
  Future<void> setCompEnd(
    String entryId,
    int endNo, {
    int? hits,
    List<int>? scores,
  }) async {
    final entry = await _row(TrainingTable.compEntries, entryId);
    final view = (await comp(entry.data['comp_id']! as String))!;
    if (endNo < 1 || endNo > view.ends) {
      throw RangeError.range(endNo, 1, view.ends, 'endNo');
    }
    final end = _checkEnd(view, hits, scores);
    if (view.status == CompStatus.finished) {
      throw const CompError.bracketStarted();
    }
    if (view.bracket != null && view.bracket!.any((m) => m.started)) {
      throw const CompError.bracketStarted();
    }
    TrainingRow? old;
    for (final r in await _store.rows(ownerId, TrainingTable.compEnds)) {
      if (!r.deleted &&
          r.data['entry_id'] == entryId &&
          _int(r.data['end_no']) == endNo) {
        old = r;
      }
    }
    await _channel.save(TrainingTable.compEnds, {
      ...?old?.data,
      'id': old?.key ?? _newId(),
      'entry_id': entryId,
      'end_no': endNo,
      'arrows': view.arrows,
      'hits': end.hits,
      'scores': end.scores,
      'deleted_at': null,
    });
    // Таблица изменилась: перестрелка и сетка — заново.
    if (view.status != CompStatus.qual || view.shootoffRounds.isNotEmpty) {
      await _resetToQual(view);
    }
    _changed();
  }

  /// Удаляет подход квалификации (правка до сетки).
  Future<void> deleteCompEnd(String entryId, int endNo) async {
    final entry = await _row(TrainingTable.compEntries, entryId);
    final view = (await comp(entry.data['comp_id']! as String))!;
    if (view.status == CompStatus.finished ||
        (view.bracket?.any((m) => m.started) ?? false)) {
      throw const CompError.bracketStarted();
    }
    for (final r in await _store.rows(ownerId, TrainingTable.compEnds)) {
      if (!r.deleted &&
          r.data['entry_id'] == entryId &&
          _int(r.data['end_no']) == endNo) {
        await _channel.delete(TrainingTable.compEnds, r.key);
      }
    }
    if (view.status != CompStatus.qual || view.shootoffRounds.isNotEmpty) {
      await _resetToQual(view);
    }
    _changed();
  }

  /// Круг перестрелки на черте; затем пробует построить сетку.
  Future<void> addShootoffRound(String compId, ShootoffRound round) async {
    final c = await _row(TrainingTable.comps, compId);
    final view = await _compView(c);
    if (view.status == CompStatus.bracket ||
        view.status == CompStatus.finished) {
      throw const CompError.bracketStarted();
    }
    if (!view.qualDone) throw const CompError.qualOpen();
    await _channel.save(TrainingTable.comps, {
      ...c.data,
      'shootoffs': [
        for (final r in view.shootoffRounds) r.toJson(),
        round.toJson(),
      ],
    });
    _changed();
    try {
      await buildCompBracket(compId);
    } on CompError catch (e) {
      if (e.kind != CompErrorKind.shootoffNeeded) rethrow;
    }
  }

  /// Убирает последний круг перестрелки (ошибся при вводе).
  Future<void> undoShootoffRound(String compId) async {
    final c = await _row(TrainingTable.comps, compId);
    final view = await _compView(c);
    if (view.bracket?.any((m) => m.started) ?? false) {
      throw const CompError.bracketStarted();
    }
    if (view.shootoffRounds.isEmpty) return;
    await _deleteMatches(compId);
    await _setSeeds(view, const []);
    await _channel.save(TrainingTable.comps, {
      ...c.data,
      'status': CompStatus.shootoff.name,
      'shootoffs': [
        for (final r in view.shootoffRounds.take(
          view.shootoffRounds.length - 1,
        ))
          r.toJson(),
      ],
    });
    _changed();
  }

  /// Строит сетку по таблице. Равенство на черте —
  /// [CompError.shootoffNeeded] (статус «перестрелка»).
  Future<void> buildCompBracket(String compId) async {
    final c = await _row(TrainingTable.comps, compId);
    final view = await _compView(c);
    if (view.bracket?.any((m) => m.started) ?? false) {
      throw const CompError.bracketStarted();
    }
    if (!view.qualDone) throw const CompError.qualOpen();
    if (view.shootoff != null) {
      if (view.status != CompStatus.shootoff) {
        await _channel.save(TrainingTable.comps, {
          ...c.data,
          'status': CompStatus.shootoff.name,
        });
        _changed();
      }
      throw view.shootoff!;
    }
    await _deleteMatches(compId);
    await _setSeeds(view, view.cut!.seeds);
    await _channel.save(TrainingTable.comps, {
      ...c.data,
      'status': CompStatus.bracket.name,
    });
    _changed();
  }

  /// Подход номер [endNo] (1–3) стороны [side] ('a' или 'b') в матче
  /// круга [round], места [slot].
  Future<void> setMatchEnd(
    String compId,
    int round,
    int slot,
    int endNo,
    String side, {
    int? hits,
    List<int>? scores,
  }) async {
    if (side != 'a' && side != 'b') throw ArgumentError('side: $side');
    final view = (await comp(compId))!;
    final m = _match(view, round, slot);
    if (view.status == CompStatus.finished) {
      throw const CompError.bracketStarted();
    }
    if (!m.ready) throw StateError('match $round:$slot is not ready');
    final end = _checkEnd(view, hits, scores);
    final key = side == 'a' ? 'ends_a' : 'ends_b';
    final row = await _matchRowOf(compId, round, slot);
    final ends = [
      for (final e in (row?.data[key] as List?) ?? const [])
        CompEnd.fromJson(e),
    ];
    if (endNo < 1 || endNo > compMatchEnds || endNo > ends.length + 1) {
      throw RangeError.range(endNo, 1, ends.length + 1, 'endNo');
    }
    if (endNo <= ends.length) {
      ends[endNo - 1] = end;
    } else {
      ends.add(end);
    }
    final data = <String, Object?>{
      ...?row?.data,
      'id': row?.key ?? _newId(),
      'comp_id': compId,
      'round': round,
      'slot': slot,
      'entry_a': m.a,
      'entry_b': m.b,
      'ends_a': row?.data['ends_a'] ?? const <Object?>[],
      'ends_b': row?.data['ends_b'] ?? const <Object?>[],
      'deleted_at': null,
    };
    data[key] = [for (final e in ends) e.toJson()];
    // Правка, которая убрала ничью, снимает перестрелку.
    final a = [for (final e in data['ends_a']! as List) CompEnd.fromJson(e)];
    final b = [for (final e in data['ends_b']! as List) CompEnd.fromJson(e)];
    int sum(List<CompEnd> l) => l.fold(0, (s, e) => s + e.points);
    if (a.length < compMatchEnds ||
        b.length < compMatchEnds ||
        sum(a) != sum(b)) {
      data['shootoff_winner'] = null;
    }
    await _checkDownstream(view, round, slot, data);
    await _channel.save(TrainingTable.compMatches, data);
    _changed();
  }

  /// Ничья в матче: кто ближе к центру.
  Future<void> setMatchShootoff(
    String compId,
    int round,
    int slot,
    String? side,
  ) async {
    if (side != null && side != 'a' && side != 'b') {
      throw ArgumentError('side: $side');
    }
    final view = (await comp(compId))!;
    if (view.status == CompStatus.finished) {
      throw const CompError.bracketStarted();
    }
    final row = await _matchRowOf(compId, round, slot);
    if (row == null) throw StateError('match $round:$slot has no ends');
    final data = {...row.data, 'shootoff_winner': side};
    await _checkDownstream(view, round, slot, data);
    await _channel.save(TrainingTable.compMatches, data);
    _changed();
  }

  /// Завершает: все матчи сыграны, иначе [CompError.matchesOpen].
  Future<void> finishComp(String compId) async {
    final c = await _row(TrainingTable.comps, compId);
    final view = await _compView(c);
    final places = view.places;
    if (places == null) throw const CompError.matchesOpen();
    await _channel.save(TrainingTable.comps, {
      ...c.data,
      'status': CompStatus.finished.name,
      'finished_at': _iso(_clock.now()),
      // Места — для страницы соревнования в клубе (сервер их не считает).
      'results': [
        for (final p in places) {'entry_id': p.entryId, 'place': p.place},
      ],
    });
    _changed();
  }

  /// Удаляет соревнование со всеми строками.
  Future<void> deleteComp(String compId) async {
    final entries = [
      for (final r in await _store.rows(ownerId, TrainingTable.compEntries))
        if (r.data['comp_id'] == compId && !r.deleted) r.key,
    ];
    for (final r in await _store.rows(ownerId, TrainingTable.compEnds)) {
      if (!r.deleted && entries.contains(r.data['entry_id'])) {
        await _channel.delete(TrainingTable.compEnds, r.key);
      }
    }
    await _deleteMatches(compId);
    for (final e in entries) {
      await _channel.delete(TrainingTable.compEntries, e);
    }
    await _channel.delete(TrainingTable.comps, compId);
    _changed();
  }

  // ---- внутреннее ----

  /// Соревнование с сеткой или лесенкой (не доска и не выбывание).
  static bool _isComp(TrainingRow c) {
    final k = c.data['kind'];
    return k == null || k == 'comp';
  }

  Future<CompView> _compView(TrainingRow c) async {
    final compId = c.key;
    final maxZone = targetOf(c.data['discipline_key'] as String?)?.maxZone ?? 1;
    final entryRows = [
      for (final r in await _store.rows(ownerId, TrainingTable.compEntries))
        if (!r.deleted && r.data['comp_id'] == compId) r,
    ];
    final ids = {for (final r in entryRows) r.key};
    final endsBy = <String, Map<int, CompEnd>>{};
    final endRows = <TrainingRow>[];
    for (final r in await _store.rows(ownerId, TrainingTable.compEnds)) {
      final e = r.data['entry_id'];
      if (r.deleted || !ids.contains(e)) continue;
      endRows.add(r);
      (endsBy[e! as String] ??= {})[_int(r.data['end_no']) ?? 0] = CompEnd(
        hits: _int(r.data['hits']),
        scores: switch (r.data['scores']) {
          final List<Object?> l => [for (final x in l) _int(x) ?? 0],
          _ => null,
        },
      );
    }
    final matchRows = [
      for (final r in await _store.rows(ownerId, TrainingTable.compMatches))
        if (!r.deleted && r.data['comp_id'] == compId) r,
    ];
    final entries = [
      for (final r in entryRows)
        CompEntryInfo._(r, endsBy[r.key] ?? const {}, maxZone),
    ]..sort((a, b) => a.row.key.compareTo(b.row.key));

    final format = FinalFormat.fromWire(c.data['final_format']);
    final slots =
        BracketSize.fromSlots(_int(c.data['bracket_size'])) ?? BracketSize.semi;
    final finalSize = format == FinalFormat.ladder
        ? (_int(c.data['bracket_size']) ?? ladderMax)
        : slots.slots;
    final cutN = finalSize < entries.length ? finalSize : entries.length;
    final table = standings([
      for (final e in entries)
        QualRow(entryId: e.id, total: e.total, centre: e.centre),
    ], cut: cutN);
    final rounds = [
      for (final r in (c.data['shootoffs'] as List?) ?? const [])
        if (r is Map) ShootoffRound.fromJson(r.cast<String, Object?>()),
    ];
    CutResult? cut;
    CompError? shootoff;
    try {
      cut = resolveCut(table, cutN, rounds, drawSeed: compId);
    } on CompError catch (e) {
      shootoff = e;
    }

    final status = CompStatus.fromWire(c.data['status']);
    List<BracketMatch>? bracket;
    List<FinalPlace>? finalPlaces;
    final seeded = [...entries.where((e) => e.seed != null)]
      ..sort((a, b) => a.seed!.compareTo(b.seed!));
    if ((status == CompStatus.bracket || status == CompStatus.finished) &&
        seeded.isNotEmpty) {
      final seeds = [for (final e in seeded) e.id];
      bracket = _buildFinal(
        format,
        seeds,
        slots,
        bronze: c.data['bronze'] as bool? ?? true,
        results: {
          for (final r in matchRows)
            (_int(r.data['round']) ?? 0, _int(r.data['slot']) ?? 0): _resultOf(
              r,
            ),
        },
      );
      if (bracket.every((m) => m.done)) {
        final outIds = cut == null
            ? [
                for (final s in table)
                  if (!seeds.contains(s.entryId)) s.entryId,
              ]
            : cut.out;
        finalPlaces = format == FinalFormat.ladder
            ? ladderPlaces(
                bracket,
                out: outIds,
                outGroup: cut?.outGroup ?? const {},
              )
            : places(
                bracket,
                seeds: seeds,
                out: outIds,
                outGroup: cut?.outGroup ?? const {},
              );
      }
    }
    final all = [c, ...entryRows, ...endRows, ...matchRows];
    return CompView._(
      row: c,
      entries: entries,
      table: table,
      shootoffRounds: rounds,
      shootoff: shootoff,
      cut: cut,
      bracket: bracket,
      places: finalPlaces,
      rejected: all.map((r) => r.rejected).whereType<String>().firstOrNull,
      unsent: all.any((r) => r.dirty),
    );
  }

  /// Сетка или лесенка по посевам.
  static List<BracketMatch> _buildFinal(
    FinalFormat format,
    List<String> seeds,
    BracketSize size, {
    required bool bronze,
    required Map<(int, int), MatchResult> results,
  }) => format == FinalFormat.ladder
      ? buildLadder(seeds, results: results)
      : buildBracket(seeds, size, bronze: bronze, results: results);

  static MatchResult _resultOf(TrainingRow r) {
    List<int> sums(Object? l) => [
      for (final e in (l as List?) ?? const []) CompEnd.fromJson(e).points,
    ];
    return MatchResult(
      endsA: sums(r.data['ends_a']),
      endsB: sums(r.data['ends_b']),
      shootoffWinner: r.data['shootoff_winner'] as String?,
    );
  }

  CompEnd _checkEnd(CompView view, int? hits, List<int>? scores) {
    if ((hits == null) == (scores == null)) {
      throw ArgumentError('exactly one of hits and scores');
    }
    if (view.scoring == Scoring.hits) {
      if (hits == null) throw ArgumentError('hits expected');
      if (hits < 0 || hits > view.arrows) {
        throw RangeError.range(hits, 0, view.arrows, 'hits');
      }
      return CompEnd(hits: hits);
    }
    if (scores == null) throw ArgumentError('scores expected');
    final zones = view.target?.zones ?? const [0, 1];
    if (scores.length != view.arrows || !scores.every(zones.contains)) {
      throw ArgumentError('scores: $scores');
    }
    return CompEnd(scores: List.unmodifiable(scores));
  }

  BracketMatch _match(CompView view, int round, int slot) {
    final b = view.bracket;
    if (b == null) throw StateError('no bracket yet');
    for (final m in b) {
      if (m.round == round && m.slot == slot) return m;
    }
    throw StateError('no match $round:$slot');
  }

  Future<TrainingRow?> _matchRowOf(String compId, int round, int slot) async {
    for (final r in await _store.rows(ownerId, TrainingTable.compMatches)) {
      if (!r.deleted &&
          r.data['comp_id'] == compId &&
          _int(r.data['round']) == round &&
          _int(r.data['slot']) == slot) {
        return r;
      }
    }
    return null;
  }

  /// Правка матча не должна менять соперников уже начатых матчей дальше
  /// по сетке.
  Future<void> _checkDownstream(
    CompView view,
    int round,
    int slot,
    Map<String, Object?> data,
  ) async {
    final rows = [
      for (final r in await _store.rows(ownerId, TrainingTable.compMatches))
        if (!r.deleted && r.data['comp_id'] == view.id) r,
    ];
    final results = {
      for (final r in rows)
        (_int(r.data['round']) ?? 0, _int(r.data['slot']) ?? 0): _resultOf(r),
    };
    results[(round, slot)] = _resultOf(
      TrainingRow(
        table: TrainingTable.compMatches,
        data: {...data, 'client_updated_at': ''},
      ),
    );
    final seeds = [
      for (final e in [
        ...view.entries.where((e) => e.seed != null),
      ]..sort((a, b) => a.seed!.compareTo(b.seed!)))
        e.id,
    ];
    final next = _buildFinal(
      view.finalFormat,
      seeds,
      view.bracketSize,
      bronze: view.bronze,
      results: results,
    );
    for (final m in next) {
      if (m.round <= round || !m.started) continue;
      final old = _match(view, m.round, m.slot);
      if (old.a != m.a || old.b != m.b) {
        throw const CompError.bracketStarted();
      }
    }
  }

  Future<void> _resetToQual(CompView view) async {
    await _deleteMatches(view.id);
    await _setSeeds(view, const []);
    await _channel.save(TrainingTable.comps, {
      ...view.row.data,
      'status': CompStatus.qual.name,
      'shootoffs': const <Object?>[],
    });
  }

  Future<void> _setSeeds(CompView view, List<String> seeds) async {
    for (final e in view.entries) {
      final i = seeds.indexOf(e.id);
      final seed = i < 0 ? null : i + 1;
      if (e.seed == seed) continue;
      await _channel.save(TrainingTable.compEntries, {
        ...e.row.data,
        'seed': seed,
      });
    }
  }

  Future<void> _deleteMatches(String compId) async {
    for (final r in await _store.rows(ownerId, TrainingTable.compMatches)) {
      if (!r.deleted && r.data['comp_id'] == compId) {
        await _channel.delete(TrainingTable.compMatches, r.key);
      }
    }
  }
}
