import 'dart:async';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../clock.dart';
import 'channel.dart';
import 'club_comp.dart';
import 'gear.dart';
import 'marks.dart';
import 'match.dart';
import 'model.dart';
import 'photos.dart';
import 'progress.dart';
import 'records.dart';
import 'routine.dart';
import 'store.dart';
import 'targets.dart';
import 'week_summary.dart';

part 'board_diary.dart';
part 'club_comp_diary.dart';
part 'gear_diary.dart';

/// Вид блока: «только стрелы» (разминка, пристрелка, техника), подходы
/// с результатом или матч один на один (подходы с результатом и соперник).
enum BlockKind {
  count,
  ends,
  match;

  static BlockKind fromWire(Object? s) => switch (s) {
    'count' => count,
    'match' => match,
    _ => ends,
  };

  /// Подходы с результатом (блок с подходами или матч).
  bool get isScored => this != count;
}

/// Как отмечается подход: «попал или нет» (Жамбы, Қалқан қазақ, Пута) —
/// число попаданий; зоны — очки каждой стрелы (Қалқан түрік, «Орта Азия»;
/// у старых блоков без мишени каталога — 0–10).
enum Scoring {
  hits,
  zones;

  static Scoring? fromWire(Object? s) => switch (s) {
    'hits' => hits,
    'zones' => zones,
    _ => null,
  };
}

/// Зачем блок (колонка `purpose`).
enum BlockPurpose {
  warmup,
  sighting,
  technique,
  work;

  static BlockPurpose? fromWire(Object? s) {
    for (final p in values) {
      if (p.name == s) return p;
    }
    return null;
  }
}

/// «Как прошло».
enum Mood {
  good,
  ok,
  bad;

  static Mood? fromWire(Object? s) {
    for (final m in values) {
      if (m.name == s) return m;
    }
    return null;
  }
}

/// Ключи мишеней каталога ([trainingTargets]) в порядке показа.
final trainingDisciplines = [for (final t in trainingTargets) t.key];

/// Сколько стрел в подходе обычно у мишени (Жамбы 5, Қалқан 9 …); своя — 5.
int defaultArrowsPerEnd(String? disciplineKey) =>
    targetOf(disciplineKey)?.arrowsPerEnd ?? 5;

/// Зоны старых блоков «очки по стрелам» без мишени каталога.
const legacyZones = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10];

/// Способ ввода у мишени: «мимо или 1» — попадания, иначе — зоны. Своя
/// мишень — [fallback].
Scoring scoringFor(String? disciplineKey, {Scoring fallback = Scoring.hits}) {
  final t = targetOf(disciplineKey);
  if (t == null) return fallback;
  return t.hitsOnly ? Scoring.hits : Scoring.zones;
}

/// Пределы схемы `training_*` (миграция 20261211001000).
const maxArrowsPerEnd = 36;
const maxPlannedEnds = 100;
const maxBlockArrowCount = 2000;
const maxEndsPerBlock = 500;
const maxBlocksPerSession = 200;
const maxNoteLength = 2000;
const maxCompetitionLabelLength = 200;
const maxDistanceM = 150;
const maxDisciplineLabelLength = 100;
const maxMonthGoal = 100000;

/// Настройка нового блока: что выбирают в листе «Новый блок» и что
/// предлагает «Как в прошлый раз».
final class BlockSetup {
  const BlockSetup({
    required this.kind,
    this.disciplineKey,
    this.disciplineLabel,
    this.distanceM,
    this.scoring = Scoring.hits,
    this.arrowsPerEnd = 5,
    this.plannedEnds,
    this.purpose,
  });

  /// Блок на мишени [key] каталога с подсказками регламента: дистанция,
  /// стрел в подходе, план подходов и способ ввода. Своя мишень (`null`) —
  /// попадания, 5 стрел.
  factory BlockSetup.forTarget(String? key) {
    final t = targetOf(key);
    return BlockSetup(
      kind: BlockKind.ends,
      disciplineKey: t?.key,
      distanceM: t?.distanceM,
      scoring: scoringFor(key),
      arrowsPerEnd: t?.arrowsPerEnd ?? 5,
      plannedEnds: t?.ends,
    );
  }

  final BlockKind kind;

  /// Ключ мишени каталога; `null` — своя мишень.
  final String? disciplineKey;

  /// Название своей мишени (только при [disciplineKey] `null`).
  final String? disciplineLabel;
  final double? distanceM;
  final Scoring scoring;
  final int arrowsPerEnd;
  final int? plannedEnds;
  final BlockPurpose? purpose;

  /// Ошибка настройки (по пределам схемы) или `null`.
  String? get error {
    final d = distanceM;
    if (d != null && (d <= 0 || d > maxDistanceM)) return 'distance';
    final label = disciplineLabel;
    if (label != null && label.trim().length > maxDisciplineLabelLength) {
      return 'label';
    }
    if (kind.isScored) {
      if (arrowsPerEnd < 1 || arrowsPerEnd > maxArrowsPerEnd) return 'arrows';
      final p = plannedEnds;
      if (p != null && (p < 1 || p > maxPlannedEnds)) return 'planned';
    }
    return null;
  }

  BlockSetup copyWith({
    BlockKind? kind,
    String? Function()? disciplineKey,
    String? Function()? disciplineLabel,
    double? Function()? distanceM,
    Scoring? scoring,
    int? arrowsPerEnd,
    int? Function()? plannedEnds,
    BlockPurpose? Function()? purpose,
  }) => BlockSetup(
    kind: kind ?? this.kind,
    disciplineKey: disciplineKey == null ? this.disciplineKey : disciplineKey(),
    disciplineLabel: disciplineLabel == null
        ? this.disciplineLabel
        : disciplineLabel(),
    distanceM: distanceM == null ? this.distanceM : distanceM(),
    scoring: scoring ?? this.scoring,
    arrowsPerEnd: arrowsPerEnd ?? this.arrowsPerEnd,
    plannedEnds: plannedEnds == null ? this.plannedEnds : plannedEnds(),
    purpose: purpose == null ? this.purpose : purpose(),
  );

  @override
  bool operator ==(Object other) =>
      other is BlockSetup &&
      other.kind == kind &&
      other.disciplineKey == disciplineKey &&
      other.disciplineLabel == disciplineLabel &&
      other.distanceM == distanceM &&
      other.scoring == scoring &&
      other.arrowsPerEnd == arrowsPerEnd &&
      other.plannedEnds == plannedEnds &&
      other.purpose == purpose;

  @override
  int get hashCode => Object.hash(
    kind,
    disciplineKey,
    disciplineLabel,
    distanceM,
    scoring,
    arrowsPerEnd,
    plannedEnds,
    purpose,
  );

  @override
  String toString() =>
      'BlockSetup($kind, ${disciplineKey ?? disciplineLabel}, $distanceM м, $scoring, '
      '$arrowsPerEnd, plan $plannedEnds, $purpose)';
}

/// Тренировка (строка `training_session`).
final class TrainingSessionInfo {
  TrainingSessionInfo._(this.row);

  final TrainingRow row;

  String get id => row.key;
  DateTime get startedAt => _time(row.data['started_at'])!;
  DateTime? get endedAt => _time(row.data['ended_at']);
  bool get active => endedAt == null;

