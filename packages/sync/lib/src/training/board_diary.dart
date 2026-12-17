part of 'diary.dart';

/// Общая доска (подготовка к пилоту, часть 3): один телефон ведёт
/// попадания группы по сериям вместо доски с маркером. По устройству это
/// клубное соревнование без сетки — строка `training_comp` с
/// `kind = 'board'`, те же участники (`training_comp_entry`) и подходы
/// (`training_comp_end` с номером круга `round_no`). Ведёт любой член клуба.
/// По «Завершить» сервер кладёт каждому члену клуба копию в тренировки.

/// Вид строки `training_comp`: соревнование с сеткой или общая доска.
const boardKind = 'board';

/// Сколько кругов и серий в круге можно завести (как проверка в базе).
const maxBoardRounds = 20;
const maxBoardEnds = 30;

/// Открытый тур недели (спецификация 2026-12-17-open-round-design.md):
/// каждую неделю все клубы стреляют на общей доске Жамбы, 30 м, 5×5.
/// Неделя — с понедельника по воскресенье по времени Казахстана (UTC+5).
const openRoundTarget = 'jamby';
const openRoundEnds = 5;
const openRoundArrows = 5;
const openRoundDistanceM = 30.0;

/// Понедельник недели тура, в которую попадает [at] (дата в UTC, 00:00).
DateTime openRoundWeekOf(DateTime at) {
  final kz = at.toUtc().add(const Duration(hours: 5));
  final day = DateTime.utc(kz.year, kz.month, kz.day);
  return day.subtract(Duration(days: day.weekday - DateTime.monday));
}

/// Когда кончается неделя тура [week] (понедельник): следующий понедельник
/// 00:00 по Казахстану.
DateTime openRoundWeekEnd(DateTime week) => DateTime.utc(
  week.year,
  week.month,
  week.day + 7,
).subtract(const Duration(hours: 5));

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Настройки новой доски.
final class BoardSetup {
  const BoardSetup({
    required this.clubId,
    required this.entrants,
    this.targetKey,
    this.targetLabel,
    this.distanceM,
    this.ends = 5,
    this.arrows = 5,
    this.openRound = false,
  });

  /// Доска открытого тура этой недели: мишень, дистанция и формат —
  /// стандартные ([openRoundTarget], 5×5), [targetKey] и прочее не важны.
  final bool openRound;

  final String clubId;

  /// Мишень каталога; `null` — своя с названием [targetLabel] (попал / мимо).
  final String? targetKey;
  final String? targetLabel;
  final double? distanceM;

  /// Серий в круге и стрел в серии.
  final int ends;
  final int arrows;
  final List<CompEntrant> entrants;
}

/// Что нельзя сделать с доской.
enum BoardErrorKind {
  /// Ни одной серии не записано — завершать нечего.
  empty,

  /// Новый круг, пока в текущем ничего не записано.
  roundEmpty,

  /// Для сетки нужно хотя бы двое со стрельбой в последнем круге.
  needTwo,

  /// Доска завершена: состав и круги уже не меняются.
  finished,

  /// Доска открытого тура: формат 5×5 в один круг, без сетки.
  openRound,
}

final class BoardError implements Exception {
  const BoardError(this.kind);

  final BoardErrorKind kind;

  @override
  String toString() => 'BoardError.${kind.name}';
}

/// Человек на доске.
final class BoardEntry {
  BoardEntry._(this.row, this.ends, this.maxZone);

  final TrainingRow row;

  /// Серии по (круг, номер серии), оба с 1.
  final Map<(int, int), CompEnd> ends;
  final int maxZone;

  String get id => row.key;
  String get name => row.data['display_name'] as String? ?? '';
  String? get memberUserId => row.data['member_user_id'] as String?;
  bool get guest => memberUserId == null;

  CompEnd? end(int round, int endNo) => ends[(round, endNo)];

  /// Сумма за круг [round].
  int roundTotal(int round) => ends.entries
      .where((e) => e.key.$1 == round)
      .fold(0, (a, e) => a + e.value.points);

  /// Сумма за всю доску.
  int get total => ends.values.fold(0, (a, e) => a + e.points);

  /// Стрел за круг [round] (или всего) — для процента.
  int arrowsIn(int? round, int arrows) =>
      ends.keys.where((k) => round == null || k.$1 == round).length * arrows;

  int _centre(int? round) => maxZone <= 1
      ? 0
      : ends.entries
            .where((e) => round == null || e.key.$1 == round)
            .fold(
              0,
              (a, e) =>
                  a + (e.value.scores?.where((s) => s == maxZone).length ?? 0),
            );

