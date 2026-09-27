import 'package:nysana_core/nysana_core.dart' show canonicalJson;
import 'package:postgres/postgres.dart' show PgException, ServerException;

import 'lease.dart';
import 'log.dart';
import 'loop.dart';
import 'model.dart';
import 'projection.dart';
import 'store.dart';

/// Официальные поля каждой таблицы (§5 п.7 доп. подпроекта 3, §9: «места/
/// позиции, `qualified`, посев, победители матчей, итоговые места») —
/// единственные, что попадают в `recompute_report`. Диф самой записи
/// ([projection.diffStage]) сравнивает куда шире (вплоть до `arrows`/
/// `flags`) — то, что решает upsert/delete строки, а не то, что стоит
/// показать оператору как «результат изменился».
const Map<String, List<String>> _officialColumns = {
  'proj_standing': ['rank', 'qualified', 'seed'],
  'proj_match': ['winner_entry'],
  'proj_final_ranking': ['place'],
};

/// tournament.status считается «архивом» для §9 (свёртка без записи, если не
/// задано `scope.force`).
const _archivedStatuses = {'closed', 'archived'};

/// Пересчёт (§5.3/§9 доп. подпроекта 3, §3 — версия ядра): очередь заданий
/// `recompute_job`, самопроверка и слежение за версией ядра турнира.
/// Переиспользует ту же сборку снимка + меж-этапных источников + свёртку, что
/// и живой цикл (`loop.computeProjectionSet`, вынесена из `WorkerLoop` этой
/// же задачей ровно затем, чтобы не заводить вторую копию этой логики —
/// «reuse the loop's per-stage refold machinery … rather than duplicating»).
/// Запись изменившихся строк тоже идёт тем же путём, что и у живого цикла
/// (`WorkerStore.writeStage`, `proj_begin(epoch)` внутри), как и правка
/// `worker_cursor.core_version` ([checkCoreVersion]) — «writes go through
/// proj_begin(epoch) like everything else».
final class RecomputeQueue {
  RecomputeQueue(
    this._store, {
    required this.epoch,
    required this.coreVersion,
    Log? log,
    Stopwatch Function()? stopwatch,
  }) : _log = log,
       _newStopwatch = stopwatch ?? Stopwatch.new;

  final WorkerStore _store;

  /// Эпоха аренды (§4) — как и у `WorkerLoop`, постоянна на всё время жизни
  /// этого экземпляра; писать пересчитанные проекции можно только с ней.
  final int epoch;
  final String coreVersion;
  final Log? _log;

  /// Фабрика секундомера для [recomputeStep]'s бюджета (fix round 1, п.2) —
  /// по умолчанию настоящий `Stopwatch.new`; юнит-тесты подменяют её
  /// поддельным секундомером (без реальных `sleep`), чтобы детерминированно
  /// проверить разрез задания по бюджету.
  final Stopwatch Function() _newStopwatch;