  /// Старая отметка (смайлы до волны 2); новые тренировки её не пишут.
  Mood? get mood => Mood.fromWire(row.data['mood']);

  /// Самочувствие 1–5 перед тренировкой.
  int? get moodBefore => _int(row.data['mood_before']);

  /// Самочувствие 1–5 после; у старых тренировок — из [mood]
  /// (хорошо 4, нормально 3, плохо 2).
  int? get moodAfter =>
      _int(row.data['mood_after']) ??
      switch (mood) {
        Mood.good => 4,
        Mood.ok => 3,
        Mood.bad => 2,
        null => null,
      };
  String? get note => row.data['note'] as String?;
  bool get beforeCompetition => row.data['before_competition'] == true;
  String? get competitionLabel => row.data['competition_label'] as String?;

  /// Сервер отклонил последнюю правку (сама строка или её часть).
  String? get rejected => row.rejected;

  /// Копия клубного соревнования (T34): id соревнования у ведущего.
  String? get originCompId => row.data['origin_comp_id'] as String?;

  /// Копия только для чтения.
  bool get readOnly => originCompId != null;

  /// Копия общей доски (а не клубного соревнования).
  bool get fromBoard => row.data['origin_kind'] == 'board';

  /// Откуда результат: записал сам или записано в клубе (копия доски или
  /// клубного соревнования). Как `nysana_private.training_trust` на сервере.
  TrainingTrust get trust =>
      originCompId != null ? TrainingTrust.club : TrainingTrust.self;

  /// «Не учитывать в статистике»: не идёт в «Мой прогресс» и «Матчи».
  bool get statsHidden => row.data['stats_hidden'] == true;

  /// Клуб копии (сервер пишет его в `place`).
  String? get place => row.data['place'] as String?;
}

/// Уровень доверия к результату (открытый тур, спецификация
/// 2026-12-17-open-round-design.md): записал сам, записано в клубе
/// (при свидетелях), официальный турнир (результаты соревнований).
enum TrainingTrust { self, club, official }

/// Правка копии клубного соревнования: она только для чтения.
final class TrainingReadOnly implements Exception {
  const TrainingReadOnly();

  @override
  String toString() => 'TrainingReadOnly';
}

/// Подход (строка `training_end`).
final class TrainingEndInfo {
  TrainingEndInfo._(this.row);

  final TrainingRow row;

  String get id => row.key;
  int get position => _int(row.data['position']) ?? 0;
  int get arrows => _int(row.data['arrows']) ?? 0;
  int? get hits => _int(row.data['hits']);
  List<int>? get scores => switch (row.data['scores']) {
    final List<Object?> l => [for (final x in l) _int(x) ?? 0],
    _ => null,
  };

  /// Попадания или сумма очков.
  int get points => hits ?? scores?.fold<int>(0, (a, b) => a + b) ?? 0;

  /// Стрел, попавших в мишень: попадания или стрелы с очками больше 0.
  int get hitCount => hits ?? scores?.where((s) => s > 0).length ?? 0;

  /// Положение, выбранное стрелком; `null` — по номеру подхода
  /// ([TrainingBlockInfo.stanceOf]).
  Stance? get stance => Stance.fromWire(row.data['stance']);

  /// Отметки стрел на мишени (T20) по порядку; `null` — подход без отметок.
  List<ArrowMark?>? get marks => marksFromWire(row.data['marks']);

  /// Путь фото мишени (T20); `null` — без фото.
  String? get photo => switch (row.data['photo']) {
    final String p when p.isNotEmpty => p,
    _ => null,
  };

  /// Результат соперника в подходе матча (в той же форме, что свой).
  int? get opponentHits => _int(row.data['opponent_hits']);
  List<int>? get opponentScores => switch (row.data['opponent_scores']) {
    final List<Object?> l => [for (final x in l) _int(x) ?? 0],
    _ => null,
  };

  /// Очки соперника в подходе (не матч — 0).
  int get opponentPoints =>
      opponentHits ?? opponentScores?.fold<int>(0, (a, b) => a + b) ?? 0;
}

/// Блок с его подходами.
final class TrainingBlockInfo {
  TrainingBlockInfo._(this.row, this.ends);

  final TrainingRow row;

  /// Подходы по порядку.
  final List<TrainingEndInfo> ends;

  String get id => row.key;
  int get position => _int(row.data['position']) ?? 0;
  BlockKind get kind => BlockKind.fromWire(row.data['kind']);
  Scoring? get scoring => Scoring.fromWire(row.data['scoring']);
  BlockPurpose? get purpose => BlockPurpose.fromWire(row.data['purpose']);
  String? get disciplineKey => row.data['discipline_key'] as String?;
  String? get disciplineLabel => row.data['discipline_label'] as String?;
  double? get distanceM => _double(row.data['distance_m']);
  int get arrowsPerEnd => _int(row.data['arrows_per_end']) ?? 0;
  int? get plannedEnds => _int(row.data['planned_ends']);
  int get arrowCount => _int(row.data['arrow_count']) ?? 0;

  /// Лук и набор стрел блока (T26); `null` — не отмечены.
  String? get bowId => row.data['bow_id'] as String?;
  String? get arrowSetId => row.data['arrow_set_id'] as String?;

  /// Подходы с результатом (блок с подходами или матч).
  bool get isScored => kind.isScored;

  // ---- матч ----
  OpponentKind? get opponentKind =>
      OpponentKind.fromWire(row.data['opponent_kind']);
  String? get opponentName => row.data['opponent_name'] as String?;
  String? get opponentPersonId => row.data['opponent_person_id'] as String?;
  MatchScenario? get scenario =>
      MatchScenario.fromWire(row.data['virtual_scenario']);
  double? get level => _double(row.data['virtual_level']);
  int get startDiff => _int(row.data['start_diff']) ?? 0;
  MatchSide? get shootoffWinner =>
      MatchSide.fromWire(row.data['shootoff_winner']);
  List<String> get reflectionTags => switch (row.data['reflection_tags']) {
    final List<Object?> l => [for (final x in l) '$x'],
    _ => const [],
  };
  RoutineHelped? get routineHelped =>
      RoutineHelped.fromWire(row.data['routine_helped']);
  String? get reflectionNote => row.data['reflection_note'] as String?;

  /// Стрел в блоке.
  int get arrows => kind == BlockKind.count
      ? arrowCount
      : ends.fold(0, (a, e) => a + e.arrows);

  /// Попадания или очки за блок (у «только стрел» — 0).
  int get points => ends.fold(0, (a, e) => a + e.points);

  /// Мишень каталога; своя или неизвестная — `null`.
  TrainingTarget? get target => targetOf(disciplineKey);

  /// Очки, которыми вводится стрела: зоны мишени; у старых блоков с
  /// зонами без мишени каталога (или с мишенью «мимо или 1») — 0–10;
  /// при попаданиях — 0 и 1.
  List<int> get zones {
    if (scoring != Scoring.zones) return const [0, 1];
    final t = target;
    return t != null && !t.hitsOnly ? t.zones : legacyZones;
  }

  /// Наибольшее возможное за отстрелянные подходы: стрелы × наибольшая
  /// зона (при «попал или нет» — стрелы).
  int get maxPoints => arrows * zones.last;

