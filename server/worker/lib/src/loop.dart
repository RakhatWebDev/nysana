import 'package:nysana_core/nysana_core.dart';

import 'fold.dart';
import 'lease.dart';
import 'log.dart';
import 'model.dart';
import 'projection.dart';
import 'snapshot.dart';
import 'store.dart';

/// Один проход цикла воркера (§5.2): для каждого турнира с работой — читать
/// новые события пачками (шаг 2), найти по ним «грязные» этапы и
/// распространить грязноту между этапами одной программы/турнира (шаг 3,
/// решение контролёра после ревью задач 7–8), собрать каждому грязному этапу
/// его снимок вместе с меж-этапными источниками, свернуть и записать (шаги
/// 5–6), и продвинуть курсор турнира только если все его грязные этапы этого
/// прохода записаны — успехом или `error` (§12: событие не пропускается
/// молча). `LISTEN events`/таймер между вызовами [iterate] и шаг очереди
/// пересчёта после них (§5.2 п.7) — забота `main` (задача 14), не этого
/// класса: [iterate] сама не ждёт и не спит, только один проход.
final class WorkerLoop {
  WorkerLoop(
    this._store, {
    required this.epoch,
    required this.coreVersion,
    this.batchLimit = 500,
    Log? log,
  }) : _log = log;

  final WorkerStore _store;

  /// Эпоха аренды (§4), с которой пишет этот проход — постоянна на всё время
  /// жизни этого экземпляра; новую аренду (после потери и повторного захвата
  /// блокировки) обслуживает новый `WorkerLoop` — «все кеши сброшены» (§4
  /// шаг 3) верно и для этого класса, у которого их и так нет между вызовами
  /// [iterate] (полная свёртка при каждом изменении, §2).
  final int epoch;
  final String coreVersion;

  /// Размер одной пачки [WorkerStore.readAbove] (§5.2 шаг 2: «readAbove
  /// пачками»).
  final int batchLimit;

  final Log? _log;

  /// Один проход: все турниры с работой, каждый — до полного вычерпывания
  /// новых событий ниже горизонта на момент начала прохода.
  Future<void> iterate() async {
    for (final tournamentId in await _store.tournamentsWithWork()) {
      await _iterateTournament(tournamentId);
    }
  }

  Future<void> _iterateTournament(String tournamentId) async {
    final directDirty = <String>{};
    final resolutions = <String>{};
    final disciplinesTouched = <String>{};

    var cursor = await _store.currentCursor(tournamentId);
    Cursor? lastRead;
    while (true) {
      final (events, next) = await _store.readAbove(
        tournamentId,
        cursor,
        limit: batchLimit,
      );
      if (events.isEmpty) break;
      for (final e in events) {
        final stageId = e.stageId;
        if (stageId != null) directDirty.add(stageId);
        switch (e.type) {
          case 'quarantine.resolved':
            resolutions.add(e.eventId);
          case 'rules.approve':
          case 'rules.reapproval_signed':
            final disciplineId = e.payload['tournament_discipline_id'];
            if (disciplineId is String) disciplinesTouched.add(disciplineId);
        }
      }
      lastRead = next;
      cursor = next;
      if (events.length < batchLimit) break;
    }
    // tournamentsWithWork() сказала, что здесь есть работа — но горизонт
    // (снимок на начало этого прохода) мог за это время уже не пропустить ни
    // одной строки; тогда просто нечего делать в этот проход.
    if (lastRead == null) return;

    // quarantine.resolved — событие уровня турнира без своего stage_id
    // (§2.8): этапы его выпущенных событий находит только join БД.
    for (final resolutionId in resolutions) {
      directDirty.addAll(await _store.releasedStagesOf(resolutionId));
    }

    final stages = await _store.stagesOfTournament(tournamentId);
    if (disciplinesTouched.isNotEmpty) {
      for (final s in stages) {
        if (disciplinesTouched.contains(s.tournamentDisciplineId)) {
          directDirty.add(s.stageId);
        }
      }
    }

    final dirty = _propagateDirty(directDirty, stages);

    var allWritten = true;
    for (final stageId in dirty) {
      try {
        await _writeStage(stageId, tournamentId, lastRead, stages);
      } on StaleEpoch {
        // §4: зомби-воркер — не наш курсор двигать, выходим немедленно и
        // целиком (не только из этого турнира) — вызывающая сторона (`main`)
        // ловит это и завершает процесс кодом 3.
        rethrow;
      } on Object catch (error, stack) {
        // Ошибка БД (обрыв соединения и т. п., §12) — не StaleEpoch: курсор
        // турнира не продвигаем, следующий проход дочитает и допишет.
        _log?.error(
          'stage write failed — cursor withheld, retried next iteration',
          tournamentId: tournamentId,
          stageId: stageId,
          error: error,
          stack: stack,
        );
        allWritten = false;
      }
    }

    // §5.2 шаг 6 / §12: курсор турнира продвигается, только если все его
    // грязные этапы этого прохода записаны — успехом или `error`.
    if (allWritten) {
      await _store.advanceCursor(epoch, tournamentId, lastRead, coreVersion);
    }
  }