  /// Один шаг очереди (§5.2 п.7, §9): живые события — вперёд, очередь — после
  /// них и не более одного задания за вызов, чтобы длинная очередь не
  /// задерживала живой ввод (Review Focus #5 доп. подпроекта 3: «пересчёт не
  /// тормозит живой ввод»); порядок вызова (`WorkerLoop.iterate()`, затем
  /// [recomputeStep]) — забота вызывающей стороны (`main`, задача 14), не
  /// этого класса.
  ///
  /// Берёт одно задание `status = 'queued'`, сворачивает этапы его `scope`
  /// один за другим, сравнивая официальные итоги старых и новых проекций
  /// (только поля [_officialColumns] — §5 п.7) и записывая изменившиеся
  /// строки (если разрешено — см. архив ниже). [budget] ограничивает, сколько
  /// времени это задание может занять за один вызов (fix round 1, п.2):
  /// после каждого этапа, если этапов ещё остаётся и время вышло, оставшиеся
  /// этапы не трогаются в этом вызове — задание завершается `done` с уже
  /// накопленным отчётом плюс `report.continued_as`, а новое задание с тем
  /// же `reason`/`priority` (и тем же `scope`, кроме `stages` — там только
  /// оставшиеся) занимает его место в очереди. Непустой список изменений —
  /// строка лога `level=alarm` (это и есть `recompute_report`); при
  /// исключении — `failed` с `report.error` (плюс `report.changes`,
  /// накопленные до сбоя — те этапы реально записаны, отчёт не должен их
  /// прятать) — исключение `StaleEpoch`, которое не заворачивается в
  /// `report.error`, см. ниже.
  ///
  /// `false` — очередь пуста, шагу нечего делать; `true` — задание найдено
  /// (и обработано — полностью, частично с продолжением, или неудачей).
  Future<bool> recomputeStep(Duration budget) async {
    final job = await _store.claimRecomputeJob(epoch);
    if (job == null) return false;

    final stageIds = _stageIdsOf(job.scope);
    final changes = <Map<String, Object?>>[];
    try {
      // §9: «архив — свёртка в памяти и сравнение, без записи. Запись
      // архивных проекций — только если в scope задания force: true и
      // указан reason» (это поле scope, не одноимённая колонка
      // recompute_job.reason — см. RecomputeJob.scope).
      final force = job.scope['force'] == true && job.scope['reason'] is String;
      final sw = _newStopwatch()..start();

      for (var i = 0; i < stageIds.length; i++) {
        final change = await _recomputeStage(stageIds[i], force: force);
        if (change != null) changes.add(change);

        final stagesLeft = stageIds.length - (i + 1);
        if (stagesLeft > 0 && sw.elapsed > budget) {
          final continuedAs = await _continueJob(job, i + 1);
          await _store.completeRecomputeJob(job.id, {
            'changes': changes,
            'continued_as': continuedAs,
          });
          if (changes.isNotEmpty) {
            _log?.alarm(
              'recompute_report: official results changed',
              error: changes,
            );
          }
          return true;
        }
      }

      await _store.completeRecomputeJob(job.id, {'changes': changes});
      if (changes.isNotEmpty) {
        _log?.alarm(
          'recompute_report: official results changed',
          error: changes,
        );
      }
      return true;
    } on StaleEpoch {
      // §4: зомби-воркер — не наше дело помечать задание failed, эпоха уже
      // не наша; выходим целиком, как и `WorkerLoop._iterateTournament` —
      // `main` ловит это и завершает процесс кодом 3. Задание остаётся
      // `running`: следующий главный экземпляр видит ту же строку, но
      // `claimRecomputeJob` берёт только `queued` — операторский разбор
      // зависшего `running`-задания после потери лидерства вне v1 (см.
      // концерн в отчёте задачи).
      rethrow;
    } on Object catch (error, stack) {
      if (isTransientDbError(error)) {
        // §12: временная ошибка БД — повтор, а не `failed`: задание снова в
        // очереди (если соединение живо; иначе его вернёт
        // `requeueRunningJobs` следующего запуска), исключение — в backoff
        // вызывающего. Иначе `core_version`-задание, чья версия в
        // `worker_cursor` уже обновлена, не повторилось бы никогда.
        try {
          await _store.requeueRecomputeJob(job.id);
        } on Object {
          // соединение потеряно — см. выше.
        }
        rethrow;
      }
      // Fix round 1, Minor: этапы, успевшие записаться до сбоя, — реальные
      // строки в БД, не выдумка — отчёт проваленного задания не должен их
      // прятать, а лог алярма о них должен прозвучать, даже раз всё задание
      // в целом провалилось.
      await _store.failRecomputeJob(job.id, error.toString(), changes: changes);
      if (changes.isNotEmpty) {
        _log?.alarm(
          'recompute_report: official results changed before the job failed',
          error: changes,
        );
      }
      _log?.alarm('recompute job failed', error: error, stack: stack);
      return true;
    }
  }