  /// Попавших стрел в блоке (у «только стрел» — 0).
  int get hits => ends.fold(0, (a, e) => a + e.hitCount);

  /// Очки в блоке отличаются от попаданий (мишень с зонами).
  bool get scored => zones.last > 1;

  /// Положение подхода номер [number] (с 1, по порядку в блоке) у мишени
  /// с положениями («Орта Азия») по шаблону; иначе `null`.
  Stance? stanceAt(int number) => target?.stanceAt(number);

  /// Положение записанного подхода: выбранное стрелком или по шаблону.
  Stance? stanceOf(TrainingEndInfo e) {
    final i = ends.indexWhere((x) => x.id == e.id);
    return e.stance ?? stanceAt(i < 0 ? ends.length + 1 : i + 1);
  }

  /// Положение следующего подхода: выбранное стрелком у прошлого подхода
  /// держится (тренирует только разворот), иначе — по шаблону.
  Stance? get nextStance {
    if (target?.stances.isEmpty ?? true) return null;
    return (ends.isEmpty ? null : ends.last.stance) ??
        stanceAt(ends.length + 1);
  }

  /// Настройка, с которой этот блок начинали. У матча — как у блока с
  /// подходами на той же мишени: соперник у каждого матча свой.
  BlockSetup get setup => BlockSetup(
    kind: kind == BlockKind.match ? BlockKind.ends : kind,
    disciplineKey: disciplineKey,
    disciplineLabel: disciplineLabel,
    distanceM: distanceM,
    scoring: scoring ?? Scoring.hits,
    arrowsPerEnd: isScored ? arrowsPerEnd : defaultArrowsPerEnd(disciplineKey),
    plannedEnds: plannedEnds,
    purpose: purpose,
  );
}

/// Тренировка целиком: блоки по порядку и их подходы.
final class TrainingSessionView {
  TrainingSessionView._(this.session, this.blocks);

  final TrainingSessionInfo session;
  final List<TrainingBlockInfo> blocks;

  int get arrows => blocks.fold(0, (a, b) => a + b.arrows);

  /// Блок, в который сейчас пишут, — последний.
  TrainingBlockInfo? get current => blocks.isEmpty ? null : blocks.last;
}

/// Сводка для списка тренировок.
final class TrainingSessionSummary {
  TrainingSessionSummary._(this.view);

  final TrainingSessionView view;
  TrainingSessionInfo get session => view.session;
  int get arrows => view.arrows;
}

/// Состояние отправки дневника для экрана.
final class TrainingSyncState {
  const TrainingSyncState({
    this.pending = 0,
    this.offline = false,
    this.needsLogin = false,
    this.needsProfile = false,
    this.rejected = 0,
    this.photos = 0,
    this.syncing = false,
    this.known = false,
  });

  /// Правок, ещё не принятых сервером.
  final int pending;

  /// Последняя попытка не дошла до сервера.
  final bool offline;
  final bool needsLogin;

  /// Записи уйдут, когда человек заполнит профиль.
  final bool needsProfile;

  /// Правок, которые сервер отклонил.
  final int rejected;

  /// Снимков мишени, ещё не ушедших на сервер.
  final int photos;
  final bool syncing;

  /// Телефон уже посчитал неотправленное (до первого подсчёта — нет).
  final bool known;

  /// Всё с этого телефона есть на сервере.
  bool get allSent => known && pending == 0 && photos == 0;
}

/// Дневник тренировок одного владельца для экранов (T15): читает строки
/// телефона ([TrainingStore]) и пишет через [TrainingChannel], поэтому
/// всё работает без сети, а отправка идёт сама: через [syncDelay] после
/// правки и повторами, пока есть неотправленное.
final class TrainingDiary {
  TrainingDiary({
    required this.ownerId,
    required TrainingStore store,
    required TrainingChannel channel,
    this.autoSync = true,
    this.syncDelay = const Duration(seconds: 2),
    Clock clock = const SystemClock(),
    String Function()? newId,
    TrainingPhotoTransport? photos,
    this.onError,
  }) : _store = store,
       _photos = photos,
       _channel = channel,
       _clock = clock,
       _newId = newId ?? const Uuid().v4;

  final String ownerId;
  final TrainingStore _store;
  final TrainingPhotoTransport? _photos;
  final TrainingChannel _channel;

  /// Скачанные снимки: путь → байты (последние [_photoCacheSize]).
  final _photoCache = <String, Uint8List>{};
  static const _photoCacheSize = 24;
  final Clock _clock;
  final String Function() _newId;

  /// Отправлять на сервер само (в сборке без сервера и в тестах экранов —
  /// нет).
  final bool autoSync;
  final Duration syncDelay;

  /// Неожиданный сбой отправки: в журнал ошибок, один раз на каждый текст
  /// (повторы идут каждые 30 с).
  final void Function(Object error, StackTrace stack)? onError;
  final _reported = <String>{};

  final _changes = StreamController<void>.broadcast();
  final _sync = StreamController<TrainingSyncState>.broadcast();
  Timer? _timer;
  bool _syncing = false;
  bool _closed = false;
  TrainingSyncState _syncState = const TrainingSyncState();

  /// Событие после каждой правки на телефоне и после получения с сервера.
  Stream<void> get changes => _changes.stream;

  Stream<TrainingSyncState> get syncStates => _sync.stream;
  TrainingSyncState get syncState => _syncState;

  // ---- чтение ----

  /// Тренировки, новые сверху.
  Future<List<TrainingSessionSummary>> sessions() async {
    final sessions = await _store.rows(ownerId, TrainingTable.sessions);
    final blocks = await _store.rows(ownerId, TrainingTable.blocks);
    final ends = await _store.rows(ownerId, TrainingTable.ends);
    final views = [for (final s in sessions) _assemble(s, blocks, ends)]
      ..sort((a, b) => b.session.startedAt.compareTo(a.session.startedAt));
    return [for (final v in views) TrainingSessionSummary._(v)];
  }

  /// Тренировка [id]; нет или удалена — `null`.
  Future<TrainingSessionView?> session(String id) async {
    final s = await _store.row(ownerId, TrainingTable.sessions, id);
    if (s == null || s.deleted) return null;
    final blocks = await _store.rows(ownerId, TrainingTable.blocks);
    final ends = await _store.rows(ownerId, TrainingTable.ends);
    return _assemble(s, blocks, ends);
  }

  /// Идущая тренировка (самая свежая без «Закончить»).
  Future<TrainingSessionInfo?> activeSession() async {
    for (final s in await sessions()) {
      if (s.session.active) return s.session;
    }
    return null;
  }

  /// Настройка последнего блока с подходами (иначе — любого) — для
  /// «Как в прошлый раз».
  Future<BlockSetup?> lastSetup() async {
    final all = await sessions();
    for (final scored in [true, false]) {
      for (final s in all) {
        if (s.session.readOnly) continue;
        for (final b in s.view.blocks.reversed) {
          if (b.isScored == scored) {
            return b.setup.copyWith(plannedEnds: () => null);
          }
        }
      }
    }
    return null;
  }

