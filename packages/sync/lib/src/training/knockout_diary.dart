part of 'diary.dart';

/// Жамбы на выбывание (спецификация 2026-12-17-ladder-knockout-design.md,
/// п. 2): все стреляют по стреле, промах — выбыл, после круга дистанция
/// растёт на шаг. Строка `training_comp` с `kind = 'knockout'`; круг —
/// подход `training_comp_end` с `end_no` = номер круга. Ведёт любой член
/// клуба, как доску; по «Завершить» сервер кладёт членам клуба копии со
/// скрытой статистикой.

/// Вид строки `training_comp` для выбывания.
const knockoutKind = 'knockout';

/// Настройки выбывания.
final class KnockoutSetup {
  const KnockoutSetup({
    required this.clubId,
    required this.entrants,
    this.targetKey = 'jamby',
    this.startM = 30,
    this.stepM = 10,
    this.arrows = 1,
  });

  final String clubId;
  final List<CompEntrant> entrants;

  /// Мишень каталога (счёт «попал / мимо»).
  final String targetKey;

  /// Стартовая дистанция и шаг, м.
  final double startM;
  final double stepM;

  /// Стрел за круг: выбывает, кто не попал ни одной.
  final int arrows;
}

/// Что нельзя сделать с выбыванием.
enum KnockoutErrorKind {
  /// Игра уже завершена.
  finished,

  /// Ни одного решённого круга — завершать нечего.
  empty,

  /// Этот участник в текущем круге не стреляет (выбыл).
  notShooting,

  /// Кругов больше нет: игра решена или достигнут предел.
  noRound,
}

final class KnockoutError implements Exception {
  const KnockoutError(this.kind);

  final KnockoutErrorKind kind;

  @override
  String toString() => 'KnockoutError.${kind.name}';
}

/// Выбывание целиком.
final class KnockoutView {
  KnockoutView._({
    required this.row,
    required this.names,
    required this.guests,
    required this.hits,
    required this.state,
    required this.rejected,
    required this.unsent,
  });

  final TrainingRow row;

  /// Участники по id: имя и гость ли (порядок — по имени).
  final Map<String, String> names;
  final Set<String> guests;

  /// Попадания по (участник, круг).
  final Map<(String, int), int> hits;
  final KnockoutState state;

  final String? rejected;
  final bool unsent;

  String get id => row.key;
  String get clubId => row.data['club_id']! as String;
  String? get targetKey => row.data['discipline_key'] as String?;
  double get startM => _double(row.data['distance_m']) ?? 30;
  double get stepM => _double(row.data['distance_step_m']) ?? 10;
  int get arrows => _int(row.data['arrows']) ?? 1;
  bool get finished =>
      CompStatus.fromWire(row.data['status']) == CompStatus.finished;
  DateTime get startedAt => _time(row.data['started_at'])!;

  List<String> get entryIds => names.keys.toList();

  /// Места сейчас (во время игры оставшиеся делят первое).
  List<FinalPlace> get places => knockoutPlaces(state);
}

