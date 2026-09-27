import 'package:nysana_core/nysana_core.dart';

import 'fold.dart';
import 'lease.dart';
import 'log.dart';
import 'model.dart';
import 'params.dart';
import 'projection.dart';
import 'protests.dart';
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
    this.onFold,
  }) : _log = log,
       _paramsCheck = ParamsCheck(_store);

  final WorkerStore _store;
  final ParamsCheck _paramsCheck;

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

  /// Длительность каждой свёртки этапа (`fold_ms`, §11) — `main` кладёт её в
  /// гистограмму `/metrics`.
  final void Function(Duration)? onFold;

  /// Один проход: проверка параметров одной непроверенной дисциплины (§10
  /// доп. подпроекта 3, задача 12 — «раз за итерацию, до живой свёртки»,
  /// глобально по всем турнирам, не по одному), затем все турниры с работой,
  /// каждый — до полного вычерпывания новых событий ниже горизонта на момент
  /// начала прохода.
  Future<void> iterate() async {
    await _paramsCheck.checkOne(epoch);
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
    final sw = Stopwatch()..start();
    final projectionSet = await computeProjectionSet(
      _store,
      inputs,
      stages,
      coreVersion: coreVersion,
    );
    onFold?.call(sw.elapsed);
    final write = diffStage(
      projectionSet,
      current,
      tournamentId: tournamentId,
      cursor: cursor,
    );
    await _store.writeStage(epoch, write);
  }
}

/// `buildSnapshot` + сборка меж-этапных источников + `foldStage` для одного
/// этапа (§5.2 шаг 5, §6, §7) — общая для живого цикла ([WorkerLoop]) и
/// очереди пересчёта (`recompute.RecomputeQueue`, задача 11: «reuse the
/// loop's per-stage refold machinery … rather than duplicating»), вынесена
/// сюда из приватного метода `WorkerLoop` этой же задачи.
///
/// Ловит только [SnapshotError] (§12, решение контролёра по итогам ревью
/// задачи 10, task-11 fix): параметры дисциплины/зачёта, не прошедшие
/// проверку ядра, становятся `ProjectionSet.error` для этого этапа, а не
/// падением всего прохода — `foldStage` сама уже ловит исключения ядра
/// внутри самой свёртки, этот `try` ловит только то, что происходит раньше
/// неё (`buildSnapshot`, сборка меж-этапных источников), чего `foldStage` в
/// принципе не может увидеть. Любое другое исключение — в частности, ошибка
/// БД/соединения при чтении меж-этапных источников
/// ([_withCrossStageData]) — не поймано здесь: оно уходит к вызывающей
/// стороне как есть, а не становится ложной `ProjectionSet.error` строкой,
/// которую затем ошибочно посчитали бы записанной (§12: «событие не
/// пропускается молча» — молчаливый проглот транзитной ошибки БД в
/// error-строку как раз и был бы такой пропажей, только что не события, а
/// того, что этап вообще не сворачивался в этом проходе).
///
/// `proj_protest` (§7, задача 13) — добавлена здесь, а не в `fold.foldStage`:
/// протесты не входят ни в один снимок ядра (`StageSnapshot`) и не участвуют
/// в свёртке — `protest_case`/подписи независимы от `QualificationState`/
/// `EliminationSnapshot`, ядро о них вообще не знает (§7: «только для
/// экранов»). Читается отдельным вызовом [WorkerStore.protestsOfStage] —
/// решение задачи 13 (см. отчёт): он идёт *внутри* этого `try`, но не под
/// `on SnapshotError` — Dart ловит по типу, так что ошибка БД оттуда проходит
/// этот `catch` насквозь и уходит к вызывающей стороне как есть, той же
/// дорогой, что и ошибка БД из [_withCrossStageData] выше (§12, тот же
/// абзац) — не становится `ProjectionSet.error`. На пути `SnapshotError`
/// (когда до `foldStage` вообще не дошло) `proj_protest` намеренно не
/// добавляется — `ProjectionSet.error` несёт только `proj_stage_status`
/// (`fold.errorSetFor`), а этот проход этапа ничего, кроме ошибки, не считал
/// — включая протесты, которые из-за плохих параметров дисциплины никак не
/// пострадали бы сами по себе, но раз свёртка этапа в целом провалилась, эта
/// её часть тоже остаётся нетронутой (absent, не пустой — Task 9's
/// absent-vs-empty ruling), а не переписывается по одному отдельному успешно
/// прочитанному куску.
Future<ProjectionSet> computeProjectionSet(
  WorkerStore store,
  StageInputs inputs,
  List<StageMeta> stages, {
  required String coreVersion,
}) async {
  try {
    final snap = buildSnapshot(inputs);
    if (snap == null) {
      throw SnapshotError(
        inputs.stageId,
        'unknown stage kind: '
        '${inputs.stageKind}',
      );
    }
    final withSources = await _withCrossStageData(store, snap, inputs, stages);
    final folded = foldStage(
      withSources,
      inputs.events,
      coreVersion: coreVersion,
    );
    final protests = await store.protestsOfStage(inputs.stageId);
    final status = folded['proj_stage_status'].single;
    return ProjectionSet(
      tables: {
        ...folded.tables,
        'proj_protest': protestRowsOf(
          protests,
          computedAtSeq: status['computed_at_seq']! as int,
          coreVersion: coreVersion,
        ),
      },
    );
  } on SnapshotError catch (error, stack) {
    return errorSetFor(
      inputs.stageId,
      inputs.events,
      error,
      stack,
      coreVersion: coreVersion,
    );
  }
}