  /// Блоки последней законченной тренировки по порядку — «Повторить
  /// тренировку»: новая начинается с первого, следующие предлагает
  /// [nextSetup]. План блока с подходами — сколько было (или его план).
  Future<List<BlockSetup>> lastPlan() async {
    for (final s in await sessions()) {
      if (s.session.active || s.session.readOnly || s.view.blocks.isEmpty) {
        continue;
      }
      return [for (final b in s.view.blocks) _planned(b)];
    }
    return const [];
  }

  /// Следующий блок для «Сменить дистанцию»: у самой свежей прошлой
  /// тренировки, которая начиналась теми же блоками, что и [sessionId], —
  /// её блок после них. Повтор тренировки так идёт по своему плану. Нет
  /// такой — `null`.
  Future<BlockSetup?> nextSetup(String sessionId) async {
    final view = await session(sessionId);
    if (view == null) return null;
    final mine = [for (final b in view.blocks) b.setup];
    for (final s in await sessions()) {
      if (s.session.id == sessionId || s.session.active) continue;
      final theirs = s.view.blocks;
      if (theirs.length <= mine.length) continue;
      var same = true;
      for (var i = 0; i < mine.length && same; i++) {
        same = _sameBlock(mine[i], theirs[i].setup);
      }
      if (same) return _planned(theirs[mine.length]);
    }
    return null;
  }

  static BlockSetup _planned(TrainingBlockInfo b) => b.isScored
      ? b.setup.copyWith(
          plannedEnds: () =>
              (b.plannedEnds ?? b.ends.length).clamp(1, maxPlannedEnds),
        )
      : b.setup;

  static bool _sameBlock(BlockSetup a, BlockSetup b) =>
      a.kind == b.kind &&
      a.disciplineKey == b.disciplineKey &&
      a.disciplineLabel == b.disciplineLabel &&
      a.distanceM == b.distanceM &&
      (a.kind == BlockKind.count
          ? a.purpose == b.purpose
          : a.arrowsPerEnd == b.arrowsPerEnd);

  /// Цель месяца [month] в стрелах (любой день месяца) или `null`.
  Future<int?> monthGoal(DateTime month) async {
    final r = await _store.row(ownerId, TrainingTable.goals, _monthKey(month));
    if (r == null || r.deleted) return null;
    return _int(r.data['arrows']);
  }

  /// «Мой прогресс» на момент [now] (по умолчанию — сейчас).
  Future<TrainingProgress> progress({
    DateTime? now,
    ProgressFilter filter = ProgressFilter.all,
  }) async {
    final at = now ?? _clock.now();
    return computeTrainingProgress(
      [for (final s in await sessions()) s.view],
      now: at,
      monthGoal: await monthGoal(at),
      filter: filter,
    );
  }

  /// Личные рекорды по мишеням каталога (`records.dart`).
  Future<List<PersonalRecord>> personalRecords() async =>
      computePersonalRecords([for (final s in await sessions()) s.view]);

  /// Недельная сводка недели, в которую попадает [at] (по умолчанию —
  /// сейчас).
  Future<WeekSummary> weekSummary({DateTime? at}) async => computeWeekSummary([
    for (final s in await sessions()) s.view,
  ], at: at ?? _clock.now());

  TrainingSessionView _assemble(
    TrainingRow s,
    List<TrainingRow> blocks,
    List<TrainingRow> ends,
  ) {
    final own = [
      for (final b in blocks)
        if (b.data['session_id'] == s.key) b,
    ];
    final ids = {for (final b in own) b.key};
    final byBlock = <String, List<TrainingEndInfo>>{};
    for (final e in ends) {
      final blockId = e.data['block_id'];
      if (blockId is String && ids.contains(blockId)) {
        (byBlock[blockId] ??= []).add(TrainingEndInfo._(e));
      }
    }
    final infos = [
      for (final b in own)
        TrainingBlockInfo._(
          b,
          (byBlock[b.key] ?? [])
            ..sort(_byPosition((e) => e.position, (e) => e.id)),
        ),
    ]..sort(_byPosition((b) => b.position, (b) => b.id));
    return TrainingSessionView._(TrainingSessionInfo._(s), infos);
  }

  static int Function(T, T) _byPosition<T>(
    int Function(T) pos,
    String Function(T) id,
  ) => (a, b) {
    final c = pos(a).compareTo(pos(b));
    return c != 0 ? c : id(a).compareTo(id(b));
  };

  // ---- запись ----

  /// Начинает тренировку; с [first] — сразу и первый блок. Отвечает id
  /// тренировки.
  Future<String> startSession({BlockSetup? first, int? moodBefore}) async {
    final error = first?.error;
    if (error != null) throw ArgumentError('block setup: $error');
    if (first?.kind == BlockKind.match) {
      throw ArgumentError('a match is added with addMatch');
    }
    _checkMood(moodBefore, 'moodBefore');
    final id = _newId();
    await _channel.save(TrainingTable.sessions, {
      'id': id,
      'started_at': _iso(_clock.now()),
      'before_competition': false,
      if (moodBefore != null) 'mood_before': moodBefore,
    });
    if (first != null) await _addBlock(id, first, 1);
    _changed();
    return id;
  }

  /// Самочувствие перед тренировкой; `null` — убрать ответ.
  Future<void> setMoodBefore(String sessionId, int? value) async {
    await _guard(TrainingTable.sessions, sessionId);
    _checkMood(value, 'value');
    final s = await _row(TrainingTable.sessions, sessionId);
    await _channel.save(TrainingTable.sessions, {
      ...s.data,
      'mood_before': value,
    });
    _changed();
  }

  static void _checkMood(int? v, String name) {
    if (v != null) RangeError.checkValueInInterval(v, 1, 5, name);
  }

  /// Новый блок в конце тренировки («Сменить дистанцию»). Отвечает его id.
  Future<String> addBlock(String sessionId, BlockSetup setup) async {
    await _guard(TrainingTable.sessions, sessionId);
    final view = await session(sessionId);
    if (view == null) throw StateError('no training session $sessionId');
    if (view.blocks.length >= maxBlocksPerSession) {
      throw StateError('too many blocks');
    }
    final last = view.blocks.isEmpty ? 0 : view.blocks.last.position;
    final id = await _addBlock(sessionId, setup, last + 1);
    _changed();
    return id;
  }

  /// Новый матч в конце тренировки. Отвечает id блока.
  Future<String> addMatch(String sessionId, MatchSetup m) async {
    await _guard(TrainingTable.sessions, sessionId);
    final view = await session(sessionId);
    if (view == null) throw StateError('no training session $sessionId');
    if (view.blocks.length >= maxBlocksPerSession) {
      throw StateError('too many blocks');
    }
    final last = view.blocks.isEmpty ? 0 : view.blocks.last.position;
    final id = await _addBlock(
      sessionId,
      m.block.copyWith(
        kind: BlockKind.match,
        plannedEnds: () => m.block.plannedEnds ?? defaultMatchEnds,
      ),
      last + 1,
      match: m,
    );
    _changed();
    return id;
  }