  bool hasRound(int round) => ends.keys.any((k) => k.$1 == round);
}

/// Общая доска целиком.
final class BoardView {
  BoardView._({
    required this.row,
    required this.entries,
    required this.rejected,
    required this.unsent,
  });

  final TrainingRow row;

  /// Люди на доске по имени (порядок строк не прыгает при вводе).
  final List<BoardEntry> entries;

  /// Сервер отклонил строку доски (`club_not_member` …).
  final String? rejected;

  /// Есть неотправленные правки.
  final bool unsent;

  String get id => row.key;
  String get clubId => row.data['club_id']! as String;
  String? get targetKey => row.data['discipline_key'] as String?;
  String? get targetLabel => row.data['discipline_label'] as String?;
  TrainingTarget? get target => targetOf(targetKey);
  double? get distanceM => _double(row.data['distance_m']);

  /// Серий в текущем (последнем) круге.
  int get ends => _int(row.data['ends']) ?? 0;
  int get arrows => _int(row.data['arrows']) ?? 0;

  /// Кругов начато; текущий — последний.
  int get rounds => _int(row.data['rounds']) ?? 1;

  /// Понедельник недели открытого тура; `null` — обычная доска.
  DateTime? get openWeek => switch (row.data['open_week']) {
    final String s => DateTime.tryParse('${s.substring(0, 10)}T00:00:00Z'),
    _ => null,
  };
  bool get openRound => openWeek != null;
  Scoring get scoring => Scoring.fromWire(row.data['scoring']) ?? Scoring.hits;
  bool get finished =>
      CompStatus.fromWire(row.data['status']) == CompStatus.finished;
  DateTime get startedAt => _time(row.data['started_at'])!;
  DateTime? get finishedAt => _time(row.data['finished_at']);

  /// Серий в круге [round]: у текущего — как задано, у прошлых — сколько
  /// записано у кого-нибудь.
  int endsIn(int round) {
    var n = round == rounds ? ends : 0;
    for (final e in entries) {
      for (final k in e.ends.keys) {
        if (k.$1 == round && k.$2 > n) n = k.$2;
      }
    }
    return n;
  }

  /// Серия, которую обычно вводят сейчас: первая в текущем круге, где
  /// записаны не все; все записаны — последняя.
  int get nextEnd {
    for (var i = 1; i <= ends; i++) {
      if (entries.any((e) => e.end(rounds, i) == null)) return i;
    }
    return ends < 1 ? 1 : ends;
  }

  /// Места за круг [round]; `null` — за всю доску. Равные делят место.
  List<Standing> places([int? round]) => standings([
    for (final e in entries)
      QualRow(
        entryId: e.id,
        total: round == null ? e.total : e.roundTotal(round),
        centre: e._centre(round),
      ),
  ], cut: entries.length);