  /// Продолжение задания [job], бюджет которого исчерпался после этапа с
  /// индексом [fromIndex] - 1 (fix round 1, п.2): новое задание с тем же
  /// `reason`/`priority` и тем же `scope`, кроме `stages` — там только
  /// оставшиеся этапы, в исходной форме (строка либо `{'stage_id': …}` —
  /// `rules_reapproved`'s собственная форма переживает разрез задания
  /// нетронутой). `force`/`reason` внутри `scope` тоже переживают —
  /// `{...job.scope, 'stages': …}` меняет только один ключ. Возвращает id
  /// новой строки — для `report.continued_as`.
  Future<String> _continueJob(RecomputeJob job, int fromIndex) {
    final rawStages = job.scope['stages']! as List;
    final stageIds = _stageIdsOf(job.scope);
    // Task 11 report, Deferred (Minor): `recomputeStep`'s loop indexes into
    // `stageIds` (`_stageIdsOf(job.scope)`), while this method slices the
    // *raw* `scope['stages']` by that same index (`fromIndex`) — correct
    // only if the two lists have identical length (`_stageIdsOf` silently
    // drops any entry it doesn't recognize, §9: a `rules_reapproved`
    // `{'stage_id': …, 'lifecycle_before': …}` map, a bare stage id string,
    // or, in a future scope shape, something else). A mismatch would
    // silently continue the wrong stages rather than fail loudly. A real
    // check, not `assert`: asserts are compiled out of the release binary
    // (`dart compile exe`, Task 14).
    if (stageIds.length != rawStages.length) {
      throw StateError(
        '_continueJob: _stageIdsOf(job.scope) kept ${stageIds.length} of '
        '${rawStages.length} raw scope.stages entries — sublist(fromIndex) '
        "would misalign against recomputeStep's stageIds indexing",
      );
    }
    final remainingStages = rawStages.sublist(fromIndex);
    return _store.enqueueRecomputeJob(
      scope: {...job.scope, 'stages': remainingStages},
      reason: job.reason,
      priority: job.priority,
    );
  }

  /// §3: `worker_cursor.core_version` турнира [tournamentId] не совпадает с
  /// версией ядра этого процесса — задание `core_version` на все открытые
  /// этапы турнира, затем `worker_cursor.core_version` обновляется до
  /// текущей версии (фактический пересчёт этих этапов идёт потом, через
  /// обычную очередь/[recomputeStep] — задержка до этого момента не нарушает
  /// корректность: каждая строка проекции несёт свою `core_version` сама,
  /// §3, курсору достаточно перестать врать о версии заново). Не делает
  /// ничего для турнира, которого воркер ещё ни разу не касался
  /// (`cursorCoreVersion == null` — сравнивать не с чем).
  Future<void> checkCoreVersion(String tournamentId) async {
    final stored = await _store.cursorCoreVersion(tournamentId);
    if (stored == null || stored == coreVersion) return;
    final stages = await _store.openStagesOf(tournamentId);
    if (stages.isNotEmpty) {
      await _store.enqueueRecomputeJob(
        scope: {'tournament_id': tournamentId, 'stages': stages},
        reason: 'core_version',
      );
    }
    await _store.setCursorCoreVersion(epoch, tournamentId, coreVersion);
  }

  /// §9: «самопроверка — раз в `selfCheckEvery` итераций случайный открытый
  /// этап: свёртка с нуля ≠ записанным строкам → задание пересчёта и строка
  /// лога `level=alarm`». Считать проходы — забота вызывающей стороны
  /// (`main`, задача 14, через `WorkerConfig.selfCheckEvery`); эта функция —
  /// одна проверка. Не пишет проекции сама (только сравнивает и, при
  /// расхождении, ставит задание, которое `recomputeStep` рано или поздно
  /// возьмёт и запишет по-настоящему).
  Future<void> selfCheck() async {
    final stageId = await _store.randomOpenStage();
    if (stageId == null) return;
    final inputs = await _store.stageInputs(stageId);
    if (inputs == null) return; // этап успел закрыться между чтениями.
    // Живой цикл ещё не дочитал турнир (событие пришло после его прохода):
    // расхождение было бы не ошибкой, а отставанием — проверим в другой раз.
    final cursor = await _store.currentCursor(inputs.tournamentId);
    final (unread, _) = await _store.readAbove(
      inputs.tournamentId,
      cursor,
      limit: 1,
    );
    if (unread.isNotEmpty) return;
    final stages = await _store.stagesOfTournament(inputs.tournamentId);
    final current = await _store.currentProjections(stageId);
    final fresh = await computeProjectionSet(
      _store,
      inputs,
      stages,
      coreVersion: coreVersion,
    );
    if (!_stale(fresh, current)) return;

    await _store.enqueueRecomputeJob(
      scope: {'stage_id': stageId},
      reason: 'self_check',
    );
    _log?.alarm(
      'self_check: a from-scratch refold does not match the stored rows',
      stageId: stageId,
    );
  }