  static Map<String, Object?> _matchColumns(MatchSetup m) {
    if (m.startDiff.abs() > maxStartDiff) {
      throw RangeError.range(m.startDiff, -maxStartDiff, maxStartDiff);
    }
    final person = m.opponent == OpponentKind.person;
    final name = _clip(m.opponentName, maxOpponentNameLength);
    final personId = m.opponentPersonId?.trim();
    if (personId != null && !RegExp(r'^KZ-[0-9]{4,}$').hasMatch(personId)) {
      throw ArgumentError('opponent person id: $personId');
    }
    if (person && name == null && personId == null) {
      throw ArgumentError('person opponent needs a name or an ID');
    }
    final level = m.level;
    if (level != null && (level < 0 || level > 1)) {
      throw RangeError('level: 0..1');
    }
    return {
      'opponent_kind': m.opponent.name,
      'opponent_name': name,
      'opponent_person_id': personId,
      'virtual_scenario': person
          ? null
          : (m.scenario ?? MatchScenario.even).wire,
      'virtual_level': person || level == null
          ? null
          : (level * 1000).round() / 1000,
      'start_diff': m.startDiff,
      'shootoff_winner': null,
    };
  }

  Future<String> _addBlock(
    String sessionId,
    BlockSetup s,
    int position, {
    MatchSetup? match,
  }) async {
    final error = s.error;
    if (error != null) throw ArgumentError('block setup: $error');
    if ((s.kind == BlockKind.match) != (match != null)) {
      throw ArgumentError('a match block is added with addMatch');
    }
    final columns = match == null ? null : _matchColumns(match);
    final gear = await lastGear();
    final id = _newId();
    final ends = s.kind.isScored;
    final label = s.disciplineKey == null
        ? _clip(s.disciplineLabel, maxDisciplineLabelLength)
        : null;
    await _channel.save(TrainingTable.blocks, {
      'id': id,
      'session_id': sessionId,
      'position': position,
      'kind': s.kind.name,
      'purpose': (s.purpose ?? (ends ? BlockPurpose.work : null))?.name,
      'discipline_key': s.disciplineKey,
      'discipline_label': label,
      'distance_m': s.distanceM,
      // У мишени каталога способ ввода — её, а не выбранный.
      'scoring': ends
          ? scoringFor(s.disciplineKey, fallback: s.scoring).name
          : null,
      'arrows_per_end': ends ? s.arrowsPerEnd : null,
      'planned_ends': ends ? s.plannedEnds : null,
      'arrow_count': ends ? null : 0,
      'bow_id': gear.bowId,
      'arrow_set_id': gear.arrowSetId,
      ...?columns,
    });
    return id;
  }

  /// «+ стрелы» в блоке «только стрелы»: [delta] может быть отрицательной
  /// (исправить лишнее); итог — от 0 до [maxBlockArrowCount].
  Future<void> addArrows(String blockId, int delta) async {
    await _guard(TrainingTable.blocks, blockId);
    final b = await _row(TrainingTable.blocks, blockId);
    if (BlockKind.fromWire(b.data['kind']) != BlockKind.count) {
      throw StateError('not a count block');
    }
    final next = ((_int(b.data['arrow_count']) ?? 0) + delta).clamp(
      0,
      maxBlockArrowCount,
    );
    await _channel.save(TrainingTable.blocks, {...b.data, 'arrow_count': next});
    _changed();
  }

  /// Записывает подход: [hits] при «попал или нет», [scores] при зонах;
  /// [stance] — положение, выбранное стрелком (`null` — по шаблону).
  /// Отвечает id подхода.
  Future<String> addEnd(
    String blockId, {
    int? hits,
    List<int>? scores,
    Stance? stance,
    List<ArrowMark?>? marks,
    Uint8List? photo,
  }) async {
    await _guard(TrainingTable.blocks, blockId);
    final b = await _row(TrainingTable.blocks, blockId);
    if (BlockKind.fromWire(b.data['kind']) == BlockKind.match) {
      throw StateError('a match end is added with addMatchEnd');
    }
    final result = _result(
      b,
      _int(b.data['arrows_per_end']) ?? 0,
      hits,
      scores,
    );
    final id = await _addEnd(b, {
      ...result,
      if (marks != null && marks.isNotEmpty)
        'marks': marksToWire(_fit(marks, result['arrows']! as int)),
    }, stance);
    if (photo != null) await setEndPhoto(id, photo);
    return id;
  }

  /// Записывает подход матча: свой результат и результат соперника в
  /// форме счёта блока ([hits]/[opponentHits] или [scores]/[opponentScores]).
  Future<String> addMatchEnd(
    String blockId, {
    int? hits,
    List<int>? scores,
    int? opponentHits,
    List<int>? opponentScores,
  }) async {
    await _guard(TrainingTable.blocks, blockId);
    final b = await _matchRow(blockId);
    final mine = _result(b, _int(b.data['arrows_per_end']) ?? 0, hits, scores);
    return _addEnd(b, {
      ...mine,
      ..._opponent(b, mine['arrows']! as int, opponentHits, opponentScores),
    }, null);
  }

  Future<TrainingRow> _matchRow(String blockId) async {
    final b = await _row(TrainingTable.blocks, blockId);
    if (BlockKind.fromWire(b.data['kind']) != BlockKind.match) {
      throw StateError('not a match block');
    }
    return b;
  }

  Future<String> _addEnd(
    TrainingRow b,
    Map<String, Object?> result,
    Stance? stance,
  ) async {
    final blockId = b.key;
    final all = await _store.rows(ownerId, TrainingTable.ends);
    final positions = [
      for (final e in all)
        if (e.data['block_id'] == blockId) _int(e.data['position']) ?? 0,
    ];
    if (positions.length >= maxEndsPerBlock) {
      throw StateError('too many ends');
    }
    final id = _newId();
    await _channel.save(TrainingTable.ends, {
      'id': id,
      'block_id': blockId,
      'position': positions.isEmpty
          ? 1
          : positions.reduce((a, c) => a > c ? a : c) + 1,
      ...result,
      'stance': stance?.name,
    });
    _changed();
    return id;
  }

  /// Исправляет результат подхода; у матча — и результат соперника
  /// ([opponentHits]/[opponentScores]; не заданы — остаётся прежний).
  Future<void> updateEnd(
    String endId, {
    int? hits,
    List<int>? scores,
    int? opponentHits,
    List<int>? opponentScores,
  }) async {
    await _guard(TrainingTable.ends, endId);
    final e = await _row(TrainingTable.ends, endId);
    final b = await _row(TrainingTable.blocks, e.data['block_id']! as String);
    final arrows = scores?.length ?? _int(e.data['arrows']) ?? 0;
    final mine = _result(b, arrows, hits, scores);
    final match = BlockKind.fromWire(b.data['kind']) == BlockKind.match;
    if (!match && (opponentHits != null || opponentScores != null)) {
      throw StateError('not a match block');
    }
    final keep = opponentHits == null && opponentScores == null;
    final marks = TrainingEndInfo._(e).marks;
    await _channel.save(TrainingTable.ends, {
      ...e.data,
      ...mine,
      // Стрел стало меньше — лишние отметки уходят.
      if (marks != null)
        'marks': marksToWire(_fit(marks, mine['arrows']! as int)),
      if (match)
        ..._opponent(
          b,
          mine['arrows']! as int,
          keep ? _int(e.data['opponent_hits']) : opponentHits,
          keep ? TrainingEndInfo._(e).opponentScores : opponentScores,
        ),
    });
    if (match) await _dropStaleShootoff(b);
    _changed();
  }