  BoardEntry? entry(String id) {
    for (final e in entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Записана хоть одна серия.
  bool get hasEnds => entries.any((e) => e.ends.isNotEmpty);
}

/// Общая доска в дневнике того, кто её ведёт: строки ходят каналом
/// тренировок, без сети всё работает.
extension BoardDiary on TrainingDiary {
  /// Начинает доску; ответ — её id.
  Future<String> startBoard(BoardSetup s) async {
    if (s.entrants.isEmpty) throw ArgumentError('at least one entrant');
    if (s.ends < 1 || s.ends > maxBoardEnds) {
      throw RangeError.range(s.ends, 1, maxBoardEnds);
    }
    if (s.arrows < 1 || s.arrows > 36) throw RangeError.range(s.arrows, 1, 36);
    if (s.openRound) {
      return _startOpenRound(s);
    }
    final target = targetOf(s.targetKey);
    final id = _newId();
    await _channel.save(TrainingTable.comps, {
      'id': id,
      'kind': boardKind,
      'session_id': null,
      'club_id': s.clubId,
      'discipline_key': target?.key,
      'discipline_label': target == null ? _clip(s.targetLabel, 100) : null,
      'distance_m': s.distanceM ?? target?.distanceM,
      'ends': s.ends,
      'arrows': s.arrows,
      'rounds': 1,
      'scoring': target == null || target.hitsOnly ? 'hits' : 'zones',
      'bracket_size': null,
      'bronze': false,
      'status': CompStatus.qual.name,
      'shootoffs': const <Object?>[],
      'started_at': _iso(_clock.now()),
      'finished_at': null,
      'deleted_at': null,
    });
    for (final e in s.entrants) {
      await _saveEntrant(id, e);
    }
    _changed();
    return id;
  }

  Future<String> _startOpenRound(BoardSetup s) async {
    final now = _clock.now();
    final id = _newId();
    await _channel.save(TrainingTable.comps, {
      'id': id,
      'kind': boardKind,
      'session_id': null,
      'club_id': s.clubId,
      'discipline_key': openRoundTarget,
      'discipline_label': null,
      'distance_m': openRoundDistanceM,
      'ends': openRoundEnds,
      'arrows': openRoundArrows,
      'rounds': 1,
      'scoring': 'hits',
      'bracket_size': null,
      'bronze': false,
      'status': CompStatus.qual.name,
      'shootoffs': const <Object?>[],
      'open_week': _ymd(openRoundWeekOf(now)),
      'started_at': _iso(now),
      'finished_at': null,
      'deleted_at': null,
    });
    for (final e in s.entrants) {
      await _saveEntrant(id, e);
    }
    _changed();
    return id;
  }

  /// Доска [boardId]; нет, удалена или это соревнование — `null`.
  Future<BoardView?> board(String boardId) async {
    final c = await _store.row(ownerId, TrainingTable.comps, boardId);
    if (c == null || c.deleted || c.data['kind'] != boardKind) return null;
    return _boardView(c);
  }

  /// Доски клуба [clubId] (или все), новые сверху.
  Future<List<BoardView>> boards({String? clubId}) async {
    final out = <BoardView>[];
    for (final c in await _store.rows(ownerId, TrainingTable.comps)) {
      if (c.deleted || c.data['kind'] != boardKind) continue;
      if (clubId != null && c.data['club_id'] != clubId) continue;
      out.add(await _boardView(c));
    }
    return out..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }

  /// Вид доски сейчас и после каждой правки.
  Stream<BoardView?> watchBoard(String boardId) async* {
    yield await board(boardId);
    await for (final _ in changes) {
      yield await board(boardId);
    }
  }

  /// Добавляет человека (можно и после начала); ответ — id строки.
  Future<String> addBoardEntrant(String boardId, CompEntrant e) async {
    final v = await _boardOrThrow(boardId);
    if (v.finished) throw const BoardError(BoardErrorKind.finished);
    if (e.memberUserId != null &&
        v.entries.any((x) => x.memberUserId == e.memberUserId)) {
      return v.entries.firstWhere((x) => x.memberUserId == e.memberUserId).id;
    }
    final id = await _saveEntrant(boardId, e);
    _changed();
    return id;
  }

  /// Убирает человека с доски вместе с его сериями.
  Future<void> removeBoardEntrant(String entryId) async {
    final entry = await _row(TrainingTable.compEntries, entryId);
    final v = await _boardOrThrow(entry.data['comp_id']! as String);
    if (v.finished) throw const BoardError(BoardErrorKind.finished);
    for (final r in await _store.rows(ownerId, TrainingTable.compEnds)) {
      if (!r.deleted && r.data['entry_id'] == entryId) {
        await _channel.delete(TrainingTable.compEnds, r.key);
      }
    }
    await _channel.delete(TrainingTable.compEntries, entryId);
    _changed();
  }

  /// Серия [endNo] круга [round] (по умолчанию текущего) у [entryId].
  /// После «Завершить» правка тоже можно: копии у участников обновятся.
  Future<void> setBoardEnd(
    String entryId,
    int endNo, {
    int? round,
    int? hits,
    List<int>? scores,
  }) async {
    final entry = await _row(TrainingTable.compEntries, entryId);
    final v = await _boardOrThrow(entry.data['comp_id']! as String);
    final r = round ?? v.rounds;
    if (r < 1 || r > v.rounds) throw RangeError.range(r, 1, v.rounds, 'round');
    final max = r == v.rounds ? v.ends : v.endsIn(r);
    if (endNo < 1 || endNo > max) {
      throw RangeError.range(endNo, 1, max, 'endNo');
    }
    final end = _checkBoardEnd(v, hits, scores);
    final old = await _boardEndRow(entryId, r, endNo);
    await _channel.save(TrainingTable.compEnds, {
      ...?old?.data,
      'id': old?.key ?? _newId(),
      'entry_id': entryId,
      'round_no': r,
      'end_no': endNo,
      'arrows': v.arrows,
      'hits': end.hits,
      'scores': end.scores,
      'deleted_at': null,
    });
    _changed();
  }

  /// Стирает серию (ошибся человеком).
  Future<void> deleteBoardEnd(String entryId, int endNo, {int? round}) async {
    final entry = await _row(TrainingTable.compEntries, entryId);
    final v = await _boardOrThrow(entry.data['comp_id']! as String);
    final old = await _boardEndRow(entryId, round ?? v.rounds, endNo);
    if (old == null) return;
    await _channel.delete(TrainingTable.compEnds, old.key);
    _changed();
  }

  /// «Ещё одна серия» в текущем круге.
  Future<void> addBoardSeries(String boardId) async {
    final v = await _boardOrThrow(boardId);
    if (v.openRound) throw const BoardError(BoardErrorKind.openRound);
    if (v.finished) throw const BoardError(BoardErrorKind.finished);
    if (v.ends >= maxBoardEnds) {
      throw RangeError.range(v.ends + 1, 1, maxBoardEnds);
    }
    await _channel.save(TrainingTable.comps, {
      ...v.row.data,
      'ends': v.ends + 1,
    });
    _changed();
  }

  /// «Ещё круг»: новая таблица в той же доске, серий — как в прошлом круге.
  Future<void> newBoardRound(String boardId) async {
    final v = await _boardOrThrow(boardId);
    if (v.openRound) throw const BoardError(BoardErrorKind.openRound);
    if (v.finished) throw const BoardError(BoardErrorKind.finished);
    if (!v.entries.any((e) => e.hasRound(v.rounds))) {
      throw const BoardError(BoardErrorKind.roundEmpty);
    }
    if (v.rounds >= maxBoardRounds) {
      throw RangeError.range(v.rounds + 1, 1, maxBoardRounds);
    }
    await _channel.save(TrainingTable.comps, {
      ...v.row.data,
      'rounds': v.rounds + 1,
      'ends': v.endsIn(v.rounds),
    });
    _changed();
  }

  /// «Завершить»: копии уходят каждому члену клуба, когда телефон выйдет
  /// в сеть.
  Future<void> finishBoard(String boardId) async {
    final v = await _boardOrThrow(boardId);
    if (v.finished) return;
    if (!v.hasEnds) throw const BoardError(BoardErrorKind.empty);
    // Пустой последний круг (нажали «Ещё круг» и не стреляли) не нужен.
    final rounds = v.entries.any((e) => e.hasRound(v.rounds))
        ? v.rounds
        : v.rounds - 1;
    await _channel.save(TrainingTable.comps, {
      ...v.row.data,
      'rounds': rounds,
      'ends': rounds == v.rounds ? v.ends : v.endsIn(rounds),
      'status': CompStatus.finished.name,
      'finished_at': _iso(_clock.now()),
    });
    _changed();
  }

  /// «Сыграть сетку»: последний круг доски становится квалификацией нового
  /// клубного соревнования (ведёт любой член клуба, как и доску). Остальные круги остаются тренировкой: доска завершается, а если
  /// других кругов нет — удаляется. Ответ — id соревнования.
  Future<String> playBoardBracket(
    String boardId, {
    BracketSize? bracket,
    bool bronze = true,
  }) async {
    final v = await _boardOrThrow(boardId);
    if (v.openRound) throw const BoardError(BoardErrorKind.openRound);
    final last = v.rounds;
    final shooters = [
      for (final e in v.entries)
        if (e.hasRound(last)) e,
    ];
    if (shooters.length < 2) throw const BoardError(BoardErrorKind.needTwo);
    final ends = v.endsIn(last);
    final compId = await startComp(
      CompSetup(
        clubId: v.clubId,
        targetKey: v.targetKey,
        targetLabel: v.targetLabel,
        distanceM: v.distanceM,
        ends: ends,
        arrows: v.arrows,
        bracket: bracket,
        bronze: bronze,
        originBoardId: v.id,
        entrants: [
          for (final e in shooters)
            CompEntrant(displayName: e.name, memberUserId: e.memberUserId),
        ],
      ),
    );
    final made = [...(await comp(compId))!.entries];
    for (final e in shooters) {
      // Тот же человек: член клуба по id, гость по имени (одноимённые гости
      // разбираются по очереди).
      final to = made.firstWhere(
        (x) => x.memberUserId == e.memberUserId && x.name == e.name,
      );
      made.remove(to);
      for (var i = 1; i <= ends; i++) {
        final end = e.end(last, i);
        if (end == null) continue;
        await _channel.save(TrainingTable.compEnds, {
          'id': _newId(),
          'entry_id': to.id,
          'round_no': 1,
          'end_no': i,
          'arrows': v.arrows,
          'hits': end.hits,
          'scores': end.scores,
          'deleted_at': null,
        });
      }
    }
    // Круг ушёл в соревнование: у доски его больше нет.
    for (final e in v.entries) {
      for (var i = 1; i <= v.endsIn(last); i++) {
        final old = await _boardEndRow(e.id, last, i);
        if (old != null) await _channel.delete(TrainingTable.compEnds, old.key);
      }
    }
    final left = await _boardOrThrow(boardId);
    if (!left.hasEnds) {
      await deleteBoard(boardId);
    } else if (!left.finished) {
      final rounds = last - 1;
      await _channel.save(TrainingTable.comps, {
        ...left.row.data,
        'rounds': rounds,
        'ends': left.endsIn(rounds),
        'status': CompStatus.finished.name,
        'finished_at': _iso(_clock.now()),
      });
    }
    _changed();
    return compId;
  }

  /// Удаляет доску со всеми строками (копии у участников тоже уйдут).
  Future<void> deleteBoard(String boardId) => deleteComp(boardId);

  // ---- внутреннее ----

  Future<String> _saveEntrant(String boardId, CompEntrant e) async {
    final name = _clip(e.displayName, 100);
    if (name == null) throw ArgumentError('entrant name');
    final id = _newId();
    await _channel.save(TrainingTable.compEntries, {
      'id': id,
      'comp_id': boardId,
      'member_user_id': e.memberUserId,
      'display_name': name,
      'guest': e.memberUserId == null,
      'seed': null,
      'deleted_at': null,
    });
    return id;
  }

  Future<BoardView> _boardOrThrow(String boardId) async {
    final v = await board(boardId);
    if (v == null) throw StateError('no board $boardId');
    return v;
  }

  Future<TrainingRow?> _boardEndRow(
    String entryId,
    int round,
    int endNo,
  ) async {
    for (final r in await _store.rows(ownerId, TrainingTable.compEnds)) {
      if (!r.deleted &&
          r.data['entry_id'] == entryId &&
          (_int(r.data['round_no']) ?? 1) == round &&
          _int(r.data['end_no']) == endNo) {
        return r;
      }
    }
    return null;
  }

  CompEnd _checkBoardEnd(BoardView v, int? hits, List<int>? scores) {
    if ((hits == null) == (scores == null)) {
      throw ArgumentError('exactly one of hits and scores');
    }
    if (v.scoring == Scoring.hits) {
      if (hits == null) throw ArgumentError('hits expected');
      if (hits < 0 || hits > v.arrows) {
        throw RangeError.range(hits, 0, v.arrows, 'hits');
      }
      return CompEnd(hits: hits);
    }
    if (scores == null) throw ArgumentError('scores expected');
    final zones = v.target?.zones ?? const [0, 1];
    if (scores.length != v.arrows || !scores.every(zones.contains)) {
      throw ArgumentError('scores: $scores');
    }
    return CompEnd(scores: List.unmodifiable(scores));
  }

  Future<BoardView> _boardView(TrainingRow c) async {
    final maxZone = targetOf(c.data['discipline_key'] as String?)?.maxZone ?? 1;
    final entryRows = [
      for (final r in await _store.rows(ownerId, TrainingTable.compEntries))
        if (!r.deleted && r.data['comp_id'] == c.key) r,
    ];
    final ids = {for (final r in entryRows) r.key};
    final endsBy = <String, Map<(int, int), CompEnd>>{};
    final endRows = <TrainingRow>[];
    for (final r in await _store.rows(ownerId, TrainingTable.compEnds)) {
      final e = r.data['entry_id'];
      if (r.deleted || !ids.contains(e)) continue;
      endRows.add(r);
      (endsBy[e! as String] ??= {})[(
        _int(r.data['round_no']) ?? 1,
        _int(r.data['end_no']) ?? 0,
      )] = CompEnd(
        hits: _int(r.data['hits']),
        scores: switch (r.data['scores']) {
          final List<Object?> l => [for (final x in l) _int(x) ?? 0],
          _ => null,
        },
      );
    }
    final entries =
        [
          for (final r in entryRows)
            BoardEntry._(r, endsBy[r.key] ?? const {}, maxZone),
        ]..sort((a, b) {
          final n = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          return n != 0 ? n : a.id.compareTo(b.id);
        });
    final all = [c, ...entryRows, ...endRows];
    return BoardView._(
      row: c,
      entries: entries,
      rejected: all.map((r) => r.rejected).whereType<String>().firstOrNull,
      unsent: all.any((r) => r.dirty),
    );
  }
}