  /// Распространение грязноты (§5.2 п.3, решение контролёра): грязный
  /// квалификационный этап делает грязным сеточный этап своей программы (тот
  /// же `competition_id`) и все агрегатные этапы турнира; грязный сеточный —
  /// агрегатные (в т.ч. сеточный, ставший грязным только что через
  /// квалификацию — единый проход, без отдельной точки неподвижности).
  Set<String> _propagateDirty(Set<String> directDirty, List<StageMeta> stages) {
    final dirty = {...directDirty};
    final qualDirtyCompetitions = {
      for (final s in stages)
        if (s.kind == 'qualification' && directDirty.contains(s.stageId))
          s.competitionId,
    };
    for (final s in stages) {
      if (s.kind == 'elimination' &&
          qualDirtyCompetitions.contains(s.competitionId)) {
        dirty.add(s.stageId);
      }
    }
    final anyBracketOrQualDirty =
        qualDirtyCompetitions.isNotEmpty ||
        stages.any((s) => s.kind == 'elimination' && dirty.contains(s.stageId));
    if (anyBracketOrQualDirty) {
      for (final s in stages) {
        if (s.kind == 'aggregate') dirty.add(s.stageId);
      }
    }
    return dirty;
  }

  Future<void> _writeStage(
    String stageId,
    String tournamentId,
    Cursor cursor,
    List<StageMeta> stages,
  ) async {
    final inputs = await _store.stageInputs(stageId);
    // §6: этап без действующего stage.started не сворачивается и проекций не
    // имеет — «выполнен» без единой записи, не блокирует курсор.
    if (inputs == null) return;
    final current = await _store.currentProjections(stageId);
    final projectionSet = await _computeProjectionSet(inputs, stages);
    final write = diffStage(
      projectionSet,
      current,
      tournamentId: tournamentId,
      cursor: cursor,
    );
    await _store.writeStage(epoch, write);
  }

  /// `buildSnapshot` + сборка меж-этапных источников + `foldStage` в одном
  /// try (§12, решение контролёра): исключение на любом из трёх шагов —
  /// `ProjectionSet.error` для этого этапа, а не падение всего прохода.
  /// `foldStage` сама уже ловит исключения ядра внутри самой свёртки — этот
  /// try ловит то, что происходит раньше (`buildSnapshot`, чтение
  /// источников), чего `foldStage` в принципе не может увидеть.
  Future<ProjectionSet> _computeProjectionSet(
    StageInputs inputs,
    List<StageMeta> stages,
  ) async {
    try {
      final snap = buildSnapshot(inputs);
      if (snap == null) {
        throw SnapshotError(
          inputs.stageId,
          'unknown stage kind: '
          '${inputs.stageKind}',
        );
      }
      final withSources = await _withCrossStageData(snap, inputs, stages);
      return foldStage(withSources, inputs.events, coreVersion: coreVersion);
    } on Object catch (error, stack) {
      return _errorProjectionSet(inputs.stageId, inputs.events, error, stack);
    }
  }