  /// Пересчёт одного этапа [stageId] задания (§9: «пересчитывает этапы
  /// scope»): свежая свёртка через [computeProjectionSet] (та же сборка, что
  /// у живого цикла), сравнение официальных итогов со старыми проекциями,
  /// запись — если турнир не архив или [force]. Этап без действующего
  /// `stage.started` (`stageInputs == null`, §6) — как в `WorkerLoop`,
  /// «выполнен» без единой записи и без изменений в отчёте.
  Future<Map<String, Object?>?> _recomputeStage(
    String stageId, {
    required bool force,
  }) async {
    final inputs = await _store.stageInputs(stageId);
    if (inputs == null) return null;
    final stages = await _store.stagesOfTournament(inputs.tournamentId);
    final current = await _store.currentProjections(stageId);
    final fresh = await computeProjectionSet(
      _store,
      inputs,
      stages,
      coreVersion: coreVersion,
    );

    final status = await _store.tournamentStatus(inputs.tournamentId);
    final archived = _archivedStatuses.contains(status);
    if (!archived || force) {
      // Fix round 1, п.1: `proj_stage_status.cursor_tx/cursor_seq` не может
      // просто echo-ить `worker_cursor` (может быть absent — тогда `Cursor
      // ('0', 0)` делал бы `stage_fresh` (`20260924001500_ingest_lifecycle
      // .sql`) ложно false: любое реальное событие этапа имеет `(tx_id, seq)
      // ) > (0, 0)`) и не может просто echo-ить максимум по [inputs.events]
      // либо (турнирный курсор мог уйти дальше по событиям других этапов,
      // а запись назад откатила бы то, что уже отметил обычный проход
      // `WorkerLoop`). Ставим максимум из двух — «не хуже», чем оба:
      // не хуже уже известной турниру позиции, и не хуже того, что этот
      // пересчёт реально прочитал.
      final tournamentCursor = await _store.currentCursor(inputs.tournamentId);
      final stageCursor = _maxCursorOf(inputs.events);
      final cursor = tournamentCursor != null && tournamentCursor > stageCursor
          ? tournamentCursor
          : stageCursor;
      final write = diffStage(
        fresh,
        current,
        tournamentId: inputs.tournamentId,
        cursor: cursor,
      );
      await _store.writeStage(epoch, write);
    }

    return _officialChange(stageId, current, fresh);
  }
}

/// Список стадий задания из его `scope` (§9): `rules_reapproved` несёт
/// `stages: [{'stage_id': ..., 'lifecycle_before': ...}, ...]`; `core_version`
/// (см. [RecomputeQueue.checkCoreVersion]) — `stages: [stageId, ...]`;
/// `self_check` (см. [RecomputeQueue.selfCheck]) и `operator` (произвольная
/// вставка) — либо тот же список, либо одно значение `stage_id`.
List<String> _stageIdsOf(Map<String, Object?> scope) {
  final stages = scope['stages'];
  if (stages is List) {
    return [
      for (final s in stages)
        if (s is String)
          s
        else if (s is Map<String, Object?> && s['stage_id'] is String)
          s['stage_id']! as String,
    ];
  }
  final single = scope['stage_id'];
  return single is String ? [single] : const [];
}

/// Официальное изменение этапа [stageId] (§9, §5 п.7 доп.: «места/позиции,
/// `qualified`, посев, победители матчей, итоговые места») — `null`, если ни
/// одна строка ни одной официальной таблицы не поменяла ни одно из
/// [_officialColumns]. Смотрит только те таблицы, которые свежая свёртка
/// [fresh] вообще ведёт ([ProjectionSet.has] — таблица, которую эта свёртка
/// не ведёт, не может официально «измениться» в её отчёте, ровно как диф
/// записи её не трогает).
Map<String, Object?>? _officialChange(
  String stageId,
  ProjectionSet current,
  ProjectionSet fresh,
) {
  final fields = <Map<String, Object?>>[];
  for (final entry in _officialColumns.entries) {
    final table = entry.key;
    if (!fresh.has(table)) continue;
    final pk = projectionPrimaryKeys[table]!;
    fields.addAll(_officialRowChanges(table, pk, entry.value, current, fresh));
  }
  if (fields.isEmpty) return null;
  return {'stage_id': stageId, 'fields': fields};
}