/// Меж-этапная сборка, которую `buildSnapshot` сама сделать не может — она
/// видит только один этап (Task 7-8 report): `ElimSnap.feeding` и
/// `AggregateSnap.sources` собирает вызывающая сторона, у которой в руках
/// входные данные всех этапов турнира.
Future<StageSnapshot> _withCrossStageData(
  WorkerStore store,
  StageSnapshot snap,
  StageInputs inputs,
  List<StageMeta> stages,
) async {
  if (snap is ElimSnap) {
    // Квалификационный этап той же программы: тот же competition_id,
    // seq == stageSeq - 1.
    final qualMeta = _findStage(
      stages,
      competitionId: inputs.competitionId,
      seq: inputs.stageSeq - 1,
      kind: 'qualification',
    );
    final feeding = await _qualificationRef(store, qualMeta);
    // Источник не собран (квалификация ещё не начата, stageInputs == null)
    // — feeding остаётся null: proj_final_ranking отсутствует в наборе, не
    // пустая (§6/Task 9 absent-vs-empty ruling).
    if (feeding == null) return snap;
    return ElimSnap(snap.core, feeding, competitionId: snap.competitionId);
  }
  if (snap is AggregateSnap) {
    final groupOfEntry = await store.entryGroups(
      inputs.tournamentId,
      snap.params.groupBy,
    );
    final sources = <FinalRankingSource>[];
    for (final competitionId in {for (final s in stages) s.competitionId}) {
      final qualMeta = _findStage(
        stages,
        competitionId: competitionId,
        kind: 'qualification',
      );
      final feeding = await _qualificationRef(store, qualMeta);
      // Программа, чья квалификация ещё не начата — источник не собран,
      // эта программа просто не входит в sources этого прохода.
      if (feeding == null) continue;

      final elimMeta = _findStage(
        stages,
        competitionId: competitionId,
        kind: 'elimination',
      );
      EliminationSnapshot? eliminationSnap;
      var eliminationEvents = const <StoredEvent>[];
      if (elimMeta != null) {
        final elimInputs = await store.stageInputs(elimMeta.stageId);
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

Future<QualificationStateRef?> _qualificationRef(
  WorkerStore store,
  StageMeta? meta,
) async {
  if (meta == null) return null;
  final inputs = await store.stageInputs(meta.stageId);
  if (inputs == null) return null;
  final snap = buildSnapshot(inputs);
  if (snap is! QualSnap) return null;
  return QualificationStateRef(snapshot: snap.core, events: inputs.events);
}

StageMeta? _findStage(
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