extension KnockoutDiary on TrainingDiary {
  /// Начинает выбывание; ответ — его id.
  Future<String> startKnockout(KnockoutSetup s) async {
    if (s.entrants.length < 2) throw ArgumentError('at least two entrants');
    if (s.startM <= 0 || s.startM > knockoutMaxDistanceM) {
      throw RangeError.range(s.startM, 1, knockoutMaxDistanceM, 'startM');
    }
    if (s.stepM < 0 || s.stepM > 50) {
      throw RangeError.range(s.stepM, 0, 50, 'stepM');
    }
    if (s.arrows < 1 || s.arrows > 5) throw RangeError.range(s.arrows, 1, 5);
    final target = targetOf(s.targetKey);
    final id = _newId();
    await _channel.save(TrainingTable.comps, {
      'id': id,
      'kind': knockoutKind,
      'session_id': null,
      'club_id': s.clubId,
      'discipline_key': target?.key ?? s.targetKey,
      'discipline_label': null,
      'distance_m': s.startM,
      'distance_step_m': s.stepM,
      'ends': 1,
      'arrows': s.arrows,
      'rounds': 1,
      'scoring': 'hits',
      'bracket_size': null,
      'bronze': false,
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

  /// Выбывание [id]; нет, удалено или это не выбывание — `null`.
  Future<KnockoutView?> knockout(String id) async {
    final c = await _store.row(ownerId, TrainingTable.comps, id);
    if (c == null || c.deleted || c.data['kind'] != knockoutKind) return null;
    return _knockoutView(c);
  }

  /// Выбывания клуба [clubId] (или все), новые сверху.
  Future<List<KnockoutView>> knockouts({String? clubId}) async {
    final out = <KnockoutView>[];
    for (final c in await _store.rows(ownerId, TrainingTable.comps)) {
      if (c.deleted || c.data['kind'] != knockoutKind) continue;
      if (clubId != null && c.data['club_id'] != clubId) continue;
      out.add(await _knockoutView(c));
    }
    return out..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }

  Stream<KnockoutView?> watchKnockout(String id) async* {
    yield await knockout(id);
    await for (final _ in changes) {
      yield await knockout(id);
    }
  }

  /// Выстрел участника [entryId] в текущем круге: [hits] попаданий из
  /// стрел круга. Повторный ввод в том же круге его поправляет.
  Future<void> setKnockoutShot(
    String knockoutId,
    String entryId,
    int hits,
  ) async {
    final v = await _knockoutOrThrow(knockoutId);
    if (v.finished) throw const KnockoutError(KnockoutErrorKind.finished);
    final round = v.state.current;
    if (round == null) throw const KnockoutError(KnockoutErrorKind.noRound);
    if (!round.shooters.contains(entryId)) {
      throw const KnockoutError(KnockoutErrorKind.notShooting);
    }
    if (hits < 0 || hits > v.arrows) {
      throw RangeError.range(hits, 0, v.arrows, 'hits');
    }
    final old = await _knockoutEndRow(entryId, round.no);
    await _channel.save(TrainingTable.compEnds, {
      ...?old?.data,
      'id': old?.key ?? _newId(),
      'entry_id': entryId,
      'round_no': 1,
      'end_no': round.no,
      'arrows': v.arrows,
      'hits': hits,
      'scores': null,
      'deleted_at': null,
    });
    _changed();
  }

  /// «Отменить»: убирает выстрелы текущего круга, а если их нет — снова
  /// открывает последний решённый круг (ошибка в последнем выстреле).
  Future<void> undoKnockout(String knockoutId) async {
    final v = await _knockoutOrThrow(knockoutId);
    if (v.finished) throw const KnockoutError(KnockoutErrorKind.finished);
    final rounds = v.state.rounds;
    if (rounds.isEmpty) return;
    final last = rounds.last;
    final hasShots = last.shooters.any(
      (id) => v.hits.containsKey((id, last.no)),
    );
    final target = hasShots || rounds.length == 1 ? last.no : last.no - 1;
    for (final id in v.entryIds) {
      final r = await _knockoutEndRow(id, target);
      if (r != null) await _channel.delete(TrainingTable.compEnds, r.key);
    }
    _changed();
  }

  /// «Завершить»: места с «дошёл до N м». Можно и до последнего — тогда
  /// оставшиеся делят первое место.
  Future<void> finishKnockout(String knockoutId) async {
    final v = await _knockoutOrThrow(knockoutId);
    if (v.finished) return;
    if (!v.state.anyDecided) throw const KnockoutError(KnockoutErrorKind.empty);
    // Недостреленный круг не нужен.
    final open = v.state.current;
    if (open != null) {
      for (final id in v.entryIds) {
        final r = await _knockoutEndRow(id, open.no);
        if (r != null) await _channel.delete(TrainingTable.compEnds, r.key);
      }
    }
    await _channel.save(TrainingTable.comps, {
      ...v.row.data,
      'status': CompStatus.finished.name,
      'finished_at': _iso(_clock.now()),
      'results': [
        for (final p in v.places)
          {
            'entry_id': p.entryId,
            'place': p.place,
            'reached_m': ?v.state.reachedM[p.entryId],
          },
      ],
    });
    _changed();
  }

  Future<void> deleteKnockout(String knockoutId) => deleteComp(knockoutId);

  // ---- внутреннее ----

  Future<KnockoutView> _knockoutOrThrow(String id) async {
    final v = await knockout(id);
    if (v == null) throw StateError('no knockout $id');
    return v;
  }

  Future<TrainingRow?> _knockoutEndRow(String entryId, int round) async {
    for (final r in await _store.rows(ownerId, TrainingTable.compEnds)) {
      if (!r.deleted &&
          r.data['entry_id'] == entryId &&
          _int(r.data['end_no']) == round) {
        return r;
      }
    }
    return null;
  }

  Future<KnockoutView> _knockoutView(TrainingRow c) async {
    final entryRows =
        [
          for (final r in await _store.rows(ownerId, TrainingTable.compEntries))
            if (!r.deleted && r.data['comp_id'] == c.key) r,
        ]..sort((a, b) {
          final n = (a.data['display_name'] as String? ?? '').compareTo(
            b.data['display_name'] as String? ?? '',
          );
          return n != 0 ? n : a.key.compareTo(b.key);
        });
    final ids = {for (final r in entryRows) r.key};
    final hits = <(String, int), int>{};
    final endRows = <TrainingRow>[];
    for (final r in await _store.rows(ownerId, TrainingTable.compEnds)) {
      final e = r.data['entry_id'];
      if (r.deleted || !ids.contains(e)) continue;
      endRows.add(r);
      hits[(e! as String, _int(r.data['end_no']) ?? 0)] =
          _int(r.data['hits']) ?? 0;
    }
    final start = _double(c.data['distance_m']) ?? 30;
    final step = _double(c.data['distance_step_m']) ?? 10;
    final all = [c, ...entryRows, ...endRows];
    return KnockoutView._(
      row: c,
      names: {
        for (final r in entryRows)
          r.key: r.data['display_name'] as String? ?? '',
      },
      guests: {
        for (final r in entryRows)
          if (r.data['member_user_id'] == null) r.key,
      },
      hits: hits,
      state: knockoutState(
        [for (final r in entryRows) r.key],
        hits,
        startM: start,
        stepM: step,
      ),
      rejected: all.map((r) => r.rejected).whereType<String>().firstOrNull,
      unsent: all.any((r) => r.dirty),
    );
  }
}