List<Map<String, Object?>> _officialRowChanges(
  String table,
  List<String> pk,
  List<String> officialColumns,
  ProjectionSet current,
  ProjectionSet fresh,
) {
  final currentByKey = {
    for (final row in current[table]) canonicalJson(_pkValues(row, pk)): row,
  };
  final freshKeys = <String>{};
  final out = <Map<String, Object?>>[];
  for (final row in fresh[table]) {
    final key = canonicalJson(_pkValues(row, pk));
    freshKeys.add(key);
    final change = _rowChange(pk, row, officialColumns, currentByKey[key], row);
    if (change != null) out.add({'table': table, ...change});
  }
  for (final entry in currentByKey.entries) {
    if (freshKeys.contains(entry.key)) continue;
    final change = _rowChange(
      pk,
      entry.value,
      officialColumns,
      entry.value,
      null,
    );
    if (change != null) out.add({'table': table, ...change});
  }
  return out;
}

/// Одна строка ([keySource]'s ключ) официально изменилась — `null`, если ни
/// одно из [officialColumns] у [before]/[after] не отличается (та же строка,
/// не появившаяся/не пропавшая — `before`/`after` оба `null` невозможны:
/// вызывающая сторона всегда даёт хотя бы одну из двух реальных строк).
Map<String, Object?>? _rowChange(
  List<String> pk,
  Map<String, Object?> keySource,
  List<String> officialColumns,
  Map<String, Object?>? before,
  Map<String, Object?>? after,
) {
  final beforeFields = <String, Object?>{};
  final afterFields = <String, Object?>{};
  for (final col in officialColumns) {
    final b = before?[col];
    final a = after?[col];
    if (b != a) {
      beforeFields[col] = b;
      afterFields[col] = a;
    }
  }
  if (beforeFields.isEmpty) return null;
  return {
    'key': _pkValues(keySource, pk),
    'before': beforeFields,
    'after': afterFields,
  };
}

/// Максимальная позиция (`tx_id`, `seq`) среди [events] (§5.2: тот же
/// порядок, что и всюду в журнале) — «докуда фактически дочитал» этот
/// пересчёт, когда своего турнирного курсора ещё нет вовсе (fix round 1,
/// п.1). `Cursor('0', 0)` только если [events] пуст — на практике не
/// бывает: у этапа со `stageInputs != null` есть хотя бы `stage.started`.
Cursor _maxCursorOf(List<StoredEvent> events) {
  Cursor? max;
  for (final e in events) {
    final c = e.cursor;
    if (max == null || c > max) max = c;
  }
  return max ?? const Cursor('0', 0);
}

Map<String, Object?> _pkValues(Map<String, Object?> row, List<String> pk) => {
  for (final c in pk) c: row[c],
};

/// `true` — [current] (то, что уже в БД) отличается от свежей свёртки
/// [fresh] тех же событий (§9, самопроверка). Переиспользует ровно диф
/// записи ([projection.diffStage]) для остальных таблиц — та же формула, что
/// решает, писать ли строку по-настоящему; `proj_stage_status` в это
/// сравнение не входит (запись всегда переписывает её заново, без диффа
/// против `current`, см. `projection.dart`), поэтому её `flags`/`error`
/// сравниваются здесь отдельно, напрямую — `diffStage`'s результат несёт
/// именно значения [fresh] (не сравненные ни с чем), так что `probe.flags`/
/// `probe.error` можно читать прямо как «то, что дала бы свежая свёртка».
bool _stale(ProjectionSet fresh, ProjectionSet current) {
  final probe = diffStage(
    fresh,
    current,
    tournamentId: '',
    cursor: const Cursor('0', 0),
  );
  if (probe.upserts.isNotEmpty || probe.deletes.isNotEmpty) return true;

  final oldStatusRows = current.tables['proj_stage_status'] ?? const [];
  if (oldStatusRows.isEmpty) return true; // никогда не записывался.
  final oldStatus = oldStatusRows.single;
  return canonicalJson(probe.flags) != canonicalJson(oldStatus['flags']) ||
      probe.error != oldStatus['error'];
}

/// Ошибка БД, которую имеет смысл повторить (§12): потеря соединения
/// (`PgException` без кода сервера, класс `08`), сериализация и deadlock
/// (`40…`), `lock_not_available`, отмена по таймауту, остановка сервера.
bool isTransientDbError(Object error) {
  if (error is ServerException) {
    final code = error.code ?? '';
    return code.startsWith('08') ||
        code.startsWith('40') ||
        code == '55P03' ||
        code == '57014' ||
        code.startsWith('57P');
  }
  return error is PgException;
}