  /// «Кто ближе к центру?» answers only the tie it was asked for: once an
  /// edit breaks the tie (or removes an end) the answer goes, so a tie
  /// that comes back is asked again.
  Future<void> _dropStaleShootoff(TrainingRow block) async {
    final b = await _row(TrainingTable.blocks, block.key);
    if (b.data['shootoff_winner'] == null) return;
    final view = await session(b.data['session_id']! as String);
    final info = view?.blocks.where((x) => x.id == b.key).firstOrNull;
    if (info == null) return;
    final score = matchScore(info);
    if (score.diff == 0 && score.endsShot >= score.endsPlanned) return;
    await _channel.save(TrainingTable.blocks, {
      ...b.data,
      'shootoff_winner': null,
    });
  }

  Map<String, Object?> _opponent(
    TrainingRow block,
    int arrows,
    int? hits,
    List<int>? scores,
  ) {
    final r = _result(block, arrows, hits, scores);
    if (r['arrows'] != arrows) {
      throw ArgumentError('opponent shoots $arrows arrows');
    }
    return {'opponent_hits': r['hits'], 'opponent_scores': r['scores']};
  }

  /// Ничья после всех подходов: кто ближе к центру ([side]; `null` — снять).
  Future<void> setShootoffWinner(String blockId, MatchSide? side) async {
    await _guard(TrainingTable.blocks, blockId);
    final b = await _matchRow(blockId);
    await _channel.save(TrainingTable.blocks, {
      ...b.data,
      'shootoff_winner': side?.name,
    });
    _changed();
  }

  /// Разбор матча: где поплыл ([matchReflectionTags]), помог ли ритуал,
  /// заметка. Всё необязательно; повтор заменяет прошлый разбор.
  Future<void> setMatchReflection(
    String blockId, {
    List<String> tags = const [],
    RoutineHelped? routineHelped,
    String? note,
  }) async {
    await _guard(TrainingTable.blocks, blockId);
    for (final t in tags) {
      if (!matchReflectionTags.contains(t)) {
        throw ArgumentError.value(t, 'tags', 'unknown reflection tag');
      }
    }
    final b = await _matchRow(blockId);
    final unique = [
      for (final t in matchReflectionTags)
        if (tags.contains(t)) t,
    ];
    await _channel.save(TrainingTable.blocks, {
      ...b.data,
      'reflection_tags': unique.isEmpty ? null : unique,
      'routine_helped': routineHelped?.name,
      'reflection_note': _clip(note, maxReflectionNoteLength),
    });
    _changed();
  }

  /// Имена живых соперников прошлых матчей: новые первыми, без повторов,
  /// до 10.
  Future<List<String>> recentOpponents() async {
    final names = <String>[];
    final seen = <String>{};
    for (final s in await sessions()) {
      for (final b in s.view.blocks.reversed) {
        final name = b.opponentName;
        if (b.kind != BlockKind.match || name == null) continue;
        if (seen.add(name.toLowerCase())) names.add(name);
        if (names.length == 10) return names;
      }
    }
    return names;
  }

  Map<String, Object?> _result(
    TrainingRow block,
    int arrows,
    int? hits,
    List<int>? scores,
  ) {
    final scoring = Scoring.fromWire(block.data['scoring']);
    if (scoring == null) throw StateError('not an ends block');
    switch (scoring) {
      case Scoring.hits:
        if (hits == null || scores != null) {
          throw ArgumentError('hits block takes hits');
        }
        if (hits < 0 || hits > arrows) throw RangeError.range(hits, 0, arrows);
        return {'arrows': arrows, 'hits': hits, 'scores': null};
      case Scoring.zones:
        if (scores == null || hits != null) {
          throw ArgumentError('zones block takes scores');
        }
        if (scores.isEmpty || scores.length > maxArrowsPerEnd) {
          throw ArgumentError('scores: 1..$maxArrowsPerEnd arrows');
        }
        final zones = TrainingBlockInfo._(block, const []).zones;
        if (scores.any((s) => !zones.contains(s))) {
          throw ArgumentError('scores: $zones');
        }
        return {'arrows': scores.length, 'hits': null, 'scores': scores};
    }
  }

  /// Положение подхода у «Орта Азия»: [stance] выбрал стрелок, `null` —
  /// снова по шаблону.
  /// Отметки стрел подхода (T20); `null` или пусто — снять отметки.
  /// Лишние сверх числа стрел отбрасываются.
  Future<void> setEndMarks(String endId, List<ArrowMark?>? marks) async {
    await _guard(TrainingTable.ends, endId);
    final e = await _row(TrainingTable.ends, endId);
    await _channel.save(TrainingTable.ends, {
      ...e.data,
      'marks': marksToWire(
        marks == null ? null : _fit(marks, _int(e.data['arrows']) ?? 0),
      ),
    });
    _changed();
  }

  /// Фото мишени подхода (T20): снимок ложится на телефон и уходит на
  /// сервер при следующей синхронизации; прежний снимок сервер удалит.
  Future<void> setEndPhoto(String endId, Uint8List jpeg) async {
    if (jpeg.isEmpty || jpeg.length > trainingPhotoMaxBytes) {
      throw ArgumentError.value(jpeg.length, 'jpeg', 'size');
    }
    await _guard(TrainingTable.ends, endId);
    final e = await _row(TrainingTable.ends, endId);
    final path = trainingPhotoPath(ownerId, endId, _clock.now());
    await _store.putPhoto(ownerId, path, jpeg);
    await _dropLocalPhoto(e.data['photo']);
    await _channel.save(TrainingTable.ends, {...e.data, 'photo': path});
    _changed();
  }

  /// Убирает фото мишени подхода.
  Future<void> removeEndPhoto(String endId) async {
    await _guard(TrainingTable.ends, endId);
    final e = await _row(TrainingTable.ends, endId);
    await _dropLocalPhoto(e.data['photo']);
    await _channel.save(TrainingTable.ends, {...e.data, 'photo': null});
    _changed();
  }

  Future<void> _dropLocalPhoto(Object? path) async {
    if (path is String) await _store.dropPhoto(ownerId, path);
  }

  /// Байты фото [path]: с телефона, иначе с сервера; нет — `null`.
  Future<Uint8List?> endPhoto(String path) async {
    final local = await _store.photo(ownerId, path);
    if (local != null) return local;
    final cached = _photoCache.remove(path);
    if (cached != null) return _photoCache[path] = cached;
    final photos = _photos;
    if (photos == null) return null;
    try {
      final bytes = await photos.downloadPhoto(ownerId, path);
      _remember(path, bytes);
      return bytes;
    } catch (_) {
      // Нет связи или файл ещё не дошёл с другого телефона.
      return null;
    }
  }

  void _remember(String path, Uint8List bytes) {
    _photoCache[path] = bytes;
    while (_photoCache.length > _photoCacheSize) {
      _photoCache.remove(_photoCache.keys.first);
    }
  }

  /// Снимков ждут отправки.
  Future<int> pendingPhotos() async =>
      (await _store.photoPaths(ownerId)).length;