  /// Меж-этапная сборка, которую `buildSnapshot` сама сделать не может — она
  /// видит только один этап (Task 7-8 report): `ElimSnap.feeding` и
  /// `AggregateSnap.sources` собирает цикл, у которого в руках входные данные
  /// всех этапов турнира.
  Future<StageSnapshot> _withCrossStageData(
    StageSnapshot snap,
    StageInputs inputs,
    List<StageMeta> stages,
  ) async {
    if (snap is ElimSnap) {
      // Квалификационный этап той же программы: тот же competition_id,
      // seq == stageSeq - 1.
      final qualMeta = _find(
        stages,
        competitionId: inputs.competitionId,
        seq: inputs.stageSeq - 1,
        kind: 'qualification',
      );
      final feeding = await _qualificationRef(qualMeta);
      // Источник не собран (квалификация ещё не начата, stageInputs == null)
      // — feeding остаётся null: proj_final_ranking отсутствует в наборе, не
      // пустая (§6/Task 9 absent-vs-empty ruling).
      if (feeding == null) return snap;
      return ElimSnap(snap.core, feeding, competitionId: snap.competitionId);
    }
    if (snap is AggregateSnap) {
      final groupOfEntry = await _store.entryGroups(
        inputs.tournamentId,
        snap.params.groupBy,
      );
      final sources = <FinalRankingSource>[];
      for (final competitionId in {for (final s in stages) s.competitionId}) {
        final qualMeta = _find(
          stages,
          competitionId: competitionId,
          kind: 'qualification',
        );
        final feeding = await _qualificationRef(qualMeta);
        // Программа, чья квалификация ещё не начата — источник не собран,
        // эта программа просто не входит в sources этого прохода.
        if (feeding == null) continue;

        final elimMeta = _find(
          stages,
          competitionId: competitionId,
          kind: 'elimination',
        );
        EliminationSnapshot? eliminationSnap;
        var eliminationEvents = const <StoredEvent>[];
        if (elimMeta != null) {
          final elimInputs = await _store.stageInputs(elimMeta.stageId);
          if (elimInputs != null) {
            final built = buildSnapshot(elimInputs);
            if (built is ElimSnap) {
              eliminationSnap = built.core;
              eliminationEvents = elimInputs.events;
            }
          }
        }

        sources.add(
          FinalRankingSource(
            qualification: feeding,
            elimination: eliminationSnap,
            eliminationEvents: eliminationEvents,
            dsqEffect:
                eliminationSnap?.params.dsqEffect ?? feeding.snapshot.dsqEffect,
            groupOfEntry: groupOfEntry,
          ),
        );
      }
      return AggregateSnap(snap.stageId, snap.params, sources);
    }
    return snap; // QualSnap — нет меж-этапных источников для сборки.
  }

  Future<QualificationStateRef?> _qualificationRef(StageMeta? meta) async {
    if (meta == null) return null;
    final inputs = await _store.stageInputs(meta.stageId);
    if (inputs == null) return null;
    final snap = buildSnapshot(inputs);
    if (snap is! QualSnap) return null;
    return QualificationStateRef(snapshot: snap.core, events: inputs.events);
  }

  StageMeta? _find(
    List<StageMeta> stages, {
    required String competitionId,
    int? seq,
    required String kind,
  }) {
    for (final s in stages) {
      if (s.competitionId == competitionId &&
          s.kind == kind &&
          (seq == null || s.seq == seq)) {
        return s;
      }
    }
    return null;
  }

  /// Та же error-строка, которую построила бы `foldStage`, для исключения,
  /// брошенного раньше неё (`buildSnapshot`/сборка источников, см.
  /// [_computeProjectionSet]) — не переиспользует приватные помощники
  /// `fold.dart` (они не экспортированы), но считает то же самое: max `seq`/
  /// `stage_event_no` среди событий этого этапа.
  ProjectionSet _errorProjectionSet(
    String stageId,
    List<StoredEvent> events,
    Object error,
    StackTrace stack,
  ) {
    var seq = 0;
    var stageEventNo = 0;
    for (final e in events) {
      if (e.stageId != stageId) continue;
      if (e.seq > seq) seq = e.seq;
      final no = e.stageEventNo;
      if (no != null && no > stageEventNo) stageEventNo = no;
    }
    return ProjectionSet.error(
      stageId,
      error.toString(),
      stack,
      computedAtSeq: seq,
      computedAtStageEventNo: stageEventNo,
      coreVersion: coreVersion,
    );
  }
}