  /// Отправляет снимки и удаляет файлы, которые просит сервер. Отвечает,
  /// всё ли получилось (без связи — нет).
  Future<bool> _syncPhotos() async {
    final photos = _photos;
    if (photos == null) return true;
    try {
      for (final path in await _store.photoPaths(ownerId)) {
        final endId = trainingPhotoEnd(path);
        final e = endId == null
            ? null
            : await _store.row(ownerId, TrainingTable.ends, endId);
        // Подход удалён или фото уже другое — снимок больше не нужен.
        if (e == null || e.deleted || e.data['photo'] != path) {
          await _store.dropPhoto(ownerId, path);
          continue;
        }
        final bytes = await _store.photo(ownerId, path);
        if (bytes == null) continue;
        await photos.uploadPhoto(ownerId, path, bytes);
        _remember(path, bytes);
        await _store.dropPhoto(ownerId, path);
      }
      final purge = await photos.photoPurgeList(ownerId);
      if (purge.isNotEmpty) await photos.removePhotos(ownerId, purge);
      return true;
    } catch (_) {
      return false;
    }
  }

  static List<ArrowMark?> _fit(List<ArrowMark?> marks, int arrows) =>
      marks.length > arrows ? marks.sublist(0, arrows) : marks;

  Future<void> setEndStance(String endId, Stance? stance) async {
    await _guard(TrainingTable.ends, endId);
    final e = await _row(TrainingTable.ends, endId);
    await _channel.save(TrainingTable.ends, {
      ...e.data,
      'stance': stance?.name,
    });
    _changed();
  }

  /// Ритуал стрелка: последний по времени правки неудалённый; нет —
  /// `null`.
  Future<Routine?> routine() async {
    TrainingRow? last;
    for (final r in await _store.rows(ownerId, TrainingTable.routines)) {
      if (r.deleted) continue;
      if (last == null || r.clientUpdatedAt.isAfter(last.clientUpdatedAt)) {
        last = r;
      }
    }
    if (last == null) return null;
    final steps = switch (last.data['steps']) {
      final List<Object?> l => [
        for (final x in l)
          if (RoutineStep.fromWire(x) case final s?) s,
      ],
      _ => const <RoutineStep>[],
    };
    return Routine(
      id: last.key,
      steps: steps,
      anchorPhrase: last.data['anchor_phrase'] as String?,
    );
  }

  /// Сохраняет ритуал: [steps] (1–8, название 1–60 символов, секунды 1–60
  /// или нет) и фразу-якорь [anchor] (пустая — нет). Ритуал один: правится
  /// та же строка.
  Future<void> saveRoutine(List<RoutineStep> steps, String? anchor) async {
    if (steps.length < minRoutineSteps || steps.length > maxRoutineSteps) {
      throw ArgumentError('routine: $minRoutineSteps..$maxRoutineSteps steps');
    }
    final clean = <Map<String, Object?>>[];
    for (final s in steps) {
      final title = s.title.trim();
      if (title.isEmpty || title.length > maxRoutineStepTitleLength) {
        throw ArgumentError(
          'routine step title: 1..$maxRoutineStepTitleLength',
        );
      }
      final sec = s.seconds;
      if (sec != null && (sec < 1 || sec > maxRoutineStepSeconds)) {
        throw ArgumentError('routine step seconds: 1..$maxRoutineStepSeconds');
      }
      clean.add(RoutineStep(title: title, seconds: sec).toWire());
    }
    final current = await routine();
    await _channel.save(TrainingTable.routines, {
      'id': current?.id ?? _newId(),
      'steps': clean,
      'anchor_phrase': _clip(anchor, maxAnchorPhraseLength),
    });
    _changed();
  }

  /// «Сделал» упражнение [drillId] сегодня; [sessionId] — если на
  /// тренировке. Отвечает id отметки.
  Future<String> logDrill(String drillId, {String? sessionId}) async {
    if (!RegExp(r'^[a-z0-9_]{1,64}$').hasMatch(drillId)) {
      throw ArgumentError('drill id: $drillId');
    }
    final now = _clock.now().toLocal();
    final id = _newId();
    await _channel.save(TrainingTable.drillLog, {
      'id': id,
      'drill_id': drillId,
      'done_on':
          '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}',
      'session_id': sessionId,
    });
    _changed();
    return id;
  }

  /// Отметки «Сделал», новые первыми; с [since] — начиная с этого дня.
  Future<List<DrillLogEntry>> drillLog({DateTime? since}) async {
    final from = since == null
        ? null
        : DateTime(since.year, since.month, since.day);
    final out = <(DrillLogEntry, DateTime)>[];
    for (final r in await _store.rows(ownerId, TrainingTable.drillLog)) {
      if (r.deleted) continue;
      final day = DateTime.tryParse('${r.data['done_on']}');
      final drill = r.data['drill_id'];
      if (day == null || drill is! String) continue;
      final doneOn = DateTime(day.year, day.month, day.day);
      if (from != null && doneOn.isBefore(from)) continue;
      out.add((
        DrillLogEntry(
          id: r.key,
          drillId: drill,
          doneOn: doneOn,
          sessionId: r.data['session_id'] as String?,
        ),
        r.clientUpdatedAt,
      ));
    }
    out.sort((a, b) {
      final c = b.$1.doneOn.compareTo(a.$1.doneOn);
      return c != 0 ? c : b.$2.compareTo(a.$2);
    });
    return [for (final e in out) e.$1];
  }

  /// Ставит цель месяца [month] в стрелах; `null` — снимает.
  Future<void> setMonthGoal(DateTime month, int? arrows) async {
    final key = _monthKey(month);
    if (arrows == null) {
      await _channel.delete(TrainingTable.goals, key);
    } else {
      if (arrows < 1 || arrows > maxMonthGoal) {
        throw RangeError.range(arrows, 1, maxMonthGoal);
      }
      await _channel.save(TrainingTable.goals, {
        'month': key,
        'arrows': arrows,
        'deleted_at': null,
      });
    }
    _changed();
  }

  Future<void> deleteEnd(String endId) async {
    await _guard(TrainingTable.ends, endId);
    final e = await _store.row(ownerId, TrainingTable.ends, endId);
    await _channel.delete(TrainingTable.ends, endId);
    final blockId = e?.data['block_id'];
    if (blockId is String) {
      final b = await _store.row(ownerId, TrainingTable.blocks, blockId);
      if (b != null &&
          !b.deleted &&
          BlockKind.fromWire(b.data['kind']) == BlockKind.match) {
        await _dropStaleShootoff(b);
      }
    }
    _changed();
  }

  /// Удаляет блок вместе с его подходами.
  Future<void> deleteBlock(String blockId) async {
    await _guard(TrainingTable.blocks, blockId);
    await _deleteBlock(blockId);
    _changed();
  }

  Future<void> _deleteBlock(String blockId) async {
    final ends = await _store.rows(ownerId, TrainingTable.ends);
    for (final e in ends) {
      if (e.data['block_id'] == blockId) {
        await _channel.delete(TrainingTable.ends, e.key);
      }
    }
    await _channel.delete(TrainingTable.blocks, blockId);
  }

  /// Удаляет тренировку целиком.
  Future<void> deleteSession(String sessionId) async {
    await _guard(TrainingTable.sessions, sessionId);
    final view = await session(sessionId);
    if (view == null) return;
    for (final b in view.blocks) {
      await _deleteBlock(b.id);
    }
    await _channel.delete(TrainingTable.sessions, sessionId);
    _changed();
  }

  /// «Закончить»: время конца, «как прошло», заметка, «перед стартом».
  /// Пустые блоки (ни одной стрелы) убираются: недострелянное просто не
  /// записано. Уже законченную — правит, время конца не меняет.
  Future<void> finish(
    String sessionId, {
    int? moodAfter,
    String? note,
    bool beforeCompetition = false,
    String? competitionLabel,
  }) async {
    await _guard(TrainingTable.sessions, sessionId);
    _checkMood(moodAfter, 'moodAfter');
    final view = await session(sessionId);
    if (view == null) throw StateError('no training session $sessionId');
    for (final b in view.blocks) {
      if (b.arrows == 0) await _deleteBlock(b.id);
    }
    final s = view.session.row;
    final cleanNote = _clip(note, maxNoteLength);
    final label = beforeCompetition
        ? _clip(competitionLabel, maxCompetitionLabelLength)
        : null;
    var ended = _clock.now();
    final started = view.session.startedAt;
    if (ended.isBefore(started)) ended = started;
    await _channel.save(TrainingTable.sessions, {
      ...s.data,
      'ended_at': s.data['ended_at'] ?? _iso(ended),
      'mood_after': moodAfter,
      'note': cleanNote,
      'before_competition': beforeCompetition,
      'competition_label': label,
    });
    _changed();
  }

  /// «Не учитывать в статистике» у тренировки — единственная правка,
  /// которую принимает копия клубного соревнования.
  Future<void> setStatsHidden(String sessionId, bool hidden) async {
    final s = await _row(TrainingTable.sessions, sessionId);
    await _channel.save(TrainingTable.sessions, {
      ...s.data,
      'stats_hidden': hidden,
    });
    _changed();
  }

  /// Копия клубного соревнования только для чтения.
  Future<void> _guard(TrainingTable t, String key) async {
    final r = await _store.row(ownerId, t, key);
    if (r != null && r.data['origin_comp_id'] != null) {
      throw const TrainingReadOnly();
    }
  }

  Future<TrainingRow> _row(TrainingTable t, String key) async {
    final r = await _store.row(ownerId, t, key);
    if (r == null || r.deleted) throw StateError('no ${t.wire} $key');
    return r;
  }

  // ---- отправка ----

  void _changed() {
    if (_closed) return;
    _changes.add(null);
    if (autoSync) _schedule(syncDelay);
    _queueRefresh();
  }

  Future<void> _refreshing = Future.value();

  /// Пересчёт состояния отправки по очереди (и до [close]).
  void _queueRefresh() {
    _refreshing = _refreshing.then((_) => _closed ? null : _refreshState());
  }

  void _schedule(Duration delay) {
    if (_closed) return;
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(sync()));
  }

  Future<void> _refreshState({
    bool? offline,
    bool? needsLogin,
    bool? needsProfile,
  }) async {
    final pending = await _store.dirty(ownerId);
    var rejected = 0;
    for (final t in TrainingTable.values) {
      for (final r in await _store.rows(ownerId, t, includeDeleted: true)) {
        if (r.rejected != null) rejected++;
      }
    }
    _setState(
      TrainingSyncState(
        pending: pending.length + rejected,
        offline: offline ?? _syncState.offline,
        needsLogin: needsLogin ?? _syncState.needsLogin,
        needsProfile: needsProfile ?? _syncState.needsProfile,
        rejected: rejected,
        photos: _photos == null ? 0 : await pendingPhotos(),
        syncing: _syncing,
        known: true,
      ),
    );
  }

  void _setState(TrainingSyncState s) {
    if (_closed) return;
    _syncState = s;
    _sync.add(s);
  }

  /// «Повторить»: строки, которые сервер отклонил, уходят ещё раз.
  Future<void> retryRejected() async {
    if (_closed) return;
    await _store.clearRejected(ownerId);
    // Идёт другая отправка — она сама запланирует следующую.
    await sync(now: true);
  }

  /// Отправить и получить сейчас. Не бросает. [now] — не ждать задержки
  /// после прошлой неудачи.
  Future<TrainingSyncReport?> sync({bool now = false}) async {
    if (_closed || _syncing) return null;
    _syncing = true;
    _timer?.cancel();
    await _refreshState();
    final TrainingSyncReport report;
    try {
      report = await _channel.sync(now: now);
    } finally {
      _syncing = false;
    }
    if (report.error case (final e, final st)? when _reported.add('$e')) {
      onError?.call(e, st);
    }
    if (_closed) return report;
    final blocked = report.offline || report.needsLogin || report.needsProfile;
    if (report.pulled > 0) _changes.add(null);
    final photosDone = blocked ? false : await _syncPhotos();
    if (_closed) return report;
    await _refreshState(
      offline: report.offline,
      needsLogin: report.needsLogin,
      needsProfile: report.needsProfile,
    );
    if (autoSync && !photosDone && !blocked) {
      // Снимки не ушли, хотя строки ушли: ещё раз через 30 с.
      _schedule(const Duration(seconds: 30));
    }
    if (autoSync && !blocked && _syncState.pending > _syncState.rejected) {
      // Правка сделана, пока шла отправка: иначе ждала бы следующей правки.
      _schedule(syncDelay);
    }
    if (autoSync &&
        report.offline &&
        (_syncState.pending > 0 ||
            (await _store.photoPaths(ownerId)).isNotEmpty)) {
      final wait = _channel.notBefore;
      final now = _clock.now();
      var delay = wait == null
          ? TrainingChannel.maxDelay
          : wait.difference(now);
      if (delay < TrainingChannel.minDelay) delay = TrainingChannel.minDelay;
      // Без связи на стрельбище не долбим сервер: не чаще раза в 30 с.
      if (delay < const Duration(seconds: 30)) {
        delay = const Duration(seconds: 30);
      }
      _schedule(delay);
    }
    return report;
  }

  Future<void> close() async {
    _timer?.cancel();
    await _refreshing;
    _closed = true;
    _timer?.cancel();
    await _changes.close();
    await _sync.close();
  }
}

String _iso(DateTime t) => t.toUtc().toIso8601String();

/// `yyyy-MM-01` — ключ цели месяца (местный месяц).
String _monthKey(DateTime t) {
  final m = monthOf(t);
  return '${m.year.toString().padLeft(4, '0')}-'
      '${m.month.toString().padLeft(2, '0')}-01';
}

DateTime? _time(Object? v) => v is String ? DateTime.parse(v).toUtc() : null;

int? _int(Object? v) => switch (v) {
  final int i => i,
  final num n => n.toInt(),
  final String s => int.tryParse(s),
  _ => null,
};

double? _double(Object? v) => switch (v) {
  final num n => n.toDouble(),
  final String s => double.tryParse(s),
  _ => null,
};

String? _clip(String? s, int max) {
  final t = s?.trim();
  if (t == null || t.isEmpty) return null;
  return t.length <= max ? t : t.substring(0, max);
}
